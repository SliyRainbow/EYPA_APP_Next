import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/user_avatar.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/settings/privacy_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _BlockedUsersProfileRepository extends DemoProfileRepository {
  _BlockedUsersProfileRepository(List<BlockedUser> initialBlocked)
    : _blocked = List<BlockedUser>.of(initialBlocked);

  final List<BlockedUser> _blocked;
  final List<(int, bool)> setBlockedCalls = [];

  @override
  Future<List<BlockedUser>> blockedUsers() async =>
      List<BlockedUser>.unmodifiable(_blocked);

  @override
  Future<void> setBlocked(int targetUserId, bool blocked) async {
    setBlockedCalls.add((targetUserId, blocked));
    if (!blocked) {
      _blocked.removeWhere((u) => u.userId == targetUserId);
    }
  }
}

List<BlockedUser> _generateBlockedUsers(int count) =>
    List<BlockedUser>.generate(
      count,
      (index) => BlockedUser(
        userId: 1000 + index,
        username: 'blocked_user_$index',
        nickname: '已拉黑用户 #$index',
        blockedAt: '2026-01-${((index % 28) + 1).toString().padLeft(2, '0')}',
      ),
    );

void _setPhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'PrivacySettingsScreen lazily builds off-screen blocked users with SliverList.builder',
    (tester) async {
      _setPhoneSize(tester);
      final profiles = _BlockedUsersProfileRepository(
        _generateBlockedUsers(65),
      );
      final deps = testDependencies(profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: PrivacySettingsScreen(
            profiles: profiles,
            resources: deps.resources,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomScrollView), findsOneWidget);

      // Off-screen blocked user at index 50 (userId: 1050) must not be mounted
      // before scrolling into view, avoiding eager widget layout and avatar loads.
      final user50Row = find.byKey(const ValueKey(1050));
      expect(user50Row, findsNothing);
      expect(find.text('已拉黑用户 #50'), findsNothing);
      expect(
        tester.widgetList<UserAvatar>(find.byType(UserAvatar)).length,
        lessThan(20),
      );

      // Scroll down until the blocked-users header and index 50 are visible.
      await tester.scrollUntilVisible(user50Row, 400, maxScrolls: 30);
      await tester.pumpAndSettle();

      expect(user50Row, findsOneWidget);
      expect(find.text('已拉黑用户 #50'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PrivacySettingsScreen unblock removes only the target blocked user',
    (tester) async {
      _setPhoneSize(tester);
      final profiles = _BlockedUsersProfileRepository(
        _generateBlockedUsers(65),
      );
      final deps = testDependencies(profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: PrivacySettingsScreen(
            profiles: profiles,
            resources: deps.resources,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final header = find.text('黑名单 (65)');
      await tester.scrollUntilVisible(header, 150, maxScrolls: 20);
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();

      final targetRow = find.byKey(const ValueKey(1001));

      expect(header, findsOneWidget);
      expect(find.byKey(const ValueKey(1000)), findsOneWidget);
      expect(targetRow, findsOneWidget);
      expect(find.byKey(const ValueKey(1002)), findsOneWidget);

      final unblockButton = find.descendant(
        of: targetRow,
        matching: find.widgetWithText(OutlinedButton, '移出'),
      );
      await tester.tap(unblockButton);
      await tester.pumpAndSettle();

      expect(profiles.setBlockedCalls, [(1001, false)]);
      expect(targetRow, findsNothing);
      expect(find.text('已拉黑用户 #1'), findsNothing);
      expect(find.byKey(const ValueKey(1000)), findsOneWidget);
      expect(find.byKey(const ValueKey(1002)), findsOneWidget);
      expect(find.text('黑名单 (64)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PrivacySettingsScreen renders empty state when blocked list is empty',
    (tester) async {
      _setPhoneSize(tester);
      final profiles = _BlockedUsersProfileRepository(const []);
      final deps = testDependencies(profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: PrivacySettingsScreen(
            profiles: profiles,
            resources: deps.resources,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('暂无拉黑用户'), 300);
      await tester.pumpAndSettle();

      expect(find.text('黑名单 (0)'), findsOneWidget);
      expect(find.text('暂无拉黑用户'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
