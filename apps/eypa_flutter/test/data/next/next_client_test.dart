import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_credentials.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/repositories/account_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../../support/account_fixture.dart';

String _encodedCredential(String access, String refresh) => NextCredentials(
  access,
  refresh,
  DateTime.now().toUtc().add(const Duration(hours: 1)),
).encode();

class _RenewableAccountFixture extends AccountFixture
    implements RenewableAccountRepository {
  _RenewableAccountFixture({
    required this.initialCredential,
    required this.onRenew,
  });

  final String initialCredential;
  final Future<String> Function(String credential) onRenew;
  int renewCalls = 0;

  @override
  Future<AuthenticatedUser> authorize({
    AuthMode authMode = AuthMode.login,
  }) async => AuthenticatedUser(
    const UserProfile(1, 'first', '', '', ''),
    initialCredential,
  );

  @override
  bool needsRenewal(String credential) => false;

  @override
  Future<String> renew(String credential) {
    renewCalls++;
    return onRenew(credential);
  }

  @override
  Future<void> revoke(String credential) async {}
}

http.Response _jsonResponse(Object? body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  group('NextClient.request', () {
    test(
      'retries GET on 401 auth.access_expired with refreshed token and identical query and headers',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            if (requests.length == 1) {
              return _jsonResponse({
                'status': 401,
                'code': 'auth.access_expired',
              }, statusCode: 401);
            }
            return _jsonResponse({
              'data': {'ok': true},
            });
          }),
        );
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) async => _encodedCredential('access-new', 'refresh-new'),
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await session.authorize();
        final result = await client.request(
          'GET',
          '/api/v1/feed',
          query: const {'page': '2', 'sort': 'hot'},
          extraHeaders: const {'X-Custom': 'value', 'X-Trace': 'trace-1'},
          requireLogin: true,
        );

        expect(result, const {'ok': true});
        expect(accounts.renewCalls, 1);
        expect(requests, hasLength(2));

        final initial = requests[0];
        final retry = requests[1];
        expect(initial.method, 'GET');
        expect(retry.method, initial.method);
        expect(retry.url, initial.url);
        expect(retry.url.path, '/api/v1/feed');
        expect(retry.url.queryParameters, const {'page': '2', 'sort': 'hot'});
        expect(initial.headers['Authorization'], 'Bearer access-old');
        expect(retry.headers['Authorization'], 'Bearer access-new');
        expect(initial.headers['X-Custom'], 'value');
        expect(retry.headers['X-Custom'], initial.headers['X-Custom']);
        expect(initial.headers['X-Trace'], 'trace-1');
        expect(retry.headers['X-Trace'], initial.headers['X-Trace']);
        expect(retry.headers['Accept'], initial.headers['Accept']);
      },
    );

    test(
      'retries GET on 401 auth.access_expired with identical JSON body',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            if (requests.length == 1) {
              return _jsonResponse({
                'status': 401,
                'code': 'auth.access_expired',
              }, statusCode: 401);
            }
            return _jsonResponse({
              'data': {'matched': 1},
            });
          }),
        );
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) async => _encodedCredential('access-new', 'refresh-new'),
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await session.authorize();
        final result = await client.request(
          'GET',
          '/api/v1/search',
          query: const {'tab': 'video'},
          body: const {'keyword': 'eypa', 'limit': 10},
          extraHeaders: const {'X-Client': 'flutter'},
        );

        expect(result, const {'matched': 1});
        expect(accounts.renewCalls, 1);
        expect(requests, hasLength(2));

        final initial = requests[0];
        final retry = requests[1];
        expect(retry.url, initial.url);
        expect(initial.headers['Authorization'], 'Bearer access-old');
        expect(retry.headers['Authorization'], 'Bearer access-new');
        expect(retry.headers['X-Client'], 'flutter');
        expect(
          initial.headers['Content-Type'],
          'application/json; charset=utf-8',
        );
        expect(retry.headers['Content-Type'], initial.headers['Content-Type']);
        expect(retry.body, initial.body);
        expect(jsonDecode(retry.body), const {'keyword': 'eypa', 'limit': 10});
      },
    );

    test(
      'retries GET on 401 auth.access_expired with identical rawBytes and contentType',
      () async {
        final payload = Uint8List.fromList(const [0x01, 0x02, 0x03, 0x04]);
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            if (requests.length == 1) {
              return _jsonResponse({
                'status': 401,
                'code': 'auth.access_expired',
              }, statusCode: 401);
            }
            return _jsonResponse({
              'data': {'bytes': 4},
            });
          }),
        );
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) async => _encodedCredential('access-new', 'refresh-new'),
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await session.authorize();
        final result = await client.request(
          'GET',
          '/api/v1/binary',
          query: const {'kind': 'probe'},
          rawBytes: payload,
          contentType: 'application/vnd.eypa.probe+octet-stream',
          extraHeaders: const {'X-Probe': 'yes'},
        );

        expect(result, const {'bytes': 4});
        expect(accounts.renewCalls, 1);
        expect(requests, hasLength(2));

        final initial = requests[0];
        final retry = requests[1];
        expect(retry.url, initial.url);
        expect(initial.headers['Authorization'], 'Bearer access-old');
        expect(retry.headers['Authorization'], 'Bearer access-new');
        expect(retry.headers['X-Probe'], 'yes');
        expect(
          initial.headers['Content-Type'],
          'application/vnd.eypa.probe+octet-stream',
        );
        expect(retry.headers['Content-Type'], initial.headers['Content-Type']);
        expect(initial.bodyBytes, payload);
        expect(retry.bodyBytes, initial.bodyBytes);
      },
    );

    test(
      'does not refresh or retry non-GET requests on 401 auth.access_expired',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            return _jsonResponse({
              'status': 401,
              'code': 'auth.access_expired',
            }, statusCode: 401);
          }),
        );
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) async => _encodedCredential('access-new', 'refresh-new'),
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await session.authorize();
        await expectLater(
          client.request('POST', '/api/v1/posts', body: const {'title': 'hi'}),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.errorCode, 'errorCode', 'auth.access_expired'),
          ),
        );

        expect(accounts.renewCalls, 0);
        expect(requests, hasLength(1));
      },
    );

    test(
      'does not refresh or retry GET on 401 with non-expired errorCode',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            return _jsonResponse({
              'status': 401,
              'code': 'api.authentication_required',
            }, statusCode: 401);
          }),
        );
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) async => _encodedCredential('access-new', 'refresh-new'),
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await session.authorize();
        await expectLater(
          client.request('GET', '/api/v1/feed'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having(
                  (e) => e.errorCode,
                  'errorCode',
                  'api.authentication_required',
                ),
          ),
        );

        expect(accounts.renewCalls, 0);
        expect(requests, hasLength(1));
      },
    );

    test(
      'aborts retry when session generation changes during token refresh',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            return _jsonResponse({
              'status': 401,
              'code': 'auth.access_expired',
            }, statusCode: 401);
          }),
        );
        final renewCompleter = Completer<String>();
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) => renewCompleter.future,
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await session.authorize();
        final pending = client.request('GET', '/api/v1/feed');
        await Future<void>.delayed(Duration.zero);
        await session.logout();
        renewCompleter.complete(
          _encodedCredential('access-new', 'refresh-new'),
        );

        await expectLater(
          pending,
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
          ),
        );
        expect(requests, hasLength(1));
      },
    );

    test(
      'enforces requireLogin and attaches X-EUFrame-CSRF on anonymous mutations',
      () async {
        final requests = <http.Request>[];
        final api = ApiClient(
          baseUri: Uri.parse('https://next.example/'),
          client: MockClient((request) async {
            requests.add(request);
            return _jsonResponse({
              'data': {'accepted': true},
            });
          }),
        );
        final accounts = _RenewableAccountFixture(
          initialCredential: _encodedCredential('access-old', 'refresh-old'),
          onRenew: (_) async => _encodedCredential('access-new', 'refresh-new'),
        );
        final session = Session(accounts, MemoryTokenStore());
        final client = NextClient(api, session);
        addTearDown(() {
          session.dispose();
          api.close();
        });

        await expectLater(
          client.request('GET', '/api/v1/me', requireLogin: true),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.message, 'message', '请先登录'),
          ),
        );
        expect(requests, isEmpty);

        final response = await client.request(
          'POST',
          '/api/v1/public/ping',
          body: const {'ok': true},
          extraHeaders: const {'X-Extra': '1'},
        );
        expect(response, const {'accepted': true});
        expect(requests, hasLength(1));
        expect(requests.single.headers['X-EUFrame-CSRF'], '1');
        expect(requests.single.headers['X-Extra'], '1');
        expect(requests.single.headers.containsKey('Authorization'), isFalse);
      },
    );
  });
}
