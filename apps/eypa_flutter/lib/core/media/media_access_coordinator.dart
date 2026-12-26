import 'dart:async';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../auth/session.dart';
import '../network/api_client.dart';
import 'media_gateway.dart';

class AuthorizedMedia {
  const AuthorizedMedia(
    this.uri,
    this.headers,
    this.lifetime,
    this.generation, {
    this.protected = false,
  });
  final Uri uri;
  final Map<String, String> headers;
  final Duration lifetime;
  final int generation;
  final bool protected;
}

class MediaAccessCoordinator {
  MediaAccessCoordinator(
    this.gateway,
    this.session, {
    http.Client? transport,
    Duration Function()? monotonicNow,
  }) : transport = transport ?? http.Client() {
    final clock = Stopwatch()..start();
    _now = monotonicNow ?? (() => clock.elapsed);
    _generation = session.generation;
    session.addListener(_onSession);
  }
  final MediaGateway gateway;
  final Session session;
  final http.Client transport;
  late final Duration Function() _now;
  late int _generation;
  final _leases = <String, (MediaGrant, Duration)>{};
  final _pending = <String, Future<AuthorizedMedia>>{};
  final _denied = <String, Duration>{};
  Completer<void>? _imageGate;
  int _imageDeferrals = 0;
  bool _disposed = false;

  void Function() deferImageLoads() {
    if (_disposed) return () {};
    _imageDeferrals++;
    _imageGate ??= Completer<void>();
    var released = false;
    return () {
      if (released) return;
      released = true;
      if (--_imageDeferrals == 0) {
        final gate = _imageGate;
        _imageGate = null;
        gate?.complete();
      }
    };
  }

  Future<void> _waitForImages(int owner) async {
    while (_imageGate != null && !_disposed) {
      await _imageGate!.future;
    }
    _checkOwner(owner);
  }

  String cacheIdentity(String source) =>
      '${session.generation}:${gateway.keyFor(source)}';
  Future<String> cacheKey(String source) async => cacheIdentity(source);

  bool hasCurrentImageLease(String source) {
    final lease = _leases['image:${gateway.keyFor(source)}'];
    return !_disposed && lease != null && lease.$2 > _now();
  }

  Future<void> warmUp() {
    final provider = gateway;
    if (_disposed || provider is! WarmableMediaGateway) return Future.value();
    return provider.warmUp();
  }

  Future<AuthorizedMedia> authorize(String source, {bool force = false}) =>
      _authorize(source, force: force);

  Future<AuthorizedMedia> _authorize(
    String source, {
    bool force = false,
    bool image = false,
  }) async {
    final owner = session.generation,
        key = '${image ? 'image:' : ''}${gateway.keyFor(source)}';
    _checkOwner(owner);
    if ((_denied[key] ?? Duration.zero) > _now()) {
      throw const ApiException('当前无权访问此媒体', statusCode: 403);
    }
    final pending = _pending[key];
    if (pending != null) return pending;
    final cached = _leases.remove(key);
    if (!force &&
        cached != null &&
        cached.$2 - _now() > const Duration(seconds: 40)) {
      _leases[key] = cached;
      return _authorized(cached.$1, cached.$2 - _now(), owner);
    }
    if (_pending.length >= 128) throw const ApiException('媒体请求较多，请稍后重试');
    late final Future<AuthorizedMedia> operation;
    operation = _grant(source, key, owner, image: image).whenComplete(() {
      if (identical(_pending[key], operation)) _pending.remove(key);
    });
    _pending[key] = operation;
    return operation;
  }

  Future<AuthorizedMedia> _grant(
    String source,
    String key,
    int owner, {
    bool image = false,
  }) async {
    try {
      final credential = await session.readyCredential();
      _checkOwner(owner);
      final provider = gateway;
      final grant = image && provider is ImageMediaGateway
          ? await provider.imagePreview(source, credential)
          : await provider.preview(source, credential);
      _checkOwner(owner);
      if (grant.protected && grant.lifetime <= Duration.zero) {
        throw const ApiException('媒体授权已过期');
      }
      final lifetime =
          grant.lifetime > const Duration(minutes: 2) || !grant.protected
          ? const Duration(minutes: 2)
          : grant.lifetime;
      _leases[key] = (grant, _now() + lifetime);
      while (_leases.length > 128) {
        _leases.remove(_leases.keys.first);
      }
      return _authorized(grant, lifetime, owner);
    } on ApiException catch (error) {
      if (owner == session.generation &&
          (error.statusCode == 403 || error.statusCode == 404)) {
        _denied[key] = _now() + const Duration(seconds: 30);
        while (_denied.length > 128) {
          _denied.remove(_denied.keys.first);
        }
      }
      rethrow;
    }
  }

  AuthorizedMedia _authorized(MediaGrant grant, Duration lifetime, int owner) =>
      AuthorizedMedia(
        grant.uri,
        Map.unmodifiable(grant.headers),
        lifetime,
        owner,
        protected: grant.protected,
      );

  Future<Uint8List> imageBytes(String source) async {
    final owner = session.generation;
    while (true) {
      try {
        return await _imageBytes(source, owner);
      } on _ImageDeferred {
        await _waitForImages(owner);
      } on ApiException {
        rethrow;
      } catch (_) {
        throw const ApiException('图片暂时无法加载');
      }
    }
  }

  Future<Uint8List> _imageBytes(String source, int owner) async {
    await _waitForImages(owner);
    var media = await _authorize(source, image: true);
    for (var attempt = 0; attempt < 2; attempt++) {
      final request = http.Request('GET', media.uri)
        ..followRedirects = false
        ..headers.addAll(media.headers);
      final response = await sendHttpRequest(
        transport,
        request,
      ).timeout(const Duration(seconds: 20));
      if (attempt == 0 &&
          media.protected &&
          (response.statusCode == 401 || response.statusCode == 403)) {
        await readBounded(
          response.stream,
          64 * 1024,
        ).timeout(const Duration(seconds: 20));
        media = await _authorize(source, force: true, image: true);
        continue;
      }
      if (response.statusCode != 200 ||
          !(response.headers['content-type'] ?? '').toLowerCase().startsWith(
            'image/',
          )) {
        await readBounded(
          response.stream,
          64 * 1024,
        ).timeout(const Duration(seconds: 20));
        throw ApiException('图片暂时无法加载', statusCode: response.statusCode);
      }
      final bytes = await readBounded(
        response.stream.timeout(const Duration(seconds: 30)).map((chunk) {
          if (_imageGate != null) throw const _ImageDeferred();
          _checkOwner(owner);
          return chunk;
        }),
        12 * 1024 * 1024,
      );
      _checkOwner(owner);
      return bytes;
    }
    throw const ApiException('图片暂时无法加载');
  }

  void _checkOwner(int owner) {
    if (_disposed || owner != session.generation) {
      throw const ApiException('登录状态已改变，请重试');
    }
  }

  void _onSession() {
    if (_generation == session.generation) return;
    _generation = session.generation;
    _leases.clear();
    _denied.clear();
    _pending.clear();
    gateway.clear();
  }

  void dispose() {
    _disposed = true;
    final gate = _imageGate;
    _imageGate = null;
    gate?.complete();
    session.removeListener(_onSession);
    _leases.clear();
    _pending.clear();
    _denied.clear();
    gateway.dispose();
    transport.close();
  }
}

class _ImageDeferred implements Exception {
  const _ImageDeferred();
}
