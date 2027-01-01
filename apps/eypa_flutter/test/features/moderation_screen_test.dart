import 'dart:async';

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/moderation.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/messaging/notice_screen.dart';
import 'package:eypa/features/messaging/notice_view_model.dart';
import 'package:eypa/features/moderation/moderation_screen.dart';
import 'package:eypa/features/moderation/moderation_view_model.dart';
import 'package:eypa/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/account_fixture.dart';

class _FakeModerationProfileRepository extends DemoProfileRepository {
  _FakeModerationProfileRepository({
    List<MyModerationReport>? initialReports,
    List<MySanction>? initialSanctions,
  }) : reports = List<MyModerationReport>.of(initialReports ?? _defaultReports),
       sanctions = List<MySanction>.of(initialSanctions ?? _defaultSanctions);

  static const _defaultReports = [
    MyModerationReport(
      id: '9001',
      targetType: 'COMMENT',
      targetId: '4021',
      targetExcerpt: '恶意广告评论内容',
      reason: 'SPAM',
      detail: '重复推广链接',
      status: ModerationReportStatus.resolved,
      handleNote: '已删除违规评论并警告发布者',
      createdAt: '2026-12-28 14:20',
      handledAt: '2026-12-28 15:05',
    ),
    MyModerationReport(
      id: '9002',
      targetType: 'TOPIC',
      targetId: '518',
      targetExcerpt: '待核实帖子内容',
      reason: 'ABUSE',
      status: ModerationReportStatus.open,
      createdAt: '2026-12-29 09:10',
    ),
  ];

  static const _defaultSanctions = [
    MySanction(
      id: '7001',
      type: 'MUTE',
      reason: '评论区不当言论',
      startsAt: '2026-12-28 10:00',
      expiresAt: '2026-12-31 10:00',
      active: true,
    ),
    MySanction(
      id: '7002',
      type: 'MUTE',
      reason: '重复刷屏',
      startsAt: '2026-12-20 08:00',
      expiresAt: '2026-12-23 08:00',
      active: false,
      latestAppealStatus: SanctionAppealStatus.pending,
      latestAppeal: SanctionAppealSummary(
        id: '8002',
        status: SanctionAppealStatus.pending,
        reason: '网络卡顿导致重复发送',
        createdAt: '2026-12-20 09:00',
      ),
    ),
  ];

  final List<MyModerationReport> reports;
  final List<MySanction> sanctions;
  final List<({String sanctionId, String reason})> submittedAppeals = [];
  int myReportsCalls = 0;
  int mySanctionsCalls = 0;
  bool paginateReports = false;
  Future<List<MySanction>> Function()? onMySanctions;
  Future<SanctionAppealSummary> Function(String sanctionId, String reason)?
  onSubmitAppeal;

  @override
  Future<PageSlice<MyModerationReport>> myReports(
    int page, {
    ModerationReportStatus? status,
    int size = 20,
  }) async {
    myReportsCalls++;
    final filtered = reports
        .where((item) => status == null || item.status == status)
        .toList(growable: false);
    if (paginateReports) {
      if (page == 1 && filtered.isNotEmpty) {
        return PageSlice([filtered.first], filtered.length > 1);
      }
      if (page == 2 && filtered.length > 1) {
        return PageSlice(filtered.sublist(1), false);
      }
      return PageSlice(const [], false);
    }
    return PageSlice(page == 1 ? filtered : const [], false);
  }

  @override
  Future<List<MySanction>> mySanctions({int limit = 50}) async {
    mySanctionsCalls++;
    final override = onMySanctions;
    if (override != null) {
      return override();
    }
    return List.unmodifiable(sanctions);
  }

  @override
  Future<SanctionAppealSummary> submitSanctionAppeal({
    required String sanctionId,
    required String reason,
  }) async {
    submittedAppeals.add((sanctionId: sanctionId, reason: reason));
    final override = onSubmitAppeal;
    if (override != null) {
      return override(sanctionId, reason);
    }
    final created = SanctionAppealSummary(
      id: '8999',
      status: SanctionAppealStatus.pending,
      reason: reason,
      createdAt: '2026-12-29 12:30',
    );
    final idx = sanctions.indexWhere((s) => s.id == sanctionId);
    if (idx >= 0) {
      sanctions[idx] = sanctions[idx].copyWith(
        latestAppealStatus: SanctionAppealStatus.pending,
        latestAppeal: created,
      );
    }
    return created;
  }
}

void main() {
  group('ModerationViewModel', () {
    test(
      'loads paginated reports, filters by status, submits appeals, and resets on logout',
      () async {
        final profiles = _FakeModerationProfileRepository()
          ..paginateReports = true;
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        final vm = ModerationViewModel(profiles, session);
        addTearDown(vm.dispose);

        await vm.loadAll();
        expect(vm.reports, hasLength(1));
        expect(vm.reportsHasMore, isTrue);
        expect(vm.sanctions, hasLength(2));

        await vm.loadMoreReports();
        expect(vm.reports, hasLength(2));
        expect(vm.reportsHasMore, isFalse);

        await vm.selectReportFilter(ModerationReportStatus.open);
        expect(vm.reports.map((r) => r.id), ['9002']);

        final error = await vm.submitAppeal(vm.sanctions.first, '请求复核此禁言');
        expect(error, isNull);
        expect(profiles.submittedAppeals, hasLength(1));
        expect(vm.sanctions.first.hasPendingAppeal, isTrue);
        expect(vm.sanctions.first.latestAppeal?.reason, '请求复核此禁言');

        // Duplicate appeal rejected while pending
        final duplicateError = await vm.submitAppeal(
          vm.sanctions.first,
          '再次申诉',
        );
        expect(duplicateError, isNotNull);
        expect(profiles.submittedAppeals, hasLength(1));

        await session.logout();
        expect(vm.reports, isEmpty);
        expect(vm.sanctions, isEmpty);
        expect(vm.reportsLoaded, isFalse);
        expect(vm.sanctionsLoaded, isFalse);
      },
    );

    test(
      'deduplicates concurrent loadSanctions calls and drops stale forced responses',
      () async {
        final firstCompleter = Completer<List<MySanction>>();
        final secondCompleter = Completer<List<MySanction>>();
        final profiles = _FakeModerationProfileRepository();
        profiles.onMySanctions = () => profiles.mySanctionsCalls == 1
            ? firstCompleter.future
            : secondCompleter.future;

        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        final vm = ModerationViewModel(profiles, session);
        addTearDown(vm.dispose);

        // Two non-forced concurrent calls deduplicate into one repository call.
        final firstFuture = vm.loadSanctions();
        final duplicateFuture = vm.loadSanctions();
        expect(profiles.mySanctionsCalls, 1);
        expect(vm.sanctionsLoading, isTrue);

        // A forced call supersedes the in-flight request with a newer token.
        final forcedFuture = vm.loadSanctions(force: true);
        expect(profiles.mySanctionsCalls, 2);

        const newerSanctions = [
          MySanction(
            id: '7999',
            type: 'MUTE',
            reason: '最新处罚记录',
            startsAt: '2026-12-30 10:00',
            expiresAt: '2027-01-02 10:00',
            active: true,
          ),
        ];
        secondCompleter.complete(newerSanctions);
        await forcedFuture;
        expect(vm.sanctions.map((s) => s.id), ['7999']);
        expect(vm.sanctionsLoading, isFalse);
        expect(vm.sanctionsLoaded, isTrue);

        // Resolving the stale first request must not overwrite newer state.
        firstCompleter.complete(profiles.sanctions);
        await Future.wait([firstFuture, duplicateFuture]);
        expect(vm.sanctions.map((s) => s.id), ['7999']);
      },
    );

    test(
      'scopes report and sanction notifications while preserving ChangeNotifier compatibility',
      () async {
        final profiles = _FakeModerationProfileRepository();
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        final vm = ModerationViewModel(profiles, session);
        addTearDown(vm.dispose);

        var reportsEvents = 0;
        var sanctionsEvents = 0;
        var vmEvents = 0;
        vm.reportsListenable.addListener(() => reportsEvents++);
        vm.sanctionsListenable.addListener(() => sanctionsEvents++);
        vm.addListener(() => vmEvents++);

        await vm.ensureReportsLoaded();
        expect(profiles.myReportsCalls, 1);
        expect(reportsEvents, greaterThan(0));
        expect(sanctionsEvents, 0);
        expect(vmEvents, reportsEvents);

        // Second ensureReportsLoaded is a no-op once loaded.
        final reportsAfterLoad = reportsEvents;
        await vm.ensureReportsLoaded();
        expect(profiles.myReportsCalls, 1);
        expect(reportsEvents, reportsAfterLoad);

        await vm.ensureSanctionsLoaded();
        expect(profiles.mySanctionsCalls, 1);
        expect(reportsEvents, reportsAfterLoad);
        expect(sanctionsEvents, greaterThan(0));
        expect(vmEvents, reportsEvents + sanctionsEvents);

        // Second ensureSanctionsLoaded is a no-op once loaded.
        final sanctionsAfterLoad = sanctionsEvents;
        await vm.ensureSanctionsLoaded();
        expect(profiles.mySanctionsCalls, 1);
        expect(sanctionsEvents, sanctionsAfterLoad);
      },
    );
  });

  group('ModerationScreen widget tests', () {
    testWidgets('shows login prompt when logged out', (tester) async {
      final profiles = _FakeModerationProfileRepository();
      final session = Session(AccountFixture(), MemoryTokenStore());
      addTearDown(session.dispose);
      var loginTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ModerationScreen(
            profiles: profiles,
            session: session,
            onLogin: () => loginTapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('登录后查看举报处理进度与处罚申诉记录'), findsOneWidget);
      await tester.tap(find.text('登录'));
      expect(loginTapped, isTrue);
    });

    testWidgets(
      'renders My Reports tab with status badges, disposition note, and pagination',
      (tester) async {
        final profiles = _FakeModerationProfileRepository()
          ..paginateReports = true;
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ModerationScreen(
              profiles: profiles,
              session: session,
              onLogin: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('举报与处罚记录'), findsOneWidget);
        expect(find.text('我的举报'), findsOneWidget);
        expect(find.text('我的处罚'), findsOneWidget);
        expect(find.text('恶意广告评论内容'), findsOneWidget);
        expect(find.text('已删除违规评论并警告发布者'), findsOneWidget);
        expect(find.text('评论 · 垃圾广告'), findsOneWidget);
        expect(find.text('提交于 2026-12-28 14:20'), findsOneWidget);
        expect(find.text('处理于 2026-12-28 15:05'), findsOneWidget);

        // Load second page
        await tester.tap(
          find.byKey(const ValueKey('moderation-reports-load-more')),
        );
        await tester.pumpAndSettle();
        expect(find.text('待核实帖子内容'), findsOneWidget);
      },
    );

    testWidgets(
      'lazily loads sanctions only when switching from initialTab 0 and avoids refetch on switch back',
      (tester) async {
        final profiles = _FakeModerationProfileRepository();
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ModerationScreen(
              profiles: profiles,
              session: session,
              onLogin: () {},
              initialTab: 0,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(profiles.myReportsCalls, 1);
        expect(profiles.mySanctionsCalls, 0);
        expect(find.text('恶意广告评论内容'), findsOneWidget);

        // Switching to sanctions lazily fetches sanctions once.
        await tester.tap(
          find.byKey(const ValueKey('moderation-tab-sanctions')),
        );
        await tester.pumpAndSettle();

        expect(profiles.myReportsCalls, 1);
        expect(profiles.mySanctionsCalls, 1);
        expect(find.text('处罚原因：评论区不当言论'), findsOneWidget);

        // Switching back to reports does not refetch.
        await tester.tap(find.byKey(const ValueKey('moderation-tab-reports')));
        await tester.pumpAndSettle();

        expect(profiles.myReportsCalls, 1);
        expect(profiles.mySanctionsCalls, 1);
      },
    );

    testWidgets(
      'lazily loads reports only when switching from initialTab 1 and avoids refetch on switch back',
      (tester) async {
        final profiles = _FakeModerationProfileRepository();
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ModerationScreen(
              profiles: profiles,
              session: session,
              onLogin: () {},
              initialTab: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(profiles.mySanctionsCalls, 1);
        expect(profiles.myReportsCalls, 0);
        expect(find.text('处罚原因：评论区不当言论'), findsOneWidget);

        // Switching to reports lazily fetches reports once.
        await tester.tap(find.byKey(const ValueKey('moderation-tab-reports')));
        await tester.pumpAndSettle();

        expect(profiles.mySanctionsCalls, 1);
        expect(profiles.myReportsCalls, 1);
        expect(find.text('恶意广告评论内容'), findsOneWidget);

        // Switching back to sanctions does not refetch.
        await tester.tap(
          find.byKey(const ValueKey('moderation-tab-sanctions')),
        );
        await tester.pumpAndSettle();

        expect(profiles.mySanctionsCalls, 1);
        expect(profiles.myReportsCalls, 1);
      },
    );

    testWidgets(
      'invokes onOpenTarget for live valid internal links and keeps missing or invalid links non-interactive',
      (tester) async {
        final profiles = _FakeModerationProfileRepository(
          initialReports: const [
            MyModerationReport(
              id: '9201',
              targetType: 'COMMENT',
              targetId: '4021',
              targetExcerpt: '可跳转的评论目标',
              targetLink: '/articles/101#comment-4021',
              reason: 'SPAM',
              status: ModerationReportStatus.open,
            ),
            MyModerationReport(
              id: '9202',
              targetType: 'TOPIC',
              targetId: '518',
              targetExcerpt: '已删除帖子',
              targetLink: '/community/518',
              targetMissing: true,
              reason: 'ABUSE',
              status: ModerationReportStatus.resolved,
            ),
            MyModerationReport(
              id: '9203',
              targetType: 'ARTICLE',
              targetId: '303',
              targetExcerpt: '无链接记录',
              targetLink: '',
              reason: 'OTHER',
              status: ModerationReportStatus.open,
            ),
            MyModerationReport(
              id: '9204',
              targetType: 'ARTICLE',
              targetId: '304',
              targetExcerpt: '协议相对外链',
              targetLink: '//evil.example/articles/304',
              reason: 'SPAM',
              status: ModerationReportStatus.open,
            ),
            MyModerationReport(
              id: '9205',
              targetType: 'ARTICLE',
              targetId: '305',
              targetExcerpt: '外部绝对链接',
              targetLink: 'https://evil.example/articles/305',
              reason: 'SPAM',
              status: ModerationReportStatus.open,
            ),
          ],
        );
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');
        final opened = <MyModerationReport>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ModerationScreen(
              profiles: profiles,
              session: session,
              onLogin: () {},
              onOpenTarget: opened.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Live valid internal link renders affordance and invokes callback.
        final liveAffordance = find.byKey(
          const ValueKey('report-open-target-9201'),
        );
        expect(liveAffordance, findsOneWidget);
        await tester.tap(liveAffordance);
        await tester.pumpAndSettle();
        expect(opened.map((r) => r.id), ['9201']);

        // Missing, empty, protocol-relative, and external links stay non-interactive.
        final reportsScrollable = find.descendant(
          of: find.byKey(const ValueKey('moderation-reports-list')),
          matching: find.byType(Scrollable),
        );
        for (final id in const ['9202', '9203', '9204', '9205']) {
          expect(
            find.byKey(ValueKey('report-open-target-$id')),
            findsNothing,
            reason: 'Report $id should not expose an open-target affordance',
          );
          final card = find.byKey(ValueKey('report-card-$id'));
          await tester.scrollUntilVisible(
            card,
            200,
            scrollable: reportsScrollable,
          );
          await tester.tap(card);
          await tester.pumpAndSettle();
        }
        expect(opened.map((r) => r.id), ['9201']);
      },
    );

    testWidgets(
      'renders My Sanctions tab, disables pending appeal button, and submits appeal via bottom sheet',
      (tester) async {
        final profiles = _FakeModerationProfileRepository();
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ModerationScreen(
              profiles: profiles,
              session: session,
              onLogin: () {},
              initialTab: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('处罚原因：评论区不当言论'), findsOneWidget);
        expect(find.text('申诉理由：网络卡顿导致重复发送'), findsOneWidget);

        // Pending appeal button is disabled
        final pendingButton = tester.widget<FilledButton>(
          find.byKey(const ValueKey('sanction-appeal-button-7002')),
        );
        expect(pendingButton.onPressed, isNull);

        // Tap appeal button on sanction 7001
        await tester.tap(
          find.byKey(const ValueKey('sanction-appeal-button-7001')),
        );
        await tester.pumpAndSettle();

        expect(find.text('提交处罚申诉'), findsOneWidget);

        // Empty submission shows validation error
        await tester.tap(find.byKey(const ValueKey('appeal-submit-button')));
        await tester.pumpAndSettle();
        expect(find.text('请填写申诉理由'), findsOneWidget);

        // Enter valid reason and submit
        await tester.enterText(
          find.byKey(const ValueKey('appeal-reason-input')),
          '该发言并非引战，恳请重新核实',
        );
        await tester.tap(find.byKey(const ValueKey('appeal-submit-button')));
        await tester.pumpAndSettle();

        expect(profiles.submittedAppeals, hasLength(1));
        expect(profiles.submittedAppeals.single.sanctionId, '7001');
        expect(profiles.submittedAppeals.single.reason, '该发言并非引战，恳请重新核实');
        expect(find.text('申诉已提交，请等待审核'), findsOneWidget);

        // Button is now disabled with pending status
        final updatedButton = tester.widget<FilledButton>(
          find.byKey(const ValueKey('sanction-appeal-button-7001')),
        );
        expect(updatedButton.onPressed, isNull);
      },
    );

    testWidgets(
      'blocks back navigation in appeal sheet while submitting and re-enables it after settlement',
      (tester) async {
        final completer = Completer<SanctionAppealSummary>();
        final profiles = _FakeModerationProfileRepository()
          ..onSubmitAppeal = (_, _) => completer.future;
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ModerationScreen(
              profiles: profiles,
              session: session,
              onLogin: () {},
              initialTab: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('sanction-appeal-button-7001')),
        );
        await tester.pumpAndSettle();
        expect(find.text('提交处罚申诉'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('appeal-reason-input')),
          '请求人工复核处罚原因',
        );
        await tester.tap(find.byKey(const ValueKey('appeal-submit-button')));
        await tester.pump();

        // While in flight, PopScope disables popping and back navigation is blocked.
        final inFlightScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(inFlightScope.canPop, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.text('提交处罚申诉'), findsOneWidget);

        // Once submission settles (with an error), back navigation is re-enabled.
        completer.completeError(Exception('network timeout'));
        await tester.pumpAndSettle();

        final settledScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(settledScope.canPop, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('提交处罚申诉'), findsNothing);
      },
    );

    testWidgets(
      'SettingsScreen exposes Moderation & Reports entry when logged in',
      (tester) async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');
        final settings = AppSettings();
        addTearDown(settings.dispose);
        var moderationOpened = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(
              themeMode: () => settings.themeMode,
              onThemeChanged: settings.setThemeMode,
              changes: settings,
              settings: settings,
              session: session,
              onModeration: () => moderationOpened = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tile = find.byKey(const ValueKey('settings-moderation-tile'));
        await tester.scrollUntilVisible(tile, 200);
        expect(find.text('举报与处罚记录'), findsOneWidget);
        await tester.tap(tile);
        expect(moderationOpened, isTrue);
      },
    );

    testWidgets(
      'NoticeScreen displays moderation target button and triggers callback',
      (tester) async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        await session.login('first', 'password');
        final media = MediaAccessCoordinator(DemoMediaGateway(), session);
        addTearDown(media.dispose);
        final images = MediaImageCache(media, session);
        addTearDown(images.dispose);
        var opened = false;

        const message = MessageSummary(
          '3001',
          '举报处理结果',
          '您提交的举报已受理并完成处置',
          '2026-12-29T08:00:00Z',
          targetKind: NotificationTargetKind.moderation,
          targetSection: 'reports',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: NoticeScreen(
              model: NoticeViewModel(message, session),
              images: images,
              onOpenTarget: () => opened = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final actionButton = find.byKey(const ValueKey('notice-open-target'));
        expect(actionButton, findsOneWidget);
        expect(find.text('前往举报与处罚记录'), findsOneWidget);
        await tester.tap(actionButton);
        expect(opened, isTrue);
      },
    );
  });
}
