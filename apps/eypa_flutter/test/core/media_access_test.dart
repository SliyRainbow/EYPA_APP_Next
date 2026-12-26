import 'dart:async';
import 'package:eypa/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/media_fixture.dart';

void main() {
  late MediaFixture fixture;
  setUp(() => fixture = MediaFixture());
  tearDown(() => fixture.dispose());
  test('concurrent requests share one bounded authorization lease', () async {
    await Future.wait(
      List.generate(25, (_) => fixture.access.authorize(MediaFixture.source)),
    );
    expect(fixture.grants, 1);
    fixture.elapsed = const Duration(seconds: 100);
    await fixture.access.authorize(MediaFixture.source);
    expect(fixture.grants, 2);
  });
  test(
    'permission denial is backed off without another server request',
    () async {
      fixture.denied = true;
      for (var attempt = 0; attempt < 3; attempt++) {
        await expectLater(
          fixture.access.authorize(MediaFixture.source),
          throwsA(isA<ApiException>()),
        );
      }
      expect(fixture.grants, 1);
      fixture.elapsed = const Duration(seconds: 31);
      await expectLater(
        fixture.access.authorize(MediaFixture.source),
        throwsA(isA<ApiException>()),
      );
      expect(fixture.grants, 2);
    },
  );
  test(
    'identity changes invalidate cached and in-flight authorizations',
    () async {
      final gate = Completer<void>();
      fixture.grantGate = gate.future;
      final pending = fixture.access.authorize(MediaFixture.source);
      final checked = expectLater(pending, throwsA(isA<ApiException>()));
      await pumpEventQueue();
      await fixture.session.login('first', 'password');
      gate.complete();
      await checked;
      fixture.grantGate = null;
      await fixture.access.authorize(MediaFixture.source);
      expect(fixture.grants, 2);
    },
  );
  test('cache keys contain identity and source, never grant cookies', () async {
    final before = await fixture.access.cacheKey(MediaFixture.source);
    await fixture.session.login('first', 'password');
    final after = await fixture.access.cacheKey(MediaFixture.source);
    expect(before, isNot(after));
    expect(after, isNot(contains('lease=ok')));
    expect(after, isNot(contains('opaque.first')));
  });
  test(
    'one image permission renewal is permitted but never a redirect',
    () async {
      fixture.getHandler = (_) async => fixture.gets == 1
          ? http.Response('', 403)
          : http.Response.bytes(
              [1],
              200,
              headers: {'content-type': 'image/png'},
            );
      expect(await fixture.access.imageBytes(MediaFixture.source), [1]);
      expect(fixture.grants, 2);
      fixture.getHandler = (_) async => http.Response(
        '',
        307,
        headers: {'location': 'https://evil.example/file'},
      );
      await expectLater(
        fixture.access.imageBytes(MediaFixture.source),
        throwsA(isA<ApiException>()),
      );
      expect(
        fixture.edgeRequests.every((request) => !request.followRedirects),
        isTrue,
      );
    },
  );
  test('oversized image response is rejected', () async {
    fixture.getHandler = (_) async => http.Response.bytes(
      List.filled(12 * 1024 * 1024 + 1, 0),
      200,
      headers: {'content-type': 'image/png'},
    );
    await expectLater(
      fixture.access.imageBytes(MediaFixture.source),
      throwsA(isA<ApiException>()),
    );
  });
  test('image transport errors never expose a signed URI', () async {
    fixture.getHandler = (_) async => throw http.ClientException(
      'fixture failure',
      Uri.parse('https://media.example/object?signature=private'),
    );
    await expectLater(
      fixture.access.imageBytes(MediaFixture.source),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          '图片暂时无法加载',
        ),
      ),
    );
  });
}
