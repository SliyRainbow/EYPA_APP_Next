import 'package:eypa/app/app_settings.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/active_session.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/settings/account_security_screen.dart';
import 'package:eypa/features/settings/account_security_view_model.dart';
import 'package:eypa/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';

class _FakeSessionAccountRepository extends AccountFixture {
  _FakeSessionAccountRepository({List<ActiveSession>? initialSessions})
    : sessions = List<ActiveSession>.of(initialSessions ?? _defaultSessions);

  static const _defaultSessions = [
    ActiveSession(
      id: 'sess-web',
      familyId: 'fam-web',
      channel: SessionChannel.web,
      issuedAt: '2026-12-28 10:30',
      expiresAt: '2027-01-27 10:30',
      current: false,
    ),
    ActiveSession(
      id: 'sess-native-current',
      familyId: 'fam-native',
      channel: SessionChannel.native,
      issuedAt: '2026-12-29 09:15',
      expiresAt: '2027-01-28 09:15',
      current: true,
    ),
    ActiveSession(
      id: 'sess-native-other',
      familyId: 'fam-native-2',
      channel: SessionChannel.native,
      issuedAt: '2026-12-27 20:00',
      expiresAt: '2027-01-26 20:00',
      current: false,
    ),
  ];

  List<ActiveSession> sessions;
  Object? listError;
  Object? revokeError;
  Object? revokeOthersError;
  Object? openWebPageError;
  final revokedIds = <String>[];
  int revokeOthersCalls = 0;

  @override
  Future<void> openWebPage(AccountWebPage page) async {
    if (openWebPageError != null) throw openWebPageError!;
    await super.openWebPage(page);
  }

  @override
  Future<List<ActiveSession>> listActiveSessions() async {
    if (listError != null) throw listError!;
    return List<ActiveSession>.unmodifiable(sessions);
  }

  @override
  Future<void> revokeSession(String sessionId) async {
    if (revokeError != null) throw revokeError!;
    revokedIds.add(sessionId);
    sessions.removeWhere((item) => item.id == sessionId);
  }

  @override
  Future<void> revokeOtherSessions() async {
    if (revokeOthersError != null) throw revokeOthersError!;
    revokeOthersCalls++;
    sessions.removeWhere((item) => !item.current);
  }
}

void main() {
  group('AccountSecurityViewModel', () {
    test(
      'loads sessions sorted with current device first and protects current session from individual revoke',
      () async {
        final repo = _FakeSessionAccountRepository();
        final session = Session(repo, MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        final vm = AccountSecurityViewModel(repo, session);
        addTearDown(vm.dispose);

        await vm.load();
        expect(vm.loading, isFalse);
        expect(vm.error, isNull);
        expect(vm.sessions.map((s) => s.id), [
          'sess-native-current',
          'sess-web',
          'sess-native-other',
        ]);
        expect(vm.currentSession?.id, 'sess-native-current');
        expect(vm.hasOtherSessions, isTrue);

        // Current device cannot be revoked individually
        final currentError = await vm.revokeSession(vm.sessions.first);
        expect(currentError, isNotNull);
        expect(repo.revokedIds, isEmpty);

        // Revoking a non-current session removes it
        final singleError = await vm.revokeSession(vm.sessions[1]);
        expect(singleError, isNull);
        expect(repo.revokedIds, ['sess-web']);
        expect(vm.sessions.map((s) => s.id), [
          'sess-native-current',
          'sess-native-other',
        ]);

        // Revoking all other sessions retains only current device
        final bulkError = await vm.revokeOtherSessions();
        expect(bulkError, isNull);
        expect(repo.revokeOthersCalls, 1);
        expect(vm.sessions.map((s) => s.id), ['sess-native-current']);
        expect(vm.hasOtherSessions, isFalse);
      },
    );

    test('surfaces load error and clears state upon logout', () async {
      final repo = _FakeSessionAccountRepository()
        ..listError = const ApiException('网络连接失败');
      final session = Session(repo, MemoryTokenStore());
      addTearDown(session.dispose);
      await session.login('first', 'password');

      final vm = AccountSecurityViewModel(repo, session);
      addTearDown(vm.dispose);

      await vm.load();
      expect(vm.error, '网络连接失败');
      expect(vm.sessions, isEmpty);

      repo.listError = null;
      await vm.load();
      expect(vm.error, isNull);
      expect(vm.sessions, hasLength(3));

      await session.logout();
      expect(vm.sessions, isEmpty);
      expect(vm.hasLoaded, isFalse);
      expect(vm.isLoggedIn, isFalse);
    });
  });

  group('AccountSecurityScreen', () {
    testWidgets('shows login prompt when logged out', (tester) async {
      final repo = _FakeSessionAccountRepository();
      final session = Session(repo, MemoryTokenStore());
      addTearDown(session.dispose);
      var loginTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccountSecurityScreen(
            accounts: repo,
            session: session,
            onLogin: () => loginTapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('登录后查看并管理活跃登录设备'), findsOneWidget);
      await tester.tap(find.text('登录'));
      expect(loginTapped, isTrue);
    });

    testWidgets(
      'displays active sessions, protects current device, and confirms single and bulk revocation',
      (tester) async {
        final repo = _FakeSessionAccountRepository();
        final session = Session(repo, MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccountSecurityScreen(
              accounts: repo,
              session: session,
              onLogin: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('账号安全'), findsOneWidget);
        expect(find.text('网页端'), findsOneWidget);
        expect(find.text('移动客户端'), findsNWidgets(2));
        expect(find.text('登录时间：2026-12-29 09:15'), findsOneWidget);
        expect(find.text('有效期至：2027-01-28 09:15'), findsOneWidget);

        // Current device has badge and no individual revoke button
        expect(
          find.byKey(
            const ValueKey('session-current-badge-sess-native-current'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('session-revoke-sess-native-current')),
          findsNothing,
        );

        // Cancelling single-session confirmation does not revoke
        await tester.tap(find.byKey(const ValueKey('session-revoke-sess-web')));
        await tester.pumpAndSettle();
        expect(find.text('下线该设备'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(repo.revokedIds, isEmpty);
        expect(
          find.byKey(const ValueKey('session-card-sess-web')),
          findsOneWidget,
        );

        // Confirming single-session revocation removes card and shows feedback
        await tester.tap(find.byKey(const ValueKey('session-revoke-sess-web')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认下线'));
        await tester.pumpAndSettle();
        expect(repo.revokedIds, ['sess-web']);
        expect(
          find.byKey(const ValueKey('session-card-sess-web')),
          findsNothing,
        );
        expect(find.text('已下线该设备会话'), findsOneWidget);

        // Confirming revoke-all-other-devices keeps only current device
        await tester.tap(
          find.byKey(const ValueKey('security-revoke-others-button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('下线所有其他设备'), findsNWidgets(2));
        await tester.tap(find.text('全部下线'));
        await tester.pumpAndSettle();
        expect(repo.revokeOthersCalls, 1);
        expect(
          find.byKey(const ValueKey('session-card-sess-native-other')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('session-card-sess-native-current')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('security-revoke-others-button')),
          findsNothing,
        );
        expect(find.text('已下线所有其他设备'), findsOneWidget);
      },
    );

    testWidgets('shows error SnackBar when revocation fails', (tester) async {
      final repo = _FakeSessionAccountRepository()
        ..revokeError = const ApiException('会话已过期或不存在', statusCode: 404);
      final session = Session(repo, MemoryTokenStore());
      addTearDown(session.dispose);
      await session.login('first', 'password');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccountSecurityScreen(
            accounts: repo,
            session: session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('session-revoke-sess-web')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认下线'));
      await tester.pumpAndSettle();

      expect(find.text('会话已过期或不存在'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('session-card-sess-web')),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders Password & Email Security card and launches external browser handoff',
      (tester) async {
        final repo = _FakeSessionAccountRepository();
        final session = Session(repo, MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccountSecurityScreen(
              accounts: repo,
              session: session,
              onLogin: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final card = find.byKey(const ValueKey('security-credentials-card'));
        await tester.scrollUntilVisible(
          card,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('密码与邮箱安全'), findsOneWidget);
        expect(find.text('修改密码'), findsOneWidget);
        expect(find.text('管理邮箱'), findsOneWidget);
        expect(find.textContaining('系统浏览器中打开网页安全中心'), findsOneWidget);

        final changePasswordTile = find.byKey(
          const ValueKey('security-change-password-tile'),
        );
        await tester.ensureVisible(changePasswordTile);
        await tester.tap(changePasswordTile);
        await tester.pumpAndSettle();

        final manageEmailTile = find.byKey(
          const ValueKey('security-manage-email-tile'),
        );
        await tester.ensureVisible(manageEmailTile);
        await tester.tap(manageEmailTile);
        await tester.pumpAndSettle();

        expect(repo.openedPages, [
          AccountWebPage.accountSecurity,
          AccountWebPage.accountSecurity,
        ]);
      },
    );

    testWidgets('shows error SnackBar when launching web security page fails', (
      tester,
    ) async {
      final repo = _FakeSessionAccountRepository()
        ..openWebPageError = const ApiException('离线演示不执行账号操作');
      final session = Session(repo, MemoryTokenStore());
      addTearDown(session.dispose);
      await session.login('first', 'password');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccountSecurityScreen(
            accounts: repo,
            session: session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final changePasswordTile = find.byKey(
        const ValueKey('security-change-password-tile'),
      );
      await tester.scrollUntilVisible(
        changePasswordTile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(changePasswordTile);
      await tester.pumpAndSettle();

      expect(find.text('离线演示不执行账号操作'), findsOneWidget);
      expect(repo.openedPages, isEmpty);
    });
  });

  group('SettingsScreen Account Security entry', () {
    testWidgets('shows Account Security row only when logged in', (
      tester,
    ) async {
      final repo = _FakeSessionAccountRepository();
      final session = Session(repo, MemoryTokenStore());
      final settings = AppSettings();
      addTearDown(() {
        session.dispose();
        settings.dispose();
      });
      var securityTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SettingsScreen(
            themeMode: () => settings.themeMode,
            onThemeChanged: settings.setThemeMode,
            changes: settings,
            settings: settings,
            session: session,
            onSecurity: () => securityTapped = true,
            onDocs: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings-security-tile')),
        findsNothing,
      );

      await session.login('first', 'password');
      await tester.pumpAndSettle();

      final securityTile = find.byKey(const ValueKey('settings-security-tile'));
      await tester.ensureVisible(securityTile);
      expect(securityTile, findsOneWidget);
      expect(find.text('账号安全'), findsOneWidget);
      await tester.tap(securityTile);
      await tester.pumpAndSettle();
      expect(securityTapped, isTrue);
    });
  });
}
