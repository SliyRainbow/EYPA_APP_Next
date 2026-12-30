import 'dart:async';
import 'dart:convert';
import 'dart:math';
import '../../core/network/api_client.dart';
import '../../domain/models/message_event.dart';
import '../../platform/messaging/message_socket.dart';
import '../../platform/messaging/message_socket_factory.dart';
import 'next_client.dart';
import 'next_response.dart';
import 'next_stomp.dart';

sealed class NextMessageEvent {}

class NextChatEvent extends NextMessageEvent {
  NextChatEvent(this.value);
  final JsonMap value;
}

class NextNotificationEvent extends NextMessageEvent {
  NextNotificationEvent(this.value);
  final JsonMap value;
}

class NextReadEvent extends NextMessageEvent {
  NextReadEvent(this.ids, {this.userId, this.throughId});
  final List<int> ids;
  final int? userId, throughId;
}

class NextConnectionEvent extends NextMessageEvent {
  NextConnectionEvent(this.state);
  final MessageConnectionState state;
}

/// One foreground connection per account. Restores subscriptions using fresh
/// tickets on reconnect; application SEND frames are never replayed.
class NextMessageConnection {
  NextMessageConnection(
    this.client, {
    MessageSocketFactory? connect,
    this.timeout = const Duration(seconds: 20),
    this.reconnectDelay = const Duration(seconds: 1),
    this.heartbeat = const Duration(seconds: 10),
  }) : _connect = connect ?? connectMessageSocket {
    _generation = client.session.generation;
    client.session.addListener(_identityChanged);
  }
  final NextClient client;
  final MessageSocketFactory _connect;
  final Duration timeout, reconnectDelay, heartbeat;
  final _events = StreamController<NextMessageEvent>.broadcast(sync: true);
  final _pending = <String, _PendingSend>{};
  Stream<NextMessageEvent> get events => _events.stream;
  MessageConnectionState get state => _state;
  MessageConnectionState _state = MessageConnectionState.disconnected;
  _Connection? _connection;
  Future<void>? _connecting;
  Timer? _retry, _pulse;
  bool _foreground = false, _disposed = false;
  int _failures = 0;
  late int _generation;

  void _setState(MessageConnectionState value) {
    if (_state == value || _disposed) return;
    _state = value;
    _events.add(NextConnectionEvent(value));
  }

  void setForeground(bool value) {
    if (_disposed || _foreground == value) return;
    _foreground = value;
    if (value && client.session.isLoggedIn) {
      _start();
    } else if (!value) {
      _reset();
    }
  }

  void _identityChanged() {
    if (_disposed || _generation == client.session.generation) return;
    _generation = client.session.generation;
    _reset();
    _failures = 0;
    if (_foreground && client.session.isLoggedIn) _start();
  }

  void _start() {
    unawaited(ensureConnected().then<void>((_) {}, onError: (Object _) {}));
  }

  bool _current(_Connection connection) =>
      !_disposed &&
      identical(connection, _connection) &&
      connection.owner == client.session.generation &&
      client.session.isLoggedIn;

  Future<void> ensureConnected() {
    if (_disposed || !client.session.isLoggedIn) {
      return Future.error(const ApiException('请先登录'));
    }
    if (_state == MessageConnectionState.connected) return Future.value();
    if (_connecting != null) return _connecting!;
    _retry?.cancel();
    _retry = null;
    final connection = _Connection(client.session.generation);
    _connection = connection;
    _setState(
      _failures == 0
          ? MessageConnectionState.connecting
          : MessageConnectionState.reconnecting,
    );
    late final Future<void> pending;
    pending = _open(connection).whenComplete(() {
      if (identical(_connecting, pending)) _connecting = null;
    });
    return _connecting = pending;
  }

  Future<void> _open(_Connection connection) async {
    try {
      final ticket = jsonObject(
        await client
            .request('POST', '/api/v1/auth/socket/ticket', requireLogin: true)
            .timeout(timeout),
      )['ticket'];
      if (!_current(connection)) throw const ApiException('登录状态已改变');
      if (ticket is! String ||
          ticket.isEmpty ||
          ticket.length > 8192 ||
          RegExp(r'[\r\n\x00]').hasMatch(ticket)) {
        throw const ApiException('私信连接凭据无效');
      }
      final uri = client.api.baseUri.replace(
        scheme: 'wss',
        path: '/api/ws/websocket',
        query: null,
        fragment: null,
      );
      final socketFuture = _connect(uri);
      MessageSocket socket;
      try {
        socket = await socketFuture.timeout(timeout);
      } catch (_) {
        unawaited(
          socketFuture.then<void>(
            (lateSocket) => _close(lateSocket),
            onError: (Object _) {},
          ),
        );
        rethrow;
      }
      if (!_current(connection)) {
        unawaited(_close(socket));
        throw const ApiException('登录状态已改变');
      }
      connection.socket = socket;
      connection.subscription = socket.messages.listen(
        (bytes) {
          if (!_current(connection)) return;
          connection.lastReceived = DateTime.now();
          try {
            for (final frame in connection.parser.add(bytes)) {
              if (!_current(connection)) return;
              _handle(connection, frame);
            }
          } catch (_) {
            _lost(connection);
          }
        },
        onError: (Object _) => _lost(connection),
        onDone: () => _lost(connection),
      );
      _write(
        connection,
        stompFrame('CONNECT', {
          'accept-version': '1.2',
          'heart-beat':
              '${heartbeat.inMilliseconds},${heartbeat.inMilliseconds}',
          'Authorization': 'Bearer $ticket',
        }),
      );
      await connection.ready.future.timeout(timeout);
      if (!_current(connection)) throw const ApiException('登录状态已改变');
    } catch (_) {
      _lost(connection);
      throw const ApiException('私信连接失败，尚未发送');
    }
  }

  void _handle(_Connection connection, StompFrame frame) {
    if (frame.command == 'ERROR') {
      _lost(connection);
    } else if (frame.command == 'CONNECTED' && !connection.subscribing) {
      connection.subscribing = true;
      final beats = (frame.headers['heart-beat'] ?? '0,0').split(',');
      if (beats.length != 2) throw const ApiException('私信心跳协议无效');
      connection.receiveInterval =
          number(beats[0]) > 0 && heartbeat.inMilliseconds > 0
          ? max(number(beats[0]), heartbeat.inMilliseconds)
          : 0;
      connection.sendInterval =
          number(beats[1]) > 0 && heartbeat.inMilliseconds > 0
          ? max(number(beats[1]), heartbeat.inMilliseconds)
          : 0;
      for (final channel in const [
        'messages',
        'read',
        'read-bulk',
        'notifications',
        'errors',
      ]) {
        _write(
          connection,
          stompFrame('SUBSCRIBE', {
            'id': channel,
            'destination': '/user/exchange/amq.direct/$channel',
            'ack': 'auto',
            'durable': 'false',
            'auto-delete': 'true',
            'exclusive': 'true',
            'x-expires': '600000',
            'receipt': 'ready-$channel',
          }),
        );
      }
    } else if (frame.command == 'RECEIPT' && connection.subscribing) {
      connection.receipts.remove(frame.headers['receipt-id']);
      if (connection.receipts.isEmpty && !connection.ready.isCompleted) {
        connection.ready.complete();
        _failures = 0;
        _heartbeats(connection);
        _setState(MessageConnectionState.connected);
      }
    } else if (frame.command == 'MESSAGE') {
      switch (frame.headers['subscription']) {
        case 'messages':
          final value = jsonObject(jsonDecode(frame.body));
          identifier(value['id']);
          final senderId = identifier(value['senderId']),
              receiverId = identifier(value['receiverId']);
          final me = client.session.profile?.id;
          if (me == null || (senderId != me && receiverId != me)) return;
          final pending = _pending[value['clientId']];
          if (senderId == me &&
              pending != null &&
              pending.userId == receiverId) {
            _pending.remove(value['clientId']);
            pending.result.complete(value);
          }
          _events.add(NextChatEvent(value));
        case 'read':
          _events.add(NextReadEvent([identifier(jsonDecode(frame.body))]));
        case 'read-bulk':
          final value = jsonDecode(frame.body);
          if (value is List) {
            _events.add(
              NextReadEvent(value.map(identifier).toList(growable: false)),
            );
          } else {
            final receipt = jsonObject(value);
            _events.add(
              NextReadEvent(
                [],
                userId: identifier(receipt['readerId']),
                throughId: identifier(receipt['readThroughId']),
              ),
            );
          }
        case 'notifications':
          final value = jsonObject(jsonDecode(frame.body));
          if (value['id'] != null) {
            _events.add(NextNotificationEvent(value));
          }
        case 'errors':
          final value = jsonObject(jsonDecode(frame.body));
          final rawClientId = '${value['clientId'] ?? ''}'.trim();
          final rawCode = int.tryParse('${value['code']}');
          final rawMsg = '${value['message'] ?? value['detail'] ?? ''}'.trim();
          final safeMsg =
              rawMsg.isNotEmpty &&
                  rawMsg.length <= 160 &&
                  !RegExp(r'[<>\r\n\x00]').hasMatch(rawMsg)
              ? rawMsg
              : '私信发送被拒绝';
          _PendingSend? matched;
          if (rawClientId.isNotEmpty) {
            matched = _pending.remove(rawClientId);
          } else if (_pending.length == 1) {
            final soleKey = _pending.keys.first;
            matched = _pending.remove(soleKey);
          }
          if (matched != null && !matched.result.isCompleted) {
            matched.result.completeError(
              _ServerRejectedSend(safeMsg, statusCode: rawCode ?? 403),
            );
          }
      }
    }
  }

  void _heartbeats(_Connection connection) {
    _pulse?.cancel();
    if (connection.sendInterval == 0 && connection.receiveInterval == 0) return;
    final intervals = [
      connection.sendInterval,
      connection.receiveInterval,
    ].where((v) => v > 0);
    _pulse = Timer.periodic(Duration(milliseconds: intervals.reduce(min)), (_) {
      if (!_current(connection)) return;
      final now = DateTime.now();
      if (connection.receiveInterval > 0 &&
          now.difference(connection.lastReceived).inMilliseconds >
              connection.receiveInterval * 2) {
        _lost(connection);
        return;
      }
      if (connection.sendInterval > 0 &&
          now.difference(connection.lastSent).inMilliseconds >=
              connection.sendInterval) {
        try {
          _write(connection, '\n');
        } catch (_) {
          _lost(connection);
        }
      }
    });
  }

  void _write(_Connection connection, String frame) {
    if (!_current(connection) || connection.socket == null) {
      throw const ApiException('私信连接已断开');
    }
    connection.socket!.send(frame);
    connection.lastSent = DateTime.now();
  }

  Future<JsonMap> send(int userId, String content, {int? mediaAssetId}) async {
    final trimmed = content.trim();
    final hasMedia = mediaAssetId != null && mediaAssetId > 0;
    if (userId <= 0 ||
        userId == client.session.profile?.id ||
        (mediaAssetId != null && mediaAssetId <= 0) ||
        (!hasMedia && trimmed.isEmpty) ||
        trimmed.length > 2000) {
      throw const ApiException('请检查接收用户与私信内容（1–2000 字）');
    }
    final owner = client.session.generation;
    await ensureConnected();
    final connection = _connection;
    if (connection == null ||
        !_current(connection) ||
        owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    if (_pending.length >= 16) throw const ApiException('请等待当前消息发送完成');
    final clientId =
        'app-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';
    final pending = _PendingSend(userId);
    _pending[clientId] = pending;
    final mediaAssetIdText = mediaAssetId?.toString();
    try {
      _write(
        connection,
        stompFrame(
          'SEND',
          {
            'destination': '/app/private-message',
            'content-type': 'application/json',
          },
          jsonEncode({
            'receiverId': '$userId',
            'content': trimmed,
            'clientId': clientId,
            'mediaAssetId': ?mediaAssetIdText,
          }),
        ),
      );
      final result = await pending.result.future.timeout(timeout);
      if (owner != client.session.generation || _disposed) {
        throw const ApiException('登录状态已改变');
      }
      return result;
    } on _ServerRejectedSend catch (rejected) {
      throw ApiException(rejected.message, statusCode: rejected.statusCode);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('尚未确认私信是否送达，请检查会话记录，勿直接重复发送');
    } finally {
      _pending.remove(clientId);
    }
  }

  bool acknowledge(int messageId) {
    final connection = _connection;
    if (_state != MessageConnectionState.connected || connection == null) {
      return false;
    }
    try {
      _write(
        connection,
        stompFrame('SEND', {'destination': '/app/ack'}, '$messageId'),
      );
      return true;
    } catch (_) {
      _lost(connection);
      return false;
    }
  }

  void _lost(_Connection connection) {
    if (!identical(_connection, connection)) return;
    _reset();
    if (!_disposed && _foreground && client.session.isLoggedIn) {
      _setState(MessageConnectionState.reconnecting);
      final delay = reconnectDelay * (1 << min(_failures++, 5));
      _retry = Timer(delay, _start);
    }
  }

  void _reset() {
    _retry?.cancel();
    _retry = null;
    _pulse?.cancel();
    _pulse = null;
    final connection = _connection;
    _connection = null;
    _connecting = null;
    if (connection != null) {
      if (!connection.ready.isCompleted) {
        connection.ready.completeError(const ApiException('私信连接已断开'));
      }
      unawaited(_release(connection));
    }
    for (final pending in _pending.values) {
      pending.result.completeError(
        const ApiException('尚未确认私信是否送达，请检查会话记录，勿直接重复发送'),
      );
    }
    _pending.clear();
    _setState(MessageConnectionState.disconnected);
  }

  Future<void> _release(_Connection connection) async {
    try {
      await connection.subscription?.cancel();
    } catch (_) {}
    if (connection.socket != null) await _close(connection.socket!);
  }

  Future<void> _close(MessageSocket socket) async {
    try {
      await socket.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  void dispose() {
    if (_disposed) return;
    _foreground = false;
    _reset();
    _disposed = true;
    client.session.removeListener(_identityChanged);
    unawaited(_events.close());
  }
}

class _Connection {
  _Connection(this.owner) {
    // Cancellation can happen while HTTP/Upgrade is still pending.
    unawaited(ready.future.then<void>((_) {}, onError: (Object _) {}));
  }
  final int owner;
  final parser = StompParser();
  final ready = Completer<void>();
  final receipts = {
    'ready-messages',
    'ready-read',
    'ready-read-bulk',
    'ready-notifications',
    'ready-errors',
  };
  MessageSocket? socket;
  StreamSubscription<List<int>>? subscription;
  bool subscribing = false;
  int sendInterval = 0, receiveInterval = 0;
  DateTime lastReceived = DateTime.now(), lastSent = DateTime.now();
}

class _PendingSend {
  _PendingSend(this.userId) {
    unawaited(result.future.then<void>((_) {}, onError: (Object _) {}));
  }
  final int userId;
  final result = Completer<JsonMap>();
}

class _ServerRejectedSend implements Exception {
  const _ServerRejectedSend(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}
