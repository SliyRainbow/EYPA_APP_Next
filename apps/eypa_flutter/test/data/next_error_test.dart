import 'dart:convert';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/next/next_error.dart';
import 'package:eypa/data/next/next_response.dart';
import 'package:eypa/features/auth/login_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/account_fixture.dart';

void main() {
  test(
    'OAuth token exchange rejection displays mapped error without persisting a session',
    () async {
      final store = MemoryTokenStore();
      final api = ApiClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': 'invalid_grant',
              'error_description': 'unsafe-response-must-not-display',
            }),
            400,
          ),
        ),
      );
      final launcher = FakeOAuthLauncher(
        onAuthorizeOpened: (url, self) => self.emitCallback(
          Uri.parse(
            'eypa://oauth/callback?code=efc_expired&state=${url.queryParameters['state']}',
          ),
        ),
      );
      final session = Session(
        NextAccountRepository(api, oauth: launcher),
        store,
      );
      final model = LoginViewModel(session);
      addTearDown(() {
        model.dispose();
        session.dispose();
        launcher.dispose();
        api.close();
      });
      expect(await model.authorize(), isFalse);
      expect(model.error, '授权已过期或已失效，请重新登录');
      expect(session.isLoggedIn, isFalse);
      expect(await store.read(), isNull);
    },
  );

  test(
    'user cancellation in browser sets informational message rather than error',
    () async {
      final store = MemoryTokenStore();
      final api = ApiClient(
        client: MockClient((_) async => throw StateError('must not exchange')),
      );
      final launcher = FakeOAuthLauncher(
        onAuthorizeOpened: (url, self) => self.emitCallback(
          Uri.parse(
            'eypa://oauth/callback?error=access_denied&state=${url.queryParameters['state']}',
          ),
        ),
      );
      final session = Session(
        NextAccountRepository(api, oauth: launcher),
        store,
      );
      final model = LoginViewModel(session);
      addTearDown(() {
        model.dispose();
        session.dispose();
        launcher.dispose();
        api.close();
      });
      expect(await model.authorize(), isFalse);
      expect(model.error, isNull);
      expect(model.message, '已取消授权登录');
      expect(session.isLoggedIn, isFalse);
    },
  );

  test(
    'RFC 9457 Problem Details status and string error codes stay distinct',
    () {
      final expired = nextApiError(401, {
        'status': 401,
        'code': 'auth.access_expired',
      });
      expect(expired.statusCode, 401);
      expect(expired.errorCode, 'auth.access_expired');
      expect(
        nextApiError(401, {'code': 'auth.refresh_rejected'}).message,
        contains('重新登录'),
      );
      final rating = nextApiError(403, {
        'status': 403,
        'code': 'content.rating_restricted',
      });
      expect(rating.errorCode, 'content.rating_restricted');
      expect(rating.message, contains('分级限制'));
      final closed = nextApiError(403, {
        'status': 403,
        'code': 'interaction.comments_closed',
      });
      expect(closed.statusCode, 403);
      expect(closed.errorCode, 'interaction.comments_closed');
      expect(closed.message, '评论功能已关闭');
      expect(nextData(null), isNull);
      expect(
        () => nextData({'status': 401, 'code': 'auth.access_expired'}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
    },
  );

  test(
    'known codes and verified details are mapped without reflecting arbitrary data',
    () {
      expect(
        nextApiError(403, {'code': 'auth.account_disabled'}).message,
        '账号已停用，请联系管理员',
      );
      expect(
        nextApiError(403, {
          'detail': '账号已被封禁，请联系管理员',
          'code': 'api.forbidden',
        }).message,
        '账号已被封禁，请联系管理员',
      );
      for (final body in [
        null,
        {'status': 403, 'detail': 'private-cookie'},
        {
          'code': 'unknown.secret',
          'data': {'token': 'private-cookie'},
        },
      ]) {
        expect(nextApiError(403, body).message, '当前账号无权执行此操作或查看此内容');
      }
      expect(
        nextApiError(429, {'code': 'api.rate_limited'}).message,
        contains('频繁'),
      );
      expect(
        nextApiError(503, {'code': 'system.maintenance_mode'}).message,
        contains('维护'),
      );
    },
  );

  test(
    'HTML gateway failures retain the HTTP status, without rendering the body',
    () async {
      final api = ApiClient(
        client: MockClient(
          (_) async => http.Response('<html>private-cookie</html>', 503),
        ),
      );
      addTearDown(api.close);
      await expectLater(
        api.exchange('GET', '/api/v1/test', decodeError: nextApiError),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 503)
              .having((e) => e.message, 'message', '服务暂不可用，请稍后重试'),
        ),
      );
    },
  );
}
