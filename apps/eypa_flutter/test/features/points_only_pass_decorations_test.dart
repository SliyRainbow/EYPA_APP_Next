import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/decorations/decorations_screen.dart';
import 'package:eypa/features/pass/access_pass_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _MutablePointsProfileRepo extends DemoProfileRepository {
  _MutablePointsProfileRepo(this.points);

  String points;

  @override
  Future<UserProfile> getMyProfile() async =>
      UserProfile(1, 'member', '', '', '', points: points, balance: '500.00');
}

class _PointsOnlyPassUserCenter extends DemoUserCenterRepository {
  _PointsOnlyPassUserCenter(this.profiles);

  final _MutablePointsProfileRepo profiles;
  WalletPaymentMethod? lastPassMethod;
  bool lastAgeAttested = false;
  int purchaseCount = 0;

  @override
  Future<AccessPassOverview> passOverview() async => AccessPassOverview(
    pass: null,
    plans: const [
      AccessPassPlan(
        id: 1,
        name: '基础通行证月卡',
        description: '积分兑换畅享社区内容',
        rating: PassRating.teen,
        durationDays: 30,
        pricePoints: 100,
        priceAmount: '10.00', // Legacy balance price must be hidden on UI.
        change: PassChangeKind.grant,
      ),
      AccessPassPlan(
        id: 2,
        name: '分级通行证季卡',
        description: '需满 18 周岁确认',
        rating: PassRating.adult,
        durationDays: 90,
        pricePoints: 200,
        priceAmount: '25.00',
        change: PassChangeKind.grant,
        ageAttestationRequired: true,
      ),
    ],
  );

  @override
  Future<WalletPurchaseReceipt> purchasePass({
    required int planId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
    bool acceptShorterPass = false,
    bool ageAttested = false,
  }) async {
    purchaseCount++;
    lastPassMethod = method;
    lastAgeAttested = ageAttested;
    profiles.points = '20';
    return WalletPurchaseReceipt(
      purchaseNo: 'PASS-1',
      itemOrPlanId: planId,
      paymentMethod: method,
      paidPoints: 100,
      expiresAt: '2027-01-29',
    );
  }
}

class _PaginatedDecorationsUserCenter extends DemoUserCenterRepository {
  _PaginatedDecorationsUserCenter(this.profiles);

  final _MutablePointsProfileRepo profiles;
  final requestedCalls = <({int page, DecorationKind? kind})>[];
  WalletPaymentMethod? lastPurchaseMethod;
  int purchaseCount = 0;

  static const _page1All = [
    DecorationItem(
      id: 1,
      kind: DecorationKind.avatarFrame,
      name: '星光头像框',
      description: '第一页便宜装扮',
      pricePoints: 80,
      priceAmount: '8.00', // Legacy balance price must be hidden.
      durationDays: 30,
    ),
    DecorationItem(
      id: 2,
      kind: DecorationKind.userTitle,
      name: '银河典藏头衔',
      description: '积分不足测试项',
      pricePoints: 300,
      priceAmount: '30.00',
    ),
  ];

  static const _page2All = [
    DecorationItem(
      id: 3,
      kind: DecorationKind.avatarFrame,
      name: '暮光二页头像框',
      description: '第二页装扮',
      pricePoints: 60,
    ),
  ];

  static const _titlesOnly = [
    DecorationItem(
      id: 4,
      kind: DecorationKind.userTitle,
      name: '限定专属头衔',
      description: '仅头衔分类',
      pricePoints: 90,
    ),
  ];

  @override
  Future<PageSlice<DecorationItem>> decorationShop(
    int page, {
    DecorationKind? kind,
  }) async {
    requestedCalls.add((page: page, kind: kind));
    if (kind == DecorationKind.userTitle) {
      return PageSlice(page == 1 ? _titlesOnly : const [], false);
    }
    if (page == 1) return PageSlice(_page1All, true);
    if (page == 2) return PageSlice(_page2All, false);
    return PageSlice(const [], false);
  }

  @override
  Future<List<WardrobeItem>> myWardrobe() async => const [];

  @override
  Future<WalletPurchaseReceipt> purchaseDecoration({
    required int itemId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
  }) async {
    purchaseCount++;
    lastPurchaseMethod = method;
    profiles.points = '40';
    return WalletPurchaseReceipt(
      purchaseNo: 'DEC-1',
      itemOrPlanId: itemId,
      paymentMethod: method,
      paidPoints: 80,
    );
  }
}

void main() {
  testWidgets(
    'AccessPassScreen enforces Points-only UI, shows Points balance & shortfall CTA, and refreshes Session.profile.points on redemption',
    (tester) async {
      final profiles = _MutablePointsProfileRepo('120');
      final userCenter = _PointsOnlyPassUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      deps.session.syncProfile(await profiles.getMyProfile());

      var openedGrowth = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccessPassScreen(
            repository: userCenter,
            profiles: profiles,
            session: deps.session,
            onLogin: () {},
            onOpenGrowth: () => openedGrowth++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Points balance header and Growth CTA are visible; Balance copy & yen prices are absent.
      expect(find.byKey(const ValueKey('pass-points-balance')), findsOneWidget);
      expect(find.text('120 积分'), findsOneWidget);
      expect(find.text('去签到赚积分'), findsOneWidget);
      expect(find.textContaining('余额'), findsNothing);
      expect(find.textContaining('¥'), findsNothing);

      // Tapping header CTA navigates to GrowthScreen.
      await tester.tap(find.byKey(const ValueKey('pass-earn-points-cta')));
      await tester.pumpAndSettle();
      expect(openedGrowth, 1);

      // Plan 2 costs 200 points > 120 available: sheet shows shortfall, disables confirm, and offers Growth CTA.
      final buyButtons = find.text('立即开通');
      await tester.tap(buyButtons.at(1));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pass-points-shortfall')),
        findsOneWidget,
      );
      expect(find.text('积分不足，还差 80 积分'), findsOneWidget);
      expect(find.text('我确认本人已年满 18 周岁，自愿查阅分级内容'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('pass-confirm-purchase')),
            )
            .onPressed,
        isNull,
      );
      // Even after checking age attestation, insufficient points still keeps confirm disabled.
      await tester.tap(find.text('我确认本人已年满 18 周岁，自愿查阅分级内容'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('pass-confirm-purchase')),
            )
            .onPressed,
        isNull,
      );

      // Tapping sheet Growth CTA closes sheet and opens GrowthScreen.
      await tester.tap(
        find.byKey(const ValueKey('pass-sheet-earn-points-cta')),
      );
      await tester.pumpAndSettle();
      expect(openedGrowth, 2);

      // Plan 1 costs 100 points <= 120 available: redemption succeeds with POINTS and refreshes Session.profile.points to 20.
      await tester.tap(find.text('立即开通').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pass-points-shortfall')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pass-confirm-purchase')));
      await tester.pumpAndSettle();

      expect(userCenter.purchaseCount, 1);
      expect(userCenter.lastPassMethod, WalletPaymentMethod.points);
      expect(deps.session.profile?.points, '20');
      expect(find.text('20 积分'), findsOneWidget);
    },
  );

  testWidgets(
    'DecorationsScreen enforces Points-only UI, paginates via PagedList, resets on filter change, and refreshes Points on redemption',
    (tester) async {
      final profiles = _MutablePointsProfileRepo('120');
      final userCenter = _PaginatedDecorationsUserCenter(profiles);
      final deps = testDependencies(userCenter: userCenter, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      deps.session.syncProfile(await profiles.getMyProfile());

      var openedGrowth = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: DecorationsScreen(
            repository: userCenter,
            profiles: profiles,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenGrowth: () => openedGrowth++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Points balance header visible; no Balance or yen labels anywhere.
      expect(
        find.byKey(const ValueKey('decorations-points-balance')),
        findsOneWidget,
      );
      expect(find.text('120 积分'), findsOneWidget);
      expect(find.textContaining('¥'), findsNothing);
      expect(find.textContaining('余额'), findsNothing);

      // Page 1 items visible and shortfall note shown for 300-point item.
      expect(find.text('星光头像框'), findsWidgets);
      expect(find.text('银河典藏头衔'), findsWidgets);
      expect(find.text('还差 180 积分'), findsOneWidget);

      // Load page 2 via PagedList '加载更多'.
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(find.text('暮光二页头像框'), findsWidgets);
      expect(
        userCenter.requestedCalls.any((c) => c.page == 2 && c.kind == null),
        isTrue,
      );

      // Unaffordable item dialog shows shortfall, disables confirm, and offers Growth CTA.
      final redeemButtons = find.text('兑换');
      await tester.tap(redeemButtons.at(1));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('decoration-points-shortfall')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('decoration-confirm-purchase')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.byKey(const ValueKey('decoration-dialog-earn-points-cta')),
      );
      await tester.pumpAndSettle();
      expect(openedGrowth, 1);

      // Affordable item (80 points) redeems with POINTS and refreshes Session.profile.points to 40.
      await tester.tap(find.text('兑换').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('decoration-confirm-purchase')),
      );
      await tester.pumpAndSettle();
      expect(userCenter.purchaseCount, 1);
      expect(userCenter.lastPurchaseMethod, WalletPaymentMethod.points);
      expect(deps.session.profile?.points, '40');
      expect(find.text('40 积分'), findsOneWidget);

      // Switching category chip resets pagination cleanly to page 1 with the new filter.
      await tester.tap(
        find.widgetWithText(ChoiceChip, DecorationKind.userTitle.label),
      );
      await tester.pumpAndSettle();
      expect(find.text('限定专属头衔'), findsWidgets);
      expect(find.text('暮光二页头像框'), findsNothing);
      expect(userCenter.requestedCalls.last, (
        page: 1,
        kind: DecorationKind.userTitle,
      ));
    },
  );
}
