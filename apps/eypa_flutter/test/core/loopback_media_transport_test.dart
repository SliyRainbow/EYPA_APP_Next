import 'dart:io';

import 'package:eypa/platform/playback/media_transport_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/media_fixture.dart';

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
}
