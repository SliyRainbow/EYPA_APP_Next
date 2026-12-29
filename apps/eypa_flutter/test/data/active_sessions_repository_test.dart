import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/domain/models/active_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/media_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'NextAccountRepository lists active sessions and decodes channels, timestamps and current flag',
    () async {
      final fixture = NextFixture((request) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/auth/sessions');
        expect(request.headers['Authorization'], 'Bearer access-first');
        return [
          {
            'id': '101',
            'familyId': 'fam-web',
            'clientChannel': 'WEB',
            'issuedAt': '2026-12-28T02:30:00Z',
            'expiresAt': '2027-01-27T02:30:00Z',
            'current': false,
          },
          {
            'id': '102',
            'familyId': 'fam-native',
            'clientChannel': 'NATIVE',
            'issuedAt': '2026-12-29T01:15:00Z',
            'expiresAt': '2027-01-28T01:15:00Z',
            'current': true,
          },
          {
            'id': '103',
            'familyId': 'fam-other',
            'clientChannel': 'DESKTOP',
            'issuedAt': '2026-12-27T00:00:00Z',
            'expiresAt': '2027-01-26T00:00:00Z',
            'current': false,
          },
        ];
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      final repository = NextAccountRepository(
        fixture.api,
        client: fixture.client,
      );
      final sessions = await repository.listActiveSessions();

      expect(sessions, hasLength(3));
      expect(sessions[0].id, '101');
      expect(sessions[0].familyId, 'fam-web');
      expect(sessions[0].channel, SessionChannel.web);
      expect(sessions[0].issuedAt, '2026-12-28 10:30');
      expect(sessions[0].expiresAt, '2027-01-27 10:30');
      expect(sessions[0].current, isFalse);

      expect(sessions[1].id, '102');
      expect(sessions[1].channel, SessionChannel.native);
      expect(sessions[1].issuedAt, '2026-12-29 09:15');
      expect(sessions[1].current, isTrue);

      expect(sessions[2].channel, SessionChannel.unknown);
    },
  );

  test(
    'NextAccountRepository revokes single session and other sessions with 204 handling',
    () async {
      final calls = <String>[];
      final fixture = NextFixture((request) {
        calls.add('${request.method} ${request.url.path}');
        expect(request.headers['Authorization'], 'Bearer access-first');
        if (request.url.path == '/api/v1/auth/sessions/missing') {
          return jsonResponse({'message': '会话不存在'}, status: 404);
        }
        return http.Response('', 204);
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      final repository = NextAccountRepository(
        fixture.api,
        client: fixture.client,
      );
      await repository.revokeSession('101');
      await repository.revokeOtherSessions();

      expect(calls, [
        'DELETE /api/v1/auth/sessions/101',
        'DELETE /api/v1/auth/sessions/others',
      ]);

      await expectLater(
        repository.revokeSession('   '),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      await expectLater(
        repository.revokeSession('missing'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
    },
  );

  test(
    'DemoAccountRepository rejects active session operations in offline demo mode',
    () async {
      final demo = DemoAccountRepository();
      await expectLater(
        demo.listActiveSessions(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('离线演示'),
          ),
        ),
      );
      await expectLater(
        demo.revokeSession('101'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('离线演示'),
          ),
        ),
      );
      await expectLater(
        demo.revokeOtherSessions(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('离线演示'),
          ),
        ),
      );
    },
  );
}
