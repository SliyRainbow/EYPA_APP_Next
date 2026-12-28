import 'dart:async';
import 'dart:io';

import 'package:eypa/platform/playback/media_transport_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/media_fixture.dart';

class _TrackingClient extends http.BaseClient {
  _TrackingClient(this._delegate);

  final Future<http.StreamedResponse> Function(http.BaseRequest) _delegate;
  int closeCalls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (closeCalls > 0) {
      throw StateError('Client already closed');
    }
    return _delegate(request);
  }

  @override
  void close() {
    closeCalls++;
  }
}

void main() {
  late MediaFixture fixture;
  late LoopbackMediaTransport transport;
  setUp(() {
    fixture = MediaFixture();
    transport = LoopbackMediaTransport(
      fixture.access,
      fixture.session,
      clientFactory: () => fixture.edge,
    );
  });
  tearDown(() async {
    await transport.close();
    fixture.dispose();
  });

  test(
    'Range, Content-Range and exact bytes stream through the localhost route',
    () async {
      fixture.getHandler = (request) async {
        expect(request.headers['Range'], 'bytes=2-5');
        expect(request.headers['Cookie'], 'lease=ok');
        return http.Response.bytes(
          [2, 3, 4, 5],
          206,
          headers: {
            'content-type': 'video/mp4',
            'content-range': 'bytes 2-5/8',
            'accept-ranges': 'bytes',
          },
        );
      };
      final source = await transport.open(MediaFixture.source);
      expect(source.uri.host, '127.0.0.1');
      expect(source.uri.toString(), isNot(contains('lease')));
      final result = await http.get(
        source.uri,
        headers: {'Range': 'bytes=2-5'},
      );
      expect(result.statusCode, 206);
      expect(result.bodyBytes, [2, 3, 4, 5]);
      expect(result.headers['content-range'], 'bytes 2-5/8');
      await source.close();
    },
  );
  test(
    'expired permission is renewed on a later native Range request',
    () async {
      fixture.getHandler = (_) async =>
          http.Response.bytes([1], 206, headers: {'content-type': 'video/mp4'});
      final source = await transport.open(MediaFixture.source);
      await http.get(source.uri, headers: {'Range': 'bytes=0-0'});
      fixture.elapsed = const Duration(seconds: 100);
      await http.get(source.uri, headers: {'Range': 'bytes=1-1'});
      expect(fixture.grants, 2);
    },
  );
  test(
    'logout invalidates the route before any further upstream request',
    () async {
      final source = await transport.open(MediaFixture.source);
      await fixture.session.logout();
      final result = await http.get(source.uri);
      expect(result.statusCode, 404);
      expect(fixture.gets, 0);
    },
  );
  test(
    'redirects cannot forward media cookies to a third-party host',
    () async {
      fixture.getHandler = (_) async => http.Response(
        '',
        302,
        headers: {'location': 'https://evil.example/file'},
      );
      final source = await transport.open(MediaFixture.source);
      final result = await http.get(source.uri);
      expect(result.statusCode, 502);
      expect(
        fixture.edgeRequests.every((r) => r.url.host == 'media.example'),
        isTrue,
      );
    },
  );
  test('unknown routes and mutation methods are rejected', () async {
    final source = await transport.open(MediaFixture.source);
    expect(
      (await http.get(source.uri.replace(path: '/unknown'))).statusCode,
      404,
    );
    expect((await http.post(source.uri)).statusCode, 405);
    expect(fixture.gets, 0);
  });
  test(
    'segmented playlists fail explicitly rather than losing authorization',
    () async {
      await expectLater(
        transport.open('https://media.example/uploads/list.m3u8'),
        throwsA(isA<Exception>()),
      );
    },
  );

  test(
    'HTTP/1.1 keep-alive Range response preserves fixed Content-Length without chunked encoding',
    () async {
      fixture.getHandler = (_) async => http.Response.bytes(
        [10, 20, 30, 40],
        206,
        headers: {
          'content-type': 'video/mp4',
          'content-length': '4',
          'content-range': 'bytes 100-103/500',
          'accept-ranges': 'bytes',
        },
      );
      final source = await transport.open(MediaFixture.source);
      final socket = await Socket.connect(source.uri.host, source.uri.port);
      addTearDown(socket.destroy);
      socket.write(
        'GET ${source.uri.path} HTTP/1.1\r\n'
        'Host: ${source.uri.host}:${source.uri.port}\r\n'
        'Connection: keep-alive\r\n'
        'Range: bytes=100-103\r\n\r\n',
      );
      await socket.flush();
      final firstChunk = await socket.first.timeout(const Duration(seconds: 5));
      final raw = String.fromCharCodes(firstChunk).toLowerCase();
      expect(raw, contains('content-length: 4'));
      expect(raw, isNot(contains('transfer-encoding: chunked')));
      await source.close();
    },
  );

  test(
    'reuses one http.Client across GET and HEAD Range requests and resets on logout and close',
    () async {
      final created = <_TrackingClient>[];
      final scopedTransport = LoopbackMediaTransport(
        fixture.access,
        fixture.session,
        clientFactory: () {
          final client = _TrackingClient(
            (request) => fixture.edge.send(request),
          );
          created.add(client);
          return client;
        },
      );
      addTearDown(scopedTransport.close);

      fixture.getHandler = (request) async => http.Response.bytes(
        request.method == 'HEAD' ? const [] : const [1, 2, 3, 4],
        206,
        headers: {
          'content-type': 'video/mp4',
          'content-length': '4',
          'content-range': 'bytes 0-3/16',
          'accept-ranges': 'bytes',
        },
      );

      final firstSource = await scopedTransport.open(MediaFixture.source);
      expect(
        (await http.get(
          firstSource.uri,
          headers: {'Range': 'bytes=0-3'},
        )).statusCode,
        206,
      );
      expect(
        (await http.head(
          firstSource.uri,
          headers: {'Range': 'bytes=0-3'},
        )).statusCode,
        206,
      );
      expect(
        (await http.get(
          firstSource.uri,
          headers: {'Range': 'bytes=4-7'},
        )).statusCode,
        206,
      );
      expect(created, hasLength(1));
      expect(created.single.closeCalls, 0);

      await fixture.session.logout();
      expect(created.single.closeCalls, 1);

      final secondSource = await scopedTransport.open(MediaFixture.source);
      expect(
        (await http.get(
          secondSource.uri,
          headers: {'Range': 'bytes=0-3'},
        )).statusCode,
        206,
      );
      expect(created, hasLength(2));
      expect(created.last.closeCalls, 0);

      await scopedTransport.close();
      expect(created.last.closeCalls, 1);
    },
  );

  test(
    'closing a source or disconnecting a socket aborts only that request without closing the shared client',
    () async {
      var clientFactoryCalls = 0;
      late _TrackingClient sharedClient;
      Completer<void>? requestStarted;
      Completer<void>? requestAborted;
      var blockNext = false;

      final scopedTransport = LoopbackMediaTransport(
        fixture.access,
        fixture.session,
        clientFactory: () {
          clientFactoryCalls++;
          sharedClient = _TrackingClient((request) async {
            expect(request, isA<http.AbortableRequest>());
            final abortable = request as http.AbortableRequest;
            if (blockNext) {
              blockNext = false;
              requestStarted?.complete();
              final completer = Completer<http.StreamedResponse>();
              unawaited(
                abortable.abortTrigger?.whenComplete(() {
                  if (!(requestAborted?.isCompleted ?? true)) {
                    requestAborted?.complete();
                  }
                  if (!completer.isCompleted) {
                    completer.completeError(
                      http.RequestAbortedException(request.url),
                    );
                  }
                }),
              );
              return completer.future;
            }
            return http.StreamedResponse(
              Stream<List<int>>.value(const [7, 8, 9, 10]),
              206,
              contentLength: 4,
              headers: const {
                'content-type': 'video/mp4',
                'content-range': 'bytes 0-3/16',
                'accept-ranges': 'bytes',
              },
            );
          });
          return sharedClient;
        },
      );
      addTearDown(scopedTransport.close);

      final sourceA = await scopedTransport.open(MediaFixture.source);
      final sourceB = await scopedTransport.open(MediaFixture.source);

      // 1) Closing sourceA aborts its in-flight request without closing the shared client.
      requestStarted = Completer<void>();
      requestAborted = Completer<void>();
      blockNext = true;
      final pendingA = http.get(sourceA.uri, headers: {'Range': 'bytes=0-3'});
      await requestStarted.future.timeout(const Duration(seconds: 5));
      await sourceA.close();
      await requestAborted.future.timeout(const Duration(seconds: 5));
      await pendingA.timeout(const Duration(seconds: 5));
      expect(sharedClient.closeCalls, 0);

      final okB = await http.get(sourceB.uri, headers: {'Range': 'bytes=0-3'});
      expect(okB.statusCode, 206);
      expect(okB.bodyBytes, [7, 8, 9, 10]);
      expect(clientFactoryCalls, 1);

      // 2) Disconnecting a client socket mid-stream aborts only that upstream request.
      final streamController = StreamController<List<int>>();
      addTearDown(streamController.close);
      requestAborted = Completer<void>();
      final streamTransport = LoopbackMediaTransport(
        fixture.access,
        fixture.session,
        clientFactory: () {
          clientFactoryCalls++;
          sharedClient = _TrackingClient((request) async {
            expect(request, isA<http.AbortableRequest>());
            final abortable = request as http.AbortableRequest;
            if (blockNext) {
              blockNext = false;
              unawaited(
                abortable.abortTrigger?.whenComplete(() {
                  if (!(requestAborted?.isCompleted ?? true)) {
                    requestAborted?.complete();
                  }
                }),
              );
              return http.StreamedResponse(
                streamController.stream,
                206,
                contentLength: 1024,
                headers: const {
                  'content-type': 'video/mp4',
                  'content-range': 'bytes 0-1023/2048',
                  'accept-ranges': 'bytes',
                },
              );
            }
            return http.StreamedResponse(
              Stream<List<int>>.value(const [7, 8, 9, 10]),
              206,
              contentLength: 4,
              headers: const {
                'content-type': 'video/mp4',
                'content-range': 'bytes 0-3/16',
                'accept-ranges': 'bytes',
              },
            );
          });
          return sharedClient;
        },
      );
      addTearDown(streamTransport.close);

      final streamSource = await streamTransport.open(MediaFixture.source);
      clientFactoryCalls = 0;
      blockNext = true;
      final socket = await Socket.connect(
        streamSource.uri.host,
        streamSource.uri.port,
      );
      socket.write(
        'GET ${streamSource.uri.path} HTTP/1.1\r\n'
        'Host: ${streamSource.uri.host}:${streamSource.uri.port}\r\n'
        'Range: bytes=0-1023\r\n\r\n',
      );
      await socket.flush();
      streamController.add(const [1, 2, 3, 4]);
      await socket.first.timeout(const Duration(seconds: 5));
      socket.destroy();
      // Push another chunk so the loopback socket observes the peer reset.
      for (var i = 0; i < 4 && !requestAborted.isCompleted; i++) {
        streamController.add(List<int>.filled(64, i));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await requestAborted.future.timeout(const Duration(seconds: 5));
      expect(sharedClient.closeCalls, 0);

      final okAfterDisconnect = await http.get(
        streamSource.uri,
        headers: {'Range': 'bytes=0-3'},
      );
      expect(okAfterDisconnect.statusCode, 206);
      expect(okAfterDisconnect.bodyBytes, [7, 8, 9, 10]);
      expect(clientFactoryCalls, 1);
      await streamSource.close();
      await sourceB.close();
    },
  );

  test(
    'sequential Range requests reuse a single upstream TCP connection',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      final remotePorts = <int>{};
      upstream.listen((request) async {
        final port = request.connectionInfo?.remotePort;
        if (port != null) remotePorts.add(port);
        final body = List<int>.filled(1024, 42);
        request.response.statusCode = HttpStatus.partialContent;
        request.response.headers.set('content-type', 'video/mp4');
        request.response.headers.set('content-range', 'bytes 0-1023/20480');
        request.response.headers.set('accept-ranges', 'bytes');
        request.response.contentLength = body.length;
        request.response.add(body);
        await request.response.close();
      });

      var clientFactoryCalls = 0;
      final ioTransport = LoopbackMediaTransport(
        fixture.access,
        fixture.session,
        clientFactory: () {
          clientFactoryCalls++;
          return http.Client();
        },
      );
      addTearDown(ioTransport.close);

      final mediaUrl = 'http://127.0.0.1:${upstream.port}/video.mp4';
      final source = await ioTransport.open(mediaUrl);
      final playerClient = http.Client();
      addTearDown(playerClient.close);

      for (var i = 0; i < 20; i++) {
        final start = i * 1024;
        final end = start + 1023;
        final response = await playerClient.get(
          source.uri,
          headers: {'Range': 'bytes=$start-$end'},
        );
        expect(response.statusCode, 206);
        expect(response.bodyBytes.length, 1024);
      }

      expect(clientFactoryCalls, 1);
      expect(remotePorts, hasLength(1));
      await source.close();
    },
  );
}
