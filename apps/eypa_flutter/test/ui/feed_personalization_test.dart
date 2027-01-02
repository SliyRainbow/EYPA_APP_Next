import 'dart:async';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/recommendation_preferences.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/features/settings/feed_preferences_screen.dart';
import 'package:eypa/features/settings/privacy_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _TrackingFeedRepository extends DemoResourceRepository {
  _TrackingFeedRepository({
    super.initialOnboardingPending,
    super.initialRecommendationPrivacy,
    this.customResources,
  });

  final List<Resource>? customResources;
  int interestOverviewCalls = 0;
  int recommendationPrivacyCalls = 0;
  int dismissedArticlesCalls = 0;
  int mutedAuthorsCalls = 0;
  int mutedTagsCalls = 0;
  final declaredCalls = <List<int>>[];
  int skipCalls = 0;
  final dismissedArticleIds = <int>[];
  final restoredArticleIds = <int>[];
  final mutedAuthorIds = <int>[];
  final unmutedAuthorIds = <int>[];
  final mutedTagIds = <int>[];
  final unmutedTagIds = <int>[];
  Completer<void>? pendingRestoreArticle;
  Future<RecommendationPrivacySettings> Function(
    RecommendationPrivacySettings next,
  )?
  onUpdatePrivacy;
  Future<PageSlice<DismissedRecommendationArticle>> Function(int page)?
  onDismissedArticles;
  Future<List<MutedRecommendationAuthor>> Function()? onMutedAuthors;
  Future<List<MutedRecommendationTag>> Function()? onMutedTags;

  @override
  Future<PageSlice<Resource>> recommendations(
    int page, {
    required int seed,
  }) async {
    if (page > 1) return PageSlice(const [], false);
    return PageSlice(
      customResources ?? DemoResourceRepository.resources.take(3).toList(),
      false,
    );
  }

  @override
  Future<InterestOverview> interestOverview() {
    interestOverviewCalls++;
    return super.interestOverview();
  }

  @override
  Future<RecommendationPrivacySettings> recommendationPrivacy() {
    recommendationPrivacyCalls++;
    return super.recommendationPrivacy();
  }

  @override
  Future<PageSlice<DismissedRecommendationArticle>>
  dismissedRecommendationArticles(int page, {int size = 20}) {
    dismissedArticlesCalls++;
    final handler = onDismissedArticles;
    if (handler != null) {
      return handler(page);
    }
    return super.dismissedRecommendationArticles(page, size: size);
  }

  @override
  Future<List<MutedRecommendationAuthor>> mutedRecommendationAuthors() {
    mutedAuthorsCalls++;
    final handler = onMutedAuthors;
    if (handler != null) {
      return handler();
    }
    return super.mutedRecommendationAuthors();
  }

  @override
  Future<List<MutedRecommendationTag>> mutedRecommendationTags() {
    mutedTagsCalls++;
    final handler = onMutedTags;
    if (handler != null) {
      return handler();
    }
    return super.mutedRecommendationTags();
  }

  @override
  Future<InterestOverview> declareInterests(List<int> tagIds) {
    declaredCalls.add(List.of(tagIds));
    return super.declareInterests(tagIds);
  }

  @override
  Future<void> skipInterestOnboarding() {
    skipCalls++;
    return super.skipInterestOnboarding();
  }

  @override
  Future<void> dismissRecommendationArticle(int articleId) {
    dismissedArticleIds.add(articleId);
    return super.dismissRecommendationArticle(articleId);
  }

  @override
  Future<void> restoreRecommendationArticle(int articleId) async {
    restoredArticleIds.add(articleId);
    final pending = pendingRestoreArticle;
    if (pending != null) {
      await pending.future;
      return;
    }
    await super.restoreRecommendationArticle(articleId);
  }

  @override
  Future<RecommendationPrivacySettings> updateRecommendationPrivacy(
    RecommendationPrivacySettings next,
  ) {
    final handler = onUpdatePrivacy;
    if (handler != null) {
      return handler(next);
    }
    return super.updateRecommendationPrivacy(next);
  }

  @override
  Future<void> muteRecommendationAuthor(int authorId) {
    mutedAuthorIds.add(authorId);
    return super.muteRecommendationAuthor(authorId);
  }

  @override
  Future<void> unmuteRecommendationAuthor(int authorId) {
    unmutedAuthorIds.add(authorId);
    return super.unmuteRecommendationAuthor(authorId);
  }

  @override
  Future<void> muteRecommendationTag(int tagId) {
    mutedTagIds.add(tagId);
    return super.muteRecommendationTag(tagId);
  }

  @override
  Future<void> unmuteRecommendationTag(int tagId) {
    unmutedTagIds.add(tagId);
    return super.unmuteRecommendationTag(tagId);
  }
}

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
    'signed-in user sees interest onboarding sheet and can select chips and Save',
    (tester) async {
      _setPhoneSize(tester);
      final repo = _TrackingFeedRepository(initialOnboardingPending: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final model = DiscoverViewModel(repo, session: deps.session);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('interest-onboarding-sheet')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('onboarding-interest-chip-102')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding-save-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('interest-onboarding-sheet')),
        findsNothing,
      );
      expect(repo.declaredCalls, [
        [101, 102],
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('signed-in user can Skip interest onboarding sheet', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final repo = _TrackingFeedRepository(initialOnboardingPending: true);
    final deps = testDependencies(resources: repo);
    addTearDown(deps.dispose);
    await deps.session.authorize();
    final model = DiscoverViewModel(repo, session: deps.session);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiscoverScreen(
            model: model,
            images: deps.images,
            openResource: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('interest-onboarding-sheet')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('onboarding-skip-button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('interest-onboarding-sheet')),
      findsNothing,
    );
    expect(repo.skipCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'onboarding sheet never shows for guest users or when personalized recommendations are disabled',
    (tester) async {
      _setPhoneSize(tester);
      final guestRepo = _TrackingFeedRepository(initialOnboardingPending: true);
      final guestDeps = testDependencies(resources: guestRepo);
      addTearDown(guestDeps.dispose);
      final guestModel = DiscoverViewModel(
        guestRepo,
        session: guestDeps.session,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: guestModel,
              images: guestDeps.images,
              openResource: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('interest-onboarding-sheet')),
        findsNothing,
      );
      expect(guestRepo.interestOverviewCalls, 0);

      final disabledRepo = _TrackingFeedRepository(
        initialOnboardingPending: true,
        initialRecommendationPrivacy: const RecommendationPrivacySettings(
          historyEnabled: true,
          personalizedEnabled: false,
        ),
      );
      final disabledDeps = testDependencies(resources: disabledRepo);
      addTearDown(disabledDeps.dispose);
      await disabledDeps.session.authorize();
      final disabledModel = DiscoverViewModel(
        disabledRepo,
        session: disabledDeps.session,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: disabledModel,
              images: disabledDeps.images,
              openResource: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('interest-onboarding-sheet')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recommended feed card overflow menu dismisses card locally and Undo restores it via DELETE',
    (tester) async {
      _setPhoneSize(tester);
      final customItems = [
        Resource(
          id: 501,
          title: '待隐藏作品',
          cover: '',
          author: '作者甲',
          authorId: 77,
          avatar: '',
          kind: ResourceKind.video,
          tags: const ['动画'],
          recommendReason: '因为你喜欢「动画」',
        ),
        Resource(
          id: 502,
          title: '保留作品',
          cover: '',
          author: '作者乙',
          authorId: 88,
          avatar: '',
          kind: ResourceKind.article,
          tags: const ['文学'],
        ),
      ];
      final repo = _TrackingFeedRepository(
        initialOnboardingPending: false,
        customResources: customItems,
      );
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final model = DiscoverViewModel(repo, session: deps.session);
      var openedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) => openedCount++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('待隐藏作品'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('resource-card-more-501')));
      await tester.pumpAndSettle();
      expect(openedCount, 0);
      expect(
        find.byKey(const ValueKey('recommendation-feedback-sheet')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('feedback-action-dismiss-article')),
      );
      await tester.pumpAndSettle();

      expect(find.text('待隐藏作品'), findsNothing);
      expect(repo.dismissedArticleIds, [501]);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();

      expect(repo.restoredArticleIds, [501]);
      expect(find.text('待隐藏作品'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PrivacySettingsScreen opens FeedPreferencesScreen to edit interests and restore muted items',
    (tester) async {
      _setPhoneSize(tester);
      final repo = _TrackingFeedRepository();
      await repo.dismissRecommendationArticle(1);
      await repo.muteRecommendationAuthor(1);
      await repo.muteRecommendationTag(102);

      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: PrivacySettingsScreen(
            profiles: deps.profiles,
            resources: repo,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final entry = find.byKey(
        const ValueKey('privacy-feed-preferences-entry'),
      );
      await tester.scrollUntilVisible(entry, 200);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.text('兴趣与推荐偏好'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('settings-interest-chip-103')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-pref-save-interests')));
      await tester.pumpAndSettle();
      expect(repo.declaredCalls.last, [101, 103]);

      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-muted')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dismissed-article-tile-1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('restore-article-1')));
      await tester.pumpAndSettle();
      expect(repo.restoredArticleIds, [1]);
      expect(
        find.byKey(const ValueKey('dismissed-article-tile-1')),
        findsNothing,
      );

      final unmuteAuthorBtn = find.byKey(const ValueKey('unmute-author-1'));
      await tester.ensureVisible(unmuteAuthorBtn);
      await tester.pumpAndSettle();
      await tester.tap(unmuteAuthorBtn);
      await tester.pumpAndSettle();
      expect(repo.unmutedAuthorIds, [1]);
      expect(find.byKey(const ValueKey('muted-author-tile-1')), findsNothing);

      final unmuteTagBtn = find.byKey(const ValueKey('unmute-tag-102'));
      await tester.ensureVisible(unmuteTagBtn);
      await tester.pumpAndSettle();
      await tester.tap(unmuteTagBtn);
      await tester.pumpAndSettle();
      expect(repo.unmutedTagIds, [102]);
      expect(find.byKey(const ValueKey('muted-tag-tile-102')), findsNothing);

      // Logout clears cached state and switches screen to login prompt.
      await deps.session.logout();
      await tester.pumpAndSettle();
      expect(find.text('登录后管理兴趣与推荐偏好'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FeedPreferencesScreen ignores stale in-flight item mutation after session generation changes',
    (tester) async {
      _setPhoneSize(tester);
      final pending = Completer<void>();
      final repo = _TrackingFeedRepository()..pendingRestoreArticle = pending;
      await repo.dismissRecommendationArticle(1);

      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: FeedPreferencesScreen(
            resources: repo,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-muted')));
      await tester.pumpAndSettle();

      final restoreButton = find.byKey(const ValueKey('restore-article-1'));
      expect(restoreButton, findsOneWidget);

      // Start in-flight restore mutation; button becomes disabled while busy.
      await tester.tap(restoreButton);
      await tester.pump();
      expect(tester.widget<OutlinedButton>(restoreButton).onPressed, isNull);

      // Switch session generation while the mutation is still in flight.
      await deps.session.logout();
      await deps.session.authorize();
      await tester.pumpAndSettle();

      // Switch back to the muted tab for the new session.
      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-muted')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dismissed-article-tile-1')),
        findsOneWidget,
      );
      expect(tester.widget<OutlinedButton>(restoreButton).onPressed, isNotNull);

      // Completing the stale mutation must not mutate the new session or show a stale SnackBar.
      pending.complete();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dismissed-article-tile-1')),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FeedPreferencesScreen rolls back optimistic privacy update on error and discards stale completion',
    (tester) async {
      _setPhoneSize(tester);
      final repo = _TrackingFeedRepository();
      repo.onUpdatePrivacy = (_) => Future<RecommendationPrivacySettings>.error(
        Exception('network down'),
      );

      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: FeedPreferencesScreen(
            resources: repo,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switchFinder = find.byKey(
        const ValueKey('feed-pref-personalized-switch'),
      );
      expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      // Value rolled back and fallback error SnackBar displayed.
      expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
      expect(find.text('更新推荐设置失败，请稍后重试'), findsOneWidget);

      // Now verify stale in-flight optimistic update is discarded across session switch.
      final pending = Completer<RecommendationPrivacySettings>();
      repo.onUpdatePrivacy = (_) => pending.future;
      await tester.tap(switchFinder);
      await tester.pump();
      expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

      await deps.session.logout();
      await deps.session.authorize();
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

      pending.complete(
        const RecommendationPrivacySettings(
          historyEnabled: true,
          personalizedEnabled: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FeedPreferencesScreen lazy-loads muted tab once and isolates muted endpoint failures from Tab 0',
    (tester) async {
      _setPhoneSize(tester);
      final repo = _TrackingFeedRepository();
      await repo.dismissRecommendationArticle(1);
      await repo.muteRecommendationAuthor(1);
      await repo.muteRecommendationTag(102);

      // Fail muted endpoints initially to verify Tab 0 still renders normally.
      repo.onMutedAuthors = () => Future<List<MutedRecommendationAuthor>>.error(
        Exception('muted authors unavailable'),
      );

      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: FeedPreferencesScreen(
            resources: repo,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Opening the screen issues only the 2 preferences endpoints, not the 3 muted endpoints.
      expect(repo.interestOverviewCalls, 1);
      expect(repo.recommendationPrivacyCalls, 1);
      expect(repo.dismissedArticlesCalls, 0);
      expect(repo.mutedAuthorsCalls, 0);
      expect(repo.mutedTagsCalls, 0);

      // Tab 0 renders normally even though a muted endpoint is configured to fail.
      expect(
        find.byKey(const ValueKey('feed-pref-personalized-switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-interest-chip-101')),
        findsOneWidget,
      );

      // Switching to Tab 1 triggers the 3 muted endpoints and shows Tab 1's error panel.
      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-muted')));
      await tester.pumpAndSettle();

      expect(repo.dismissedArticlesCalls, 1);
      expect(repo.mutedAuthorsCalls, 1);
      expect(repo.mutedTagsCalls, 1);
      expect(find.text('重试'), findsOneWidget);

      // Tab 0 remains intact when switching back.
      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-interests')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feed-pref-personalized-switch')),
        findsOneWidget,
      );
      expect(repo.interestOverviewCalls, 1);
      expect(repo.recommendationPrivacyCalls, 1);

      // Clear error, switch back to Tab 1, and tap Retry to load muted lists.
      repo.onMutedAuthors = null;
      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-muted')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(repo.dismissedArticlesCalls, 2);
      expect(repo.mutedAuthorsCalls, 2);
      expect(repo.mutedTagsCalls, 2);
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.byType(SliverList), findsNWidgets(3));
      expect(
        find.byKey(const ValueKey('dismissed-article-tile-1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('muted-author-tile-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('muted-tag-tile-102')), findsOneWidget);

      // Subsequent tab switches must not re-fetch either tab.
      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-interests')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-pref-tab-muted')));
      await tester.pumpAndSettle();

      expect(repo.interestOverviewCalls, 1);
      expect(repo.recommendationPrivacyCalls, 1);
      expect(repo.dismissedArticlesCalls, 2);
      expect(repo.mutedAuthorsCalls, 2);
      expect(repo.mutedTagsCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
