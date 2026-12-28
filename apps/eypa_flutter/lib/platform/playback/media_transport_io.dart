import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/platform/playback/playback_source.dart';

MediaTransport createMediaTransport(
  MediaAccessCoordinator access,
  Session session,
) => LoopbackMediaTransport(access, session);

/// The native player receives only an unguessable localhost URL. Every GET,
/// HEAD and Range request is reauthorized in Dart; CDN cookies never reach
/// the native plugin. Response bodies stream with backpressure, without files.
/// Progressive media only: segmented playlists need a dedicated manifest path.
class LoopbackMediaTransport implements MediaTransport {
  LoopbackMediaTransport(
    this.access,
    this.session, {
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new {
    _generation = session.generation;
    session.addListener(_sessionChanged);
  }
  final MediaAccessCoordinator access;
  final Session session;
  final http.Client Function() _clientFactory;
  late int _generation;
  http.Client? _client;
  int? _clientGeneration;
  HttpServer? _server;
  Future<HttpServer>? _starting;
  final Map<String, _ProxySource> _sources = {};
  bool _closed = false;

  @override
  Future<PlaybackSource> open(String source) async {
    if (_closed) throw StateError('Media transport closed');
    final owner = session.generation;
    final media = await access.authorize(source);
    final extension = media.uri.path.toLowerCase();
    if (extension.endsWith('.m3u8') || extension.endsWith('.mpd')) {
      throw const ApiException('此流媒体格式尚未适配');
    }
    final server = await (_starting ??= _start());
    if (_closed || owner != session.generation) {
      throw const ApiException('登录状态已改变');
    }
    final random = Random.secure();
    final route =
        '/${List.generate(24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final item = _ProxySource(
      source,
      owner,
      Uri.parse('http://127.0.0.1:${server.port}$route'),
      () => _sources.remove(route),
    );
    _sources[route] = item;
    return item;
  }

  Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw StateError('Media transport closed');
    }
    _server = server;
    server.autoCompress = false;
    server.listen((request) => unawaited(_handle(request)), onError: (_) {});
    return server;
  }

  Future<void> _handle(HttpRequest request) async {
    final output = request.response;
    output.bufferOutput = false;
    final source = _sources[request.uri.path];
    if (source == null ||
        source.closed ||
        source.owner != session.generation ||
        request.uri.hasQuery ||
        request.uri.hasFragment) {
      output.statusCode = HttpStatus.notFound;
      await output.close();
      return;
    }
    if (request.method != 'GET' && request.method != 'HEAD') {
      output.statusCode = HttpStatus.methodNotAllowed;
      await output.close();
      return;
    }
    final abort = Completer<void>();
    source.attach(abort);
    var disconnected = false;
    var completed = false;
    unawaited(
      output.done.then(
        (_) {
          disconnected = true;
          if (!completed) {
            source.detach(abort, abortRequest: true);
          }
        },
        onError: (_) {
          disconnected = true;
          if (!completed) {
            source.detach(abort, abortRequest: true);
          }
        },
      ),
    );
    try {
      var media = await access.authorize(source.original);
      http.StreamedResponse? upstream;
      for (var attempt = 0; attempt < 2; attempt++) {
        if (disconnected ||
            source.closed ||
            source.owner != session.generation) {
          throw StateError('Session or connection closed');
        }
        final input =
            http.AbortableRequest(
                request.method,
                media.uri,
                abortTrigger: abort.future,
              )
              ..followRedirects = false
              ..headers.addAll(media.headers)
              ..headers['Accept-Encoding'] = 'identity';
        for (final name in ['Range', 'If-Range']) {
          final value = request.headers.value(name);
          if (value != null) input.headers[name] = value;
        }
        final client = _clientFor(source.owner);
        upstream = await sendHttpRequest(
          client,
          input,
        ).timeout(const Duration(seconds: 20));
        if (attempt == 0 &&
            media.protected &&
            (upstream.statusCode == 401 || upstream.statusCode == 403)) {
          await readBounded(upstream.stream, 64 * 1024);
          media = await access.authorize(source.original, force: true);
          continue;
        }
        break;
      }
      if (disconnected || source.closed || source.owner != session.generation) {
        throw StateError('Session or connection closed');
      }
      if (upstream == null) throw const ApiException('媒体请求失败');
      if (upstream.statusCode >= 300 && upstream.statusCode < 400) {
        // No cross-origin redirect can carry protected headers.
        await readBounded(upstream.stream, 64 * 1024);
        output.statusCode = HttpStatus.badGateway;
      } else {
        output.statusCode = upstream.statusCode;
        final rawLength =
            upstream.headers['content-length'] ??
            (upstream.contentLength != null
                ? '${upstream.contentLength}'
                : null);
        final parsedLength = rawLength == null ? null : int.tryParse(rawLength);
        if (parsedLength != null && parsedLength >= 0) {
          // Setting HttpResponse.contentLength disables HTTP/1.1 chunked
          // transfer-encoding on keep-alive Range responses, which native
          // demuxers (HarmonyOS HiStreamer, ExoPlayer, AVPlayer) require when
          // seeking to a trailing MP4 moov atom.
          output.contentLength = parsedLength;
        }
        for (final name in [
          'content-type',
          'content-range',
          'accept-ranges',
          'last-modified',
          'etag',
        ]) {
          if (upstream.headers[name] case final String value) {
            output.headers.set(name, value);
          }
        }
        output.headers.set('Cache-Control', 'no-store');
        if (request.method == 'HEAD') {
          await upstream.stream.drain<void>();
        } else {
          await output.addStream(
            upstream.stream.timeout(const Duration(seconds: 30)).map((chunk) {
              if (disconnected ||
                  source.closed ||
                  source.owner != session.generation) {
                throw StateError('Session or connection closed');
              }
              return chunk;
            }),
          );
        }
      }
      await output.close();
      completed = true;
    } catch (_) {
      try {
        output.statusCode = HttpStatus.badGateway;
      } catch (_) {
        /* Headers were already flushed before mid-stream disconnect. */
      }
      try {
        await output.close();
      } catch (_) {
        /* Player may have disconnected during a seek. */
      }
    } finally {
      source.detach(abort, abortRequest: !completed);
    }
  }

  http.Client _clientFor(int generation) {
    if (_closed || generation != session.generation) {
      throw StateError('Session or transport closed');
    }
    if (_client != null && _clientGeneration == generation) {
      return _client!;
    }
    _closeClient();
    final client = _clientFactory();
    _client = client;
    _clientGeneration = generation;
    return client;
  }

  void _closeClient() {
    final client = _client;
    _client = null;
    _clientGeneration = null;
    client?.close();
  }

  void _sessionChanged() {
    if (_generation == session.generation) return;
    _generation = session.generation;
    for (final source in _sources.values.toList()) {
      unawaited(source.close());
    }
    _closeClient();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    session.removeListener(_sessionChanged);
    for (final source in _sources.values.toList()) {
      await source.close();
    }
    _closeClient();
    await _server?.close(force: true);
  }
}

class _ProxySource implements PlaybackSource {
  _ProxySource(this.original, this.owner, this.uri, this._remove);
  final String original;
  final int owner;
  @override
  final Uri uri;
  final void Function() _remove;
  final Set<Completer<void>> _aborts = {};
  bool closed = false;

  void attach(Completer<void> abort) {
    if (closed) {
      if (!abort.isCompleted) abort.complete();
      return;
    }
    _aborts.add(abort);
  }

  void detach(Completer<void> abort, {bool abortRequest = false}) {
    _aborts.remove(abort);
    if (abortRequest && !abort.isCompleted) {
      abort.complete();
    }
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    _remove();
    final active = _aborts.toList(growable: false);
    _aborts.clear();
    for (final abort in active) {
      if (!abort.isCompleted) abort.complete();
    }
  }
}
