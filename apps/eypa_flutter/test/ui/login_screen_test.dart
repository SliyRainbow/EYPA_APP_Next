import 'dart:convert';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/features/auth/login_screen.dart';
import 'package:eypa/features/auth/login_view_model.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/account_fixture.dart';

ApiClient _oauthApi() => ApiClient(
  client: MockClient((request) async {
    if (request.url.path == '/api/oauth/token') {
      return http.Response(
        jsonEncode({
          'access_token': 'oauth-access-token',
          'refresh_token': 'sel.ver',
          'token_type': 'Bearer',
          'expires_in': 900,
          'scope': 'site:user',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path == '/api/v1/me/profile') {
      return http.Response(
        jsonEncode({
          'data': {'id': '7', 'username': 'rainbow', 'nickname': '云宝黛西'},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    throw StateError('Unexpected request: ${request.method} ${request.url}');
  }),
);

Future<void> _pumpLoginRoute(WidgetTester tester, LoginViewModel model) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LoginScreen(model: model),
              ),
            ),
            child: const Text('打开登录'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开登录'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'LoginScreen default login button opens /oauth/authorize without auth_mode and pops on completion',
    (tester) async {
      final api = _oauthApi();
      final launcher = FakeOAuthLauncher();
      final session = Session(
        NextAccountRepository(api, oauth: launcher),
        MemoryTokenStore(),
      );
      addTearDown(() {
        session.dispose();
        launcher.dispose();
        api.close();
      });

      await _pumpLoginRoute(tester, LoginViewModel(session));
      await tester.tap(find.widgetWithText(FilledButton, '账号登录'));
      await tester.pump();

      expect(launcher.openedUrls, hasLength(1));
      final uri = launcher.openedUrls.single;
      expect(uri.path, '/oauth/authorize');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters['code_challenge'], isNotEmpty);
      expect(uri.queryParameters['state'], isNotEmpty);
      expect(uri.queryParameters.containsKey('auth_mode'), isFalse);

      expect(find.text('正在等待授权…'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '取消'), findsOneWidget);

      launcher.emitCallback(
        Uri.parse(
          'eypa://oauth/callback?code=efc_login&state=${uri.queryParameters['state']}',
        ),
      );
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(session.isLoggedIn, isTrue);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.text('打开登录'), findsOneWidget);
    },
  );

  testWidgets(
    'LoginScreen registration button uses OAuth PKCE with auth_mode=register and pops on completion',
    (tester) async {
      final api = _oauthApi();
      final launcher = FakeOAuthLauncher();
      final session = Session(
        NextAccountRepository(api, oauth: launcher),
        MemoryTokenStore(),
      );
      addTearDown(() {
        session.dispose();
        launcher.dispose();
        api.close();
      });

      await _pumpLoginRoute(tester, LoginViewModel(session));
      await tester.tap(find.widgetWithText(TextButton, '注册账号'));
      await tester.pump();

      expect(launcher.openedUrls, hasLength(1));
      final uri = launcher.openedUrls.single;
      expect(uri.path, '/oauth/authorize');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['client_id'], defaultNextOAuthClientId);
      expect(uri.queryParameters['redirect_uri'], 'eypa://oauth/callback');
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters['code_challenge'], isNotEmpty);
      expect(uri.queryParameters['state'], isNotEmpty);
      expect(uri.queryParameters['auth_mode'], 'register');

      expect(find.text('正在等待授权…'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '取消'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '注册账号'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '找回密码'))
            .onPressed,
        isNull,
      );

      launcher.emitCallback(
        Uri.parse(
          'eypa://oauth/callback?code=efc_register&state=${uri.queryParameters['state']}',
        ),
      );
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(session.isLoggedIn, isTrue);
      expect(session.profile?.name, '云宝黛西');
      expect(find.byType(LoginScreen), findsNothing);
    },
  );

  testWidgets(
    'LoginScreen password reset button uses OAuth PKCE with auth_mode=forgot-password and pops on completion',
    (tester) async {
      final api = _oauthApi();
      final launcher = FakeOAuthLauncher();
      final session = Session(
        NextAccountRepository(api, oauth: launcher),
        MemoryTokenStore(),
      );
      addTearDown(() {
        session.dispose();
        launcher.dispose();
        api.close();
      });

      await _pumpLoginRoute(tester, LoginViewModel(session));
      await tester.tap(find.widgetWithText(TextButton, '找回密码'));
      await tester.pump();

      expect(launcher.openedUrls, hasLength(1));
      final uri = launcher.openedUrls.single;
      expect(uri.path, '/oauth/authorize');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters['code_challenge'], isNotEmpty);
      expect(uri.queryParameters['state'], isNotEmpty);
      expect(uri.queryParameters['auth_mode'], 'forgot-password');

      launcher.emitCallback(
        Uri.parse(
          'eypa://oauth/callback?code=efc_reset&state=${uri.queryParameters['state']}',
        ),
      );
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(session.isLoggedIn, isTrue);
      expect(find.byType(LoginScreen), findsNothing);
    },
  );

  testWidgets(
    'LoginScreen cancel button aborts pending registration and password reset PKCE flows cleanly',
    (tester) async {
      final api = _oauthApi();
      final launcher = FakeOAuthLauncher();
      final session = Session(
        NextAccountRepository(api, oauth: launcher),
        MemoryTokenStore(),
      );
      addTearDown(() {
        session.dispose();
        launcher.dispose();
        api.close();
      });

      final model = LoginViewModel(session);
      await _pumpLoginRoute(tester, model);

      // Start registration flow and cancel it.
      await tester.tap(find.widgetWithText(TextButton, '注册账号'));
      await tester.pump();
      expect(model.busy, isTrue);
      expect(find.widgetWithText(OutlinedButton, '取消'), findsOneWidget);

      final firstState = launcher.openedUrls.last.queryParameters['state'];
      await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(model.busy, isFalse);
      expect(model.error, isNull);
      expect(model.message, '已取消授权登录');
      expect(find.text('已取消授权登录'), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(session.isLoggedIn, isFalse);

      // Late callback from canceled flow must be ignored.
      launcher.emitCallback(
        Uri.parse('eypa://oauth/callback?code=efc_stale&state=$firstState'),
      );
      await tester.pumpAndSettle();
      expect(session.isLoggedIn, isFalse);

      // Start password reset flow after cancellation and cancel it too.
      await tester.tap(find.widgetWithText(TextButton, '找回密码'));
      await tester.pump();
      expect(model.busy, isTrue);
      expect(
        launcher.openedUrls.last.queryParameters['auth_mode'],
        'forgot-password',
      );
      await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(model.busy, isFalse);
      expect(model.error, isNull);
      expect(model.message, '已取消授权登录');
      expect(session.isLoggedIn, isFalse);
    },
  );
}
