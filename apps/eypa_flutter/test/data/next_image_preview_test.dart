import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/media_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  const cookie =
      'euframe_media=fixture-media; Domain=.eqmemory.cn; Path=/; Max-Age=600; Secure; HttpOnly';

  test(
    'guest image preview coalesces session-bound /api/v1/media/{id}/grants with CSRF header',
    () async {
      final owner = NextFixture((_) => null);
      addTearDown(owner.dispose);
      final apiCalls = <String>[];
      final api = ApiClient(
        baseUri: Uri.parse('https://next.eqmemory.cn/'),
        client: MockClient((request) async {
          apiCalls.add(request.url.path);
          if (request.url.path == '/api/v1/media/session') {
            return jsonResponse(null, headers: {'set-cookie': cookie});
          }
          expect(request.url.path, '/api/v1/media/71/grants');
          expect(request.method, 'POST');
          expect(request.headers['X-EUFrame-CSRF'], '1');
          expect(request.headers['Cookie'], 'euframe_media=fixture-media');
          expect(request.headers.containsKey('Origin'), isFalse);
          expect(jsonDecode(request.body), {'purpose': 'PREVIEW'});
          return jsonResponse({
            'data': {
              'url': 'https://file.eqmemory.cn/v2/o/fixture?e=9999999999&s=sig',
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 5))
                  .toIso8601String(),
              'credentials': 'include',
              'headers': <String, String>{},
            },
          });
        }),
      );
      addTearDown(api.close);
      var gets = 0;
      final gateway = NextMediaGateway(NextClient(api, owner.session));
      final access = MediaAccessCoordinator(
        gateway,
        owner.session,
        transport: MockClient((request) async {
          gets++;
          expect(request.headers['Cookie'], 'euframe_media=fixture-media');
          expect(request.headers['Referer'], 'https://next.eqmemory.cn/');
          expect(request.followRedirects, isFalse);
          return http.Response.bytes(
            [1, 2, 3],
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
      final cache = MediaImageCache(access, owner.session);
      addTearDown(() {
        cache.dispose();
        access.dispose();
      });
      await Future.wait(List.generate(8, (_) => cache.load('eypa-asset:71')));
      expect(gets, 1);
      expect(apiCalls, ['/api/v1/media/session', '/api/v1/media/71/grants']);
    },
  );

  test(
    'logged-in image preview uses POST /api/v1/media/{id}/grants directly',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/session') {
          return jsonResponse(
            null,
            headers: {
              'set-cookie':
                  'euframe_media=fixture; Path=/; Max-Age=600; Secure; HttpOnly',
            },
          );
        }
        expect(request.url.path, '/api/v1/media/71/grants');
        expect(request.headers['Authorization'], 'Bearer access-first');
        return {
          'url': 'https://provider.example/object?signature=fixture',
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 10))
              .toIso8601String(),
          'credentials': 'omit',
          'headers': <String, String>{},
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'fixture');
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);
      final grant = await gateway.imagePreview(
        '/api/v1/media/71/content',
        fixture.session.token,
      );
      expect(grant.uri.host, 'provider.example');
      expect(grant.headers, isEmpty);
      expect(grant.lifetime, const Duration(minutes: 2));
    },
  );

  test(
    'a denied guest image grant fails closed without requesting a download grant',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/session') {
          return jsonResponse(
            null,
            headers: {
              'set-cookie':
                  'euframe_media=fixture; Path=/; Max-Age=600; Secure; HttpOnly',
            },
          );
        }
        return jsonResponse({
          'status': 403,
          'code': 'content.rating_restricted',
        }, status: 403);
      });
      addTearDown(fixture.dispose);
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);
      await expectLater(
        gateway.imagePreview('eypa-asset:71', ''),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
      expect(fixture.requests, hasLength(2));
    },
  );

  test(
    'external provider guest deliveries omit cookies when credentials is omit',
    () async {
      final fixture = NextFixture(
        (request) => request.url.path == '/api/v1/media/session'
            ? jsonResponse(
                null,
                headers: {
                  'set-cookie':
                      'euframe_media=fixture; Path=/; Max-Age=600; Secure; HttpOnly',
                },
              )
            : {
                'url': 'https://provider.example/object?signature=fixture',
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 1))
                    .toIso8601String(),
                'credentials': 'omit',
              },
      );
      addTearDown(fixture.dispose);
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);
      final grant = await gateway.imagePreview('eypa-asset:71', '');
      expect(grant.uri.host, 'provider.example');
      expect(grant.headers.containsKey('Cookie'), isFalse);
      expect(fixture.requests.last.url.path, '/api/v1/media/71/grants');
    },
  );

  test(
    'an identity change during grant issuance cannot expose the old grant',
    () async {
      final gate = Completer<http.Response>();
      var grantStarted = false;
      final fixture = NextFixture((_) => null);
      addTearDown(fixture.dispose);
      final api = ApiClient(
        baseUri: Uri.parse('https://next.eqmemory.cn/'),
        client: MockClient((request) {
          if (request.url.path == '/api/v1/media/session') {
            return Future.value(
              jsonResponse(null, headers: {'set-cookie': cookie}),
            );
          }
          grantStarted = true;
          return gate.future;
        }),
      );
      addTearDown(api.close);
      final gateway = NextMediaGateway(NextClient(api, fixture.session));
      addTearDown(gateway.dispose);
      final pending = gateway.imagePreview('eypa-asset:71', '');
      final checked = expectLater(pending, throwsA(isA<ApiException>()));
      await pumpEventQueue();
      expect(grantStarted, isTrue);
      await fixture.session.login('second', 'fixture');
      gate.complete(
        jsonResponse({
          'data': {
            'url': 'https://file.eqmemory.cn/v2/o/fixture?e=9999999999&s=sig',
            'expiresAt': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 5))
                .toIso8601String(),
            'credentials': 'include',
          },
        }),
      );
      await checked;
    },
  );
}
