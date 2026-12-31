import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/decorations/decorations_screen.dart';
import 'package:eypa/features/growth/growth_screen.dart';
import 'package:eypa/features/pass/access_pass_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _ControllableProfileRepo extends DemoProfileRepository {
  _ControllableProfileRepo({this.userId = 1, this.points = '80'});

  int userId;
  String points;
  bool failNextGetMyProfile = false;
  Completer<UserProfile>? pendingGetMyProfile;
  int getMyProfileCalls = 0;

  @override
  Future<UserProfile> getMyProfile() {
    getMyProfileCalls++;
    final pending = pendingGetMyProfile;
    if (pending != null) {
      pendingGetMyProfile = null;
      return pending.future;
    }
    if (failNextGetMyProfile) {
      failNextGetMyProfile = false;
      return Future<UserProfile>.error(Exception('network unavailable'));
    }
    return Future<UserProfile>.value(
      UserProfile(
        userId,
        userId == 2 ? 'second' : 'first',
        '',
        '',
        '',
        points: points,
        balance: '0.00',
      ),
    );
  }
}

class _SyncTestUserCenter extends DemoUserCenterRepository {
  _SyncTestUserCenter(this.profiles);

  final _ControllableProfileRepo profiles;
  bool signedToday = false;
  int level = 3;
  int growthSummaryCalls = 0;
  int passOverviewCalls = 0;
  int shopCalls = 0;
  int wardrobeCalls = 0;

  @override
  Future<UserGrowthSummary> growthSummary() async {
    growthSummaryCalls++;
    return UserGrowthSummary(
      currentLevel: level,
      currentExp: signedToday ? 115 : 100,
      nextLevelExp: 200,
      expToNextLevel: signedToday ? 85 : 100,
      calendar: SignInCalendar(
        year: 2026,
        month: 12,
        daysInMonth: 31,
        todayDay: 15,
        signedToday: signedToday,
        continueDays: signedToday ? 2 : 1,
        nextRewardPoints: 30,
        nextRewardExp: 15,
        signedDays: signedToday ? const [14, 15] : const [14],
      ),
    );
  }

  @override
  Future<SignInReward> signIn() async {
    signedToday = true;
    final current = int.tryParse(profiles.points) ?? 0;
    profiles.points = '${current + 30}';
    return const SignInReward(
      signInDate: '2026-12-15',
      cycleDay: 2,
      rewardPoints: 30,
      rewardExp: 15,
      continueDays: 2,
    );
  }

  @override
  Future<AccessPassOverview> passOverview() async {
    passOverviewCalls++;
    return AccessPassOverview(
      pass: null,
      plans: const [
        AccessPassPlan(
          id: 1,
          name: '基础通行证月卡',
          description: '积分兑换畅享社区内容',
          rating: PassRating.teen,
          durationDays: 30,
          pricePoints: 100,
          change: PassChangeKind.grant,
        ),
      ],
    );
  }

  static const _item = DecorationItem(
    id: 1,
    kind: DecorationKind.avatarFrame,
    name: '星光头像框',
    description: '积分兑换装扮',
    pricePoints: 100,
    durationDays: 30,
  );

  @override
  Future<PageSlice<DecorationItem>> decorationShop(
    int page, {
    DecorationKind? kind,
  }) async {
    shopCalls++;
    return PageSlice(page == 1 ? const [_item] : const [], false);
  }

  @override
  Future<List<WardrobeItem>> myWardrobe() async {
    wardrobeCalls++;
    return const [
      WardrobeItem(
        item: _item,
        acquiredAt: '2026-12-01',
        expiresAt: '2027-01-01',
        active: true,
        equipped: false,
      ),
    ];
  }
}

void main() {
  testWidgets(
    'GrowthScreen sign-in syncs session.profile.points and immediately unblocks AccessPassScreen redemption on return',
    (tester) async {
      final profiles = _ControllableProfileRepo(points: '80');
      final userCenter = _SyncTestUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.login('first');
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => AccessPassScreen(
              repository: userCenter,
              profiles: profiles,
              session: deps.session,
              onLogin: () {},
              onOpenGrowth: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GrowthScreen(
                      repository: userCenter,
                      profiles: profiles,
                      session: deps.session,
                      onLogin: () {},
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially 80 points < 100 price: purchase confirm is disabled.
      expect(find.text('80 积分'), findsOneWidget);
      await tester.tap(find.text('立即开通'));
      await tester.pumpAndSettle();
      expect(find.text('积分不足，还差 20 积分'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('pass-confirm-purchase')),
            )
            .onPressed,
        isNull,
      );

      // Navigate to GrowthScreen from shortfall CTA and complete daily sign-in.
      await tester.tap(
        find.byKey(const ValueKey('pass-sheet-earn-points-cta')),
      );
      await tester.pumpAndSettle();
      expect(find.text('立即签到'), findsOneWidget);

      await tester.tap(find.text('立即签到'));
      await tester.pumpAndSettle();

      expect(find.text('签到成功！获得 +30 积分、+15 经验'), findsOneWidget);
      expect(find.text('今日已签'), findsOneWidget);
      expect(deps.session.profile?.points, '110');

      // Pop back to AccessPassScreen: updated balance is visible and purchase is enabled.
      Navigator.of(tester.element(find.byType(GrowthScreen))).pop();
      await tester.pumpAndSettle();

      expect(find.text('110 积分'), findsOneWidget);
      await tester.tap(find.text('立即开通'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pass-points-shortfall')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('pass-confirm-purchase')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'GrowthScreen sign-in still shows reward snackbar and updated calendar when profile refresh fails',
    (tester) async {
      final profiles = _ControllableProfileRepo(points: '80');
      final userCenter = _SyncTestUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.login('first');
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: GrowthScreen(
            repository: userCenter,
            profiles: profiles,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      profiles.failNextGetMyProfile = true;
      await tester.tap(find.text('立即签到'));
      await tester.pumpAndSettle();

      expect(find.text('签到成功！获得 +30 积分、+15 经验'), findsOneWidget);
      expect(find.text('今日已签'), findsOneWidget);
      // Stale session profile remains intact without crashing.
      expect(deps.session.profile?.points, '80');
    },
  );

  testWidgets(
    'GrowthScreen drops stale in-flight profile response and reloads summary on account switch',
    (tester) async {
      final profiles = _ControllableProfileRepo(userId: 1, points: '80');
      final userCenter = _SyncTestUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.login('first');
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: GrowthScreen(
            repository: userCenter,
            profiles: profiles,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lv.3'), findsOneWidget);

      // Pause getMyProfile during sign-in, then switch to account 2 before it completes.
      final staleProfile = Completer<UserProfile>();
      profiles.pendingGetMyProfile = staleProfile;
      await tester.tap(find.text('立即签到'));
      await tester.pump();
      await tester.pump();

      userCenter.level = 9;
      userCenter.signedToday = false;
      profiles.userId = 2;
      profiles.points = '500';
      await deps.session.login('second');
      deps.session.syncProfile(
        const UserProfile(2, 'second', '', '', '', points: '500'),
      );
      await tester.pumpAndSettle();

      // New account's growth summary is loaded.
      expect(find.text('Lv.9'), findsOneWidget);
      expect(find.text('Lv.3'), findsNothing);

      // Even if the stale response carries id=2, generation guard must drop it.
      staleProfile.complete(
        const UserProfile(2, 'stale', '', '', '', points: '999'),
      );
      await tester.pumpAndSettle();
      expect(deps.session.profile?.points, '500');
    },
  );

  testWidgets(
    'AccessPassScreen pull-to-refresh syncs profile, tolerates profile errors, and enforces generation guard',
    (tester) async {
      final profiles = _ControllableProfileRepo(userId: 1, points: '80');
      final userCenter = _SyncTestUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.login('first');
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccessPassScreen(
            repository: userCenter,
            profiles: profiles,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('80 积分'), findsOneWidget);

      // External points update -> pull-to-refresh updates session.profile.points.
      profiles.points = '250';
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(deps.session.profile?.points, '250');
      expect(find.text('250 积分'), findsOneWidget);

      // Profile refresh failure does not break pass overview rendering.
      profiles.failNextGetMyProfile = true;
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(find.text('基础通行证月卡'), findsOneWidget);
      expect(deps.session.profile?.points, '250');

      // Generation guard drops stale in-flight profile response after account switch.
      final staleProfile = Completer<UserProfile>();
      profiles.pendingGetMyProfile = staleProfile;
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      profiles.userId = 2;
      profiles.points = '600';
      await deps.session.login('second');
      deps.session.syncProfile(
        const UserProfile(2, 'second', '', '', '', points: '600'),
      );
      await tester.pump();
      await tester.pump();

      staleProfile.complete(
        const UserProfile(2, 'stale', '', '', '', points: '999'),
      );
      await tester.pumpAndSettle();
      expect(deps.session.profile?.points, '600');
    },
  );

  testWidgets(
    'DecorationsScreen pull-to-refresh syncs profile on both Shop and Wardrobe tabs with error resilience and generation guard',
    (tester) async {
      final profiles = _ControllableProfileRepo(userId: 1, points: '80');
      final userCenter = _SyncTestUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.login('first');
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: DecorationsScreen(
            repository: userCenter,
            profiles: profiles,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('80 积分'), findsOneWidget);

      // Shop tab pull-to-refresh updates session.profile.points.
      profiles.points = '260';
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(deps.session.profile?.points, '260');
      expect(find.text('260 积分'), findsOneWidget);

      // Shop tab tolerates profile refresh error without hiding catalog items.
      profiles.failNextGetMyProfile = true;
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(find.text('星光头像框'), findsWidgets);
      expect(deps.session.profile?.points, '260');

      // Switch to Wardrobe tab and pull-to-refresh -> updates session.profile.points.
      await tester.tap(find.text('我的衣柜'));
      await tester.pumpAndSettle();
      profiles.points = '340';
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(deps.session.profile?.points, '340');
      expect(find.text('340 积分'), findsOneWidget);

      // Wardrobe tab tolerates profile refresh error without hiding wardrobe items.
      profiles.failNextGetMyProfile = true;
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(find.text('星光头像框'), findsWidgets);
      expect(deps.session.profile?.points, '340');

      // Generation guard drops stale in-flight profile response after account switch.
      final staleProfile = Completer<UserProfile>();
      profiles.pendingGetMyProfile = staleProfile;
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      profiles.userId = 2;
      profiles.points = '700';
      await deps.session.login('second');
      deps.session.syncProfile(
        const UserProfile(2, 'second', '', '', '', points: '700'),
      );
      await tester.pump();
      await tester.pump();

      staleProfile.complete(
        const UserProfile(2, 'stale', '', '', '', points: '999'),
      );
      await tester.pumpAndSettle();
      expect(deps.session.profile?.points, '700');
    },
  );
}
