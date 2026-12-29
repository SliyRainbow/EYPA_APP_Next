import 'dart:async';
import 'dart:convert';
import 'dart:math';
import '../../core/network/api_client.dart';
import '../../domain/models/resource.dart';
import '../../domain/repositories/resource_repository.dart';
import '../../platform/messaging/message_socket.dart';
import '../../platform/messaging/message_socket_factory.dart';
import 'next_client.dart';
import 'next_response.dart';
import 'next_stomp.dart';

class NextVideoRoomGateway implements VideoEpisodeRoomGateway {
  NextVideoRoomGateway(
    this.client, {
    MessageSocketFactory? connect,
    this.timeout = const Duration(seconds: 15),
  }) : _connect = connect ?? connectMessageSocket;

  final NextClient client;
  final MessageSocketFactory _connect;
  final Duration timeout;
  late final String _deviceId = _generateDeviceId();

  static String _generateDeviceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(12, (_) => random.nextInt(256));
    return 'eypa-${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  @override
  VideoEpisodeRoomSession connectEpisodeRoom(int episodeId) =>
      _NextVideoEpisodeRoomSession(
        client: client,
        episodeId: episodeId,
        deviceId: _deviceId,
        connect: _connect,
        timeout: timeout,
      );
}

class _NextVideoEpisodeRoomSession implements VideoEpisodeRoomSession {
  _NextVideoEpisodeRoomSession({
    required this.client,
    required this.episodeId,
    required this.deviceId,
    required this.connect,
    required this.timeout,
  }) {
    _generation = client.session.generation;
    client.session.addListener(_onIdentityChanged);
    if (episodeId > 0) {
      unawaited(_ensureConnected().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  static final RegExp _danmakuColorPattern = RegExp(r'^#[0-9A-F]{6}$');

  final NextClient client;
  final int episodeId;
  final String deviceId;
  final MessageSocketFactory connect;
  final Duration timeout;

  final _danmaku = StreamController<VideoDanmakuItem>.broadcast();
  final _watching = StreamController<int>.broadcast();
  Timer? _retry;
  int _attempt = 0;
  int _connection = 0;

  void _lost(int token) {
    if (_disposed || token != _connection) return;
    _closeCurrent();
    if (_attempt >= 5) return;
    _retry = Timer(Duration(seconds: 1 << _attempt++), () {
      _retry = null;
      if (!_disposed) unawaited(_ensureConnected().catchError((Object _) {}));
    });
  }

  Future<void> _close(MessageSocket socket) async {
    try {
      await socket.close();
    } catch (_) {
      /* Already disconnected. */
    }
  }

  MessageSocket? _socket;
  StreamSubscription<List<int>>? _sub;
  Completer<void>? _ready;
  Future<void>? _connecting;
  Timer? _pulse;
  bool _disposed = false;
  late int _generation;

  @override
  Stream<VideoDanmakuItem> get danmakuStream => _danmaku.stream;

  @override
  Stream<int> get watchingStream => _watching.stream;

  void _onIdentityChanged() {
    if (_disposed || _generation == client.session.generation) return;
    _generation = client.session.generation;
    _attempt = 0;
    _closeCurrent();
    if (episodeId > 0) {
      unawaited(_ensureConnected().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  Future<void> _ensureConnected() {
    if (_disposed || episodeId <= 0) {
      return Future.error(const ApiException('剧集弹幕房间不可用'));
    }
    if (_ready?.isCompleted == true && _socket != null) {
      return Future.value();
    }
    final existing = _connecting;
    if (existing != null) return existing;
    late final Future<void> pending;
    _retry?.cancel();
    final token = ++_connection;
    pending = _open(token)
        .catchError((Object error) {
          _lost(token);
          throw error;
        })
        .whenComplete(() {
          if (identical(_connecting, pending)) _connecting = null;
        });
    return _connecting = pending;
  }

  Future<void> _open(int token) async {
    final owner = client.session.generation;
    String? ticket;
    if (client.session.isLoggedIn) {
      final raw = jsonObject(
        await client
            .request('POST', '/api/v1/auth/socket/ticket', requireLogin: true)
            .timeout(timeout),
      );
      final issued = raw['ticket'];
      if (issued is String &&
          issued.isNotEmpty &&
          issued.length <= 8192 &&
          !RegExp(r'[\r\n\x00]').hasMatch(issued)) {
        ticket = issued;
      } else {
        throw const ApiException('弹幕房间凭据无效');
      }
    }
    if (_disposed ||
        token != _connection ||
        owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    final uri = client.api.baseUri.replace(
      scheme: 'wss',
      path: '/api/ws/websocket',
      query: null,
      fragment: null,
    );
    final opening = connect(uri);
    late final MessageSocket socket;
    try {
      socket = await opening.timeout(timeout);
    } catch (_) {
      unawaited(opening.then<void>(_close, onError: (Object _) {}));
      rethrow;
    }
    if (_disposed ||
        token != _connection ||
        owner != client.session.generation) {
      unawaited(_close(socket));
      throw const ApiException('登录状态已改变');
    }
    final ready = Completer<void>();
    unawaited(ready.future.then<void>((_) {}, onError: (Object _) {}));
    _ready = ready;
    _socket = socket;
    final parser = StompParser();
    _sub = socket.messages.listen(
      (bytes) {
        if (_disposed || token != _connection) return;
        try {
          for (final frame in parser.add(bytes)) {
            if (token != _connection) return;
            _handleFrame(frame, ready, token);
          }
        } catch (_) {
          _lost(token);
        }
      },
      onError: (Object _) => _lost(token),
      onDone: () => _lost(token),
    );
    socket.send(
      stompFrame('CONNECT', {
        'accept-version': '1.2',
        'heart-beat': '10000,10000',
        'x-device-id': deviceId,
        if (ticket != null) 'Authorization': 'Bearer $ticket',
      }),
    );
    await ready.future.timeout(timeout);
  }

  void _handleFrame(StompFrame frame, Completer<void> ready, int token) {
    if (frame.command == 'ERROR') {
      if (!ready.isCompleted) {
        ready.completeError(const ApiException('弹幕房间连接失败'));
      }
      _lost(token);
      return;
    }
    if (frame.command == 'CONNECTED') {
      if (ready.isCompleted) return;
      final sock = _socket;
      if (sock == null) return;
      sock.send(
        stompFrame('SUBSCRIBE', {
          'id': 'dm-$episodeId',
          'destination': '/topic/video-episode.$episodeId',
          'ack': 'auto',
        }),
      );
      sock.send(
        stompFrame('SUBSCRIBE', {
          'id': 'st-$episodeId',
          'destination': '/topic/video-episode.stats.$episodeId',
          'ack': 'auto',
        }),
      );
      _attempt = 0;
      _pulse?.cancel();
      _pulse = Timer.periodic(const Duration(seconds: 10), (_) {
        try {
          _socket?.send('\n');
        } catch (_) {
          _lost(token);
        }
      });
      if (!ready.isCompleted) ready.complete();
      return;
    }
    if (frame.command == 'MESSAGE') {
      final subId = frame.headers['subscription'] ?? '';
      try {
        final payload = jsonObject(jsonDecode(frame.body));
        if (payload['episodeId'] != null &&
            number(payload['episodeId']) != episodeId) {
          return;
        }
        if (subId == 'dm-$episodeId') {
          final text = plainText(payload['text']).trim();
          if (text.isEmpty) return;
          final rawTime = payload['time'];
          final sec = rawTime is num
              ? rawTime.toDouble()
              : (double.tryParse('$rawTime') ?? 0.0);
          if (!sec.isFinite) return;
          final rawColor = '${payload['color'] ?? ''}'.trim().toUpperCase();
          final color = _danmakuColorPattern.hasMatch(rawColor)
              ? rawColor
              : '#FFFFFF';
          final rawMode = number(payload['mode']);
          final mode = rawMode == 1 ? 1 : (rawMode == 2 ? 2 : 0);
          if (!_disposed) {
            _danmaku.add(
              VideoDanmakuItem(
                messageId: payload['messageId']?.toString(),
                text: text,
                timeSeconds: sec < 0 ? 0 : sec,
                colorHex: color,
                mode: mode,
              ),
            );
          }
        } else if (subId == 'st-$episodeId') {
          if (!_disposed) {
            _watching.add(number(payload['watching']).clamp(0, 0x7fffffff));
          }
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> sendDanmaku(VideoDanmakuItem item) async {
    if (!client.session.isLoggedIn) {
      throw const ApiException('请先登录以发送弹幕', statusCode: 401);
    }
    final trimmed = item.text.trim();
    if (trimmed.isEmpty || trimmed.length > 100) {
      throw const ApiException('弹幕长度需在 1 到 100 个字符之间');
    }
    final owner = client.session.generation;
    await _ensureConnected();
    final sock = _socket;
    if (_disposed || owner != client.session.generation || sock == null) {
      throw const ApiException('弹幕连接已断开，请重试');
    }
    sock.send(
      stompFrame(
        'SEND',
        {
          'destination': '/app/video-episode.send.$episodeId',
          'content-type': 'application/json',
        },
        jsonEncode({
          'text': trimmed,
          'time': item.timeSeconds.clamp(0.0, 86400.0),
          'color': item.colorHex,
          'mode': item.mode,
          'episodeId': '$episodeId',
        }),
      ),
    );
  }

  void _closeCurrent() {
    _connection++;
    _connecting = null;
    _retry?.cancel();
    _retry = null;
    _pulse?.cancel();
    _pulse = null;
    final sub = _sub;
    final sock = _socket;
    final ready = _ready;
    _sub = null;
    _socket = null;
    _ready = null;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(const ApiException('弹幕连接已关闭'));
    }
    if (sub != null) unawaited(sub.cancel());
    if (sock != null) unawaited(_close(sock));
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    client.session.removeListener(_onIdentityChanged);
    _closeCurrent();
    unawaited(_danmaku.close());
    unawaited(_watching.close());
  }
}
