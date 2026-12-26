import 'dart:async';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_credentials.dart';
import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:eypa/domain/models/download_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import '../support/media_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'asset previews coalesce media sessions and omit credentials for presigned URLs',
    () async {
      final fixture = NextFixture(
        (request) => request.url.path == '/api/v1/media/session'
            ? jsonResponse(
                null,
                headers: {
                  'set-cookie':
                      'euframe_media=media-fixture; Path=/; Max-Age=600; Secure; HttpOnly',
                },
              )
            : {
                'url': 'https://provider.example/file?signature=not-a-key',
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 1))
                    .toIso8601String(),
                'credentials': 'omit',
                'headers': <String, String>{},
              },
      );
      addTearDown(fixture.dispose);
      final gateway = NextMediaGateway(fixture.client);
      final access = MediaAccessCoordinator(gateway, fixture.session);
      addTearDown(access.dispose);
      final grants = await Future.wait(
        List.generate(10, (_) => access.authorize('eypa-asset:71')),
      );
      expect(grants.first.headers.containsKey('Cookie'), isFalse);
      expect(grants.first.headers.containsKey('Referer'), isFalse);
      expect(grants.first.headers.containsKey('Authorization'), isFalse);
      expect(grants.first.headers.containsKey('Sec-Fetch-Site'), isFalse);
      expect(await access.cacheKey('eypa-asset:71'), '0:asset:71');
      expect(
        fixture.requests.where(
          (request) => request.url.path == '/api/v1/media/session',
        ),
        hasLength(1),
      );
      expect(
        fixture.requests.where(
          (request) => request.url.path == '/api/v1/media/71/grants',
        ),
        hasLength(1),
      );
      expect(
        () => gateway.keyFor('https://provider.example/file?signature=secret'),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test('host-only cookies cannot be sent to a subdomain', () {
    final cookie = NextCookie.parse(
      'euframe_media=fixture; Path=/; Max-Age=60; Secure; HttpOnly',
      Uri.parse('https://next.example/'),
    ).single;
    expect(cookie.appliesTo(Uri.parse('https://next.example/file')), isTrue);
    expect(
      cookie.appliesTo(Uri.parse('https://sub.next.example/file')),
      isFalse,
    );
    expect(cookie.appliesTo(Uri.parse('http://next.example/file')), isFalse);
  });

  test('shared media cookies are allowed only on the configured NEXT domain', () {
    const header =
        'euframe_media=fixture; Domain=.eqmemory.cn; Path=/; Max-Age=60; Secure; HttpOnly';
    expect(
      NextCookie.parse(header, Uri.parse('https://next.example/')),
      isEmpty,
    );
    final cookie = NextCookie.parse(
      header,
      Uri.parse('https://next.eqmemory.cn/'),
    ).single;
    expect(
      cookie.appliesTo(Uri.parse('https://file.eqmemory.cn/v2/o/file')),
      isTrue,
    );
    expect(
      cookie.appliesTo(Uri.parse('https://eqmemory.cn.evil.example/file')),
      isFalse,
    );
  });

  test(
    'logged-in Worker gateway grants send only euframe_media cookie and never account Bearer tokens',
    () async {
      final fixture = NextFixture((_) => null);
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final api = ApiClient(
        baseUri: Uri.parse('https://next.eqmemory.cn/'),
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/media/session') {
            return jsonResponse(
              null,
              headers: {
                'set-cookie':
                    'euframe_media=media-fixture; Domain=.eqmemory.cn; Path=/; Max-Age=600; Secure; HttpOnly',
              },
            );
          }
          expect(request.url.path, '/api/v1/media/71/grants');
          expect(request.headers['Authorization'], 'Bearer access-first');
          expect(request.headers['Cookie'], 'euframe_media=media-fixture');
          return jsonResponse({
            'data': {
              'url': 'https://file.eqmemory.cn/v2/o/fixture?e=9999999999&s=sig',
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 20))
                  .toIso8601String(),
              'credentials': 'include',
              'headers': <String, String>{},
            },
          });
        }),
      );
      addTearDown(api.close);
      final gateway = NextMediaGateway(NextClient(api, fixture.session));
      addTearDown(gateway.dispose);
      final grant = await gateway.preview(
        'eypa-asset:71',
        fixture.session.token,
      );
      expect(grant.headers['Cookie'], 'euframe_media=media-fixture');
      expect(grant.headers['Referer'], 'https://next.eqmemory.cn/');
      expect(grant.headers.containsKey('Authorization'), isFalse);
      expect(grant.uri.host, 'file.eqmemory.cn');
    },
  );

  test(
    'logged-in native OPEN gateway grants (credentials=omit) send Origin/Referer for Cloudflare WAF without Cookie',
    () async {
      final fixture = NextFixture((_) => null);
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final api = ApiClient(
        baseUri: Uri.parse('https://next.eqmemory.cn/'),
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/media/session') {
            return jsonResponse(
              null,
              headers: {
                'set-cookie':
                    'euframe_media=media-fixture; Domain=.eqmemory.cn; Path=/; Max-Age=600; Secure; HttpOnly',
              },
            );
          }
          return jsonResponse({
            'data': {
              'url':
                  'https://file.eqmemory.cn/v2/o/open-grant?e=9999999999&s=sig',
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 20))
                  .toIso8601String(),
              'credentials': 'omit',
              'headers': <String, String>{},
            },
          });
        }),
      );
      addTearDown(api.close);
      final gateway = NextMediaGateway(NextClient(api, fixture.session));
      addTearDown(gateway.dispose);
      final grant = await gateway.imagePreview(
        'eypa-asset:71',
        fixture.session.token,
      );
      expect(grant.headers['Origin'], 'https://next.eqmemory.cn');
      expect(grant.headers['Referer'], 'https://next.eqmemory.cn/');
      expect(grant.headers.containsKey('Cookie'), isFalse);
      expect(grant.headers.containsKey('Authorization'), isFalse);
    },
  );

  test(
    'local storage media ticket is forwarded only to same-origin content path',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/session') {
          return jsonResponse(
            null,
            headers: {
              'set-cookie':
                  'euframe_media=media-fixture; Path=/; Max-Age=600; Secure; HttpOnly',
            },
          );
        }
        return {
          'url': '/api/v1/media/71/content?disposition=inline',
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 5))
              .toIso8601String(),
          'credentials': 'omit',
          'headers': {'Authorization': 'Bearer scoped-media-ticket'},
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);
      final grant = await gateway.preview(
        'eypa-asset:71',
        fixture.session.token,
      );
      expect(grant.headers['Authorization'], 'Bearer scoped-media-ticket');
      expect(grant.headers.containsKey('Cookie'), isFalse);
    },
  );

  test(
    'an insecure media session fails before access or download grants',
    () async {
      final fixture = NextFixture(
        (_) => jsonResponse(
          null,
          headers: {
            'set-cookie':
                'euframe_media=fixture; Path=/; Max-Age=600; HttpOnly',
          },
        ),
      );
      addTearDown(fixture.dispose);
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);
      await expectLater(
        gateway.grant(
          const DownloadRequest(source: 'eypa-asset:71', name: 'file'),
          '',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(fixture.requests, hasLength(1));
    },
  );

  test(
    'identity change during media-session establishment cannot request a grant',
    () async {
      final gate = Completer<void>();
      final fixture = NextFixture((_) async {
        await gate.future;
        return jsonResponse(
          null,
          headers: {
            'set-cookie':
                'euframe_media=fixture; Path=/; Max-Age=600; Secure; HttpOnly',
          },
        );
      });
      addTearDown(fixture.dispose);
      final gateway = NextMediaGateway(fixture.client);
      final access = MediaAccessCoordinator(gateway, fixture.session);
      addTearDown(access.dispose);
      final grant = access.authorize('eypa-asset:71');
      final checked = expectLater(grant, throwsA(isA<ApiException>()));
      await pumpEventQueue();
      await fixture.session.login('first', 'secret');
      gate.complete();
      await checked;
      expect(fixture.requests, hasLength(1));
    },
  );

  test(
    'warmUp pre-establishes media session once for image previews',
    () async {
      var sessions = 0;
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/session') {
          sessions++;
          return jsonResponse(
            null,
            headers: {
              'set-cookie':
                  'euframe_media=warm; Path=/; Max-Age=600; Secure; HttpOnly',
            },
          );
        }
        return {
          'url': 'https://next.example/api/v1/media/71/content',
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 5))
              .toIso8601String(),
          'credentials': 'include',
        };
      });
      addTearDown(fixture.dispose);
      final gateway = NextMediaGateway(fixture.client);
      final access = MediaAccessCoordinator(gateway, fixture.session);
      addTearDown(access.dispose);
      await access.warmUp();
      final grant = await gateway.imagePreview('eypa-asset:71', '');
      expect(sessions, 1);
      expect(grant.headers['Cookie'], 'euframe_media=warm');
    },
  );
}
