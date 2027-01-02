import 'dart:async';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/features/resources/resource_feed.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _RecordingSearchRepository extends DemoResourceRepository {
  final pageCalls = <({int page, String? query, int? category})>[];
  final searchCalls =
      <
        ({
          int page,
          String query,
          int? category,
          SearchSort? sort,
          SearchPublishedWithin? publishedWithin,
          List<String> tags,
          List<String> excludeTags,
        })
      >[];

  @override
  Future<PageSlice<Resource>> page(int page, {String? query, int? category}) {
    pageCalls.add((page: page, query: query, category: category));
    return super.page(page, query: query, category: category);
  }

  @override
  Future<PageSlice<Resource>> searchAll(
    int page, {
    required String query,
    int? category,
    String? tag,
    SearchSort? sort,
    SearchPublishedWithin? publishedWithin,
    List<String> tags = const [],
    List<String> excludeTags = const [],
  }) {
    searchCalls.add((
      page: page,
      query: query,
      category: category,
      sort: sort,
      publishedWithin: publishedWithin,
      tags: List<String>.unmodifiable(tags),
      excludeTags: List<String>.unmodifiable(excludeTags),
    ));
    return super.searchAll(
      page,
      query: query,
      category: category,
      tag: tag,
      sort: sort,
      publishedWithin: publishedWithin,
      tags: tags,
      excludeTags: excludeTags,
    );
  }

  @override
  Future<List<String>> searchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    return [trimmed, '$trimmed动画', '$trimmed音乐'];
  }

  @override
  Future<List<TrendingSearchTerm>> trendingSearchTerms({int limit = 10}) async {
    return const [
      TrendingSearchTerm(term: '热门动画', tagId: '101', count: 15, score: 9.5),
      TrendingSearchTerm(term: '热门音乐', tagId: '102', count: 11, score: 7.2),
    ].take(limit.clamp(1, 10)).toList(growable: false);
  }
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'DiscoverScreen shows sort, publish-time, and tag controls for content scopes and hides them for topic/user scopes',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingSearchRepository();
      final model = DiscoverViewModel(
        repo,
        community: DemoCommunityRepository(),
        profiles: DemoProfileRepository(),
      );
      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
              openTopic: (_) {},
              openUser: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('discover-search-filter-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-search-time-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-tag-filter-button')),
        findsOneWidget,
      );

      for (final kind in ResourceKind.values) {
        final scopeChip = find.widgetWithText(ChoiceChip, kind.label);
        await tester.ensureVisible(scopeChip);
        await tester.tap(scopeChip);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('discover-search-filter-bar')),
          findsOneWidget,
          reason: 'Filter bar must be visible for ${kind.label}',
        );
        expect(
          find.byKey(const ValueKey('discover-search-time-bar')),
          findsOneWidget,
          reason: 'Time bar must be visible for ${kind.label}',
        );
      }

      // Switch to topic scope -> content-only filter controls must be hidden.
      final topicChip = find.widgetWithText(ChoiceChip, '帖子');
      await tester.ensureVisible(topicChip);
      await tester.tap(topicChip);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('discover-search-filter-bar')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('discover-search-time-bar')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('discover-tag-filter-button')),
        findsNothing,
      );

      // Switch to user scope -> content-only filter controls remain hidden.
      final userChip = find.widgetWithText(ChoiceChip, '用户');
      await tester.ensureVisible(userChip);
      await tester.tap(userChip);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('discover-search-filter-bar')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('discover-search-time-bar')),
        findsNothing,
      );

      // Switch back to video scope -> controls reappear.
      final videoChip = find.widgetWithText(ChoiceChip, '视频');
      await tester.ensureVisible(videoChip);
      await tester.tap(videoChip);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('discover-search-filter-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-search-time-bar')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'DiscoverScreen applies sort, publish-time, tag sheet filters, and clears filters cleanly',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingSearchRepository();
      final model = DiscoverViewModel(repo);
      final deps = testDependencies();
      addTearDown(deps.dispose);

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

      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '小马');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      // Tap Popular sort chip.
      await tester.tap(find.byKey(const ValueKey('discover-sort-popular')));
      await tester.pumpAndSettle();
      expect(model.searchSort, SearchSort.popular);
      expect(repo.searchCalls.last.sort, SearchSort.popular);
      expect(repo.searchCalls.last.page, 1);

      // Tap Week publish-time chip.
      await tester.tap(find.byKey(const ValueKey('discover-time-week')));
      await tester.pumpAndSettle();
      expect(model.publishedWithin, SearchPublishedWithin.week);
      expect(repo.searchCalls.last.publishedWithin, SearchPublishedWithin.week);

      // Open tag filter sheet, validate >60 chars, add include and exclude tags, and apply.
      final tagButton = find.byKey(
        const ValueKey('discover-tag-filter-button'),
      );
      await tester.ensureVisible(tagButton);
      await tester.tap(tagButton);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('tag-filter-include-input')),
        'a' * 61,
      );
      await tester.tap(find.byKey(const ValueKey('tag-filter-include-add')));
      await tester.pumpAndSettle();
      expect(find.text('单个标签最多 60 个字符'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('tag-filter-include-input')),
        '动画, 同人短片',
      );
      await tester.tap(find.byKey(const ValueKey('tag-filter-include-add')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('tag-filter-exclude-input')),
        '催泪',
      );
      await tester.tap(find.byKey(const ValueKey('tag-filter-exclude-add')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('tag-filter-apply')));
      await tester.pumpAndSettle();

      expect(model.includeTags, ['动画', '同人短片']);
      expect(model.excludeTags, ['催泪']);
      expect(repo.searchCalls.last.tags, ['动画', '同人短片']);
      expect(repo.searchCalls.last.excludeTags, ['催泪']);
      expect(find.text('+动画'), findsOneWidget);
      expect(find.text('-催泪'), findsOneWidget);
      expect(find.text('标签 (3)'), findsOneWidget);

      // Clear all filters cleanly.
      final clearButton = find.byKey(
        const ValueKey('discover-clear-filters-button'),
      );
      await tester.ensureVisible(clearButton);
      await tester.tap(clearButton);
      await tester.pumpAndSettle();

      expect(model.hasActiveSearchFilters, isFalse);
      expect(model.searchSort, SearchSort.relevance);
      expect(model.publishedWithin, SearchPublishedWithin.all);
      expect(model.includeTags, isEmpty);
      expect(model.excludeTags, isEmpty);
      expect(
        find.byKey(const ValueKey('discover-clear-filters-button')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiscoverScreen does not fetch resources when searching topics or users, and fetches fresh resources on return to content scope',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingSearchRepository();
      final community = _RecordingCommunityRepository();
      final profiles = _RecordingProfileRepository();
      final model = DiscoverViewModel(
        repo,
        community: community,
        profiles: profiles,
      );
      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
              openTopic: (_) {},
              openUser: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();

      // Switch to Topics scope before typing.
      final topicChip = find.widgetWithText(ChoiceChip, '帖子');
      await tester.ensureVisible(topicChip);
      await tester.tap(topicChip);
      await tester.pumpAndSettle();

      repo.pageCalls.clear();
      repo.searchCalls.clear();

      // 1) Debounced typing in Topics scope -> 0 resource search calls.
      await tester.enterText(find.byType(TextField), '小马');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(repo.pageCalls, isEmpty);
      expect(repo.searchCalls, isEmpty);
      expect(community.topicQueries, ['小马']);

      // 2) Submitting in Topics scope -> still 0 resource search calls.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(repo.pageCalls, isEmpty);
      expect(repo.searchCalls, isEmpty);
      expect(community.topicQueries, ['小马', '小马']);

      // 3) Switching to Users scope -> still 0 resource search calls.
      final userChip = find.widgetWithText(ChoiceChip, '用户');
      await tester.ensureVisible(userChip);
      await tester.tap(userChip);
      await tester.pumpAndSettle();
      expect(repo.pageCalls, isEmpty);
      expect(repo.searchCalls, isEmpty);
      expect(profiles.userQueries, ['小马']);

      // 4) Switching back to All Works -> exactly 1 fresh resource search call.
      final allWorksChip = find.widgetWithText(ChoiceChip, '全部作品');
      await tester.ensureVisible(allWorksChip);
      await tester.tap(allWorksChip);
      await tester.pumpAndSettle();
      expect(repo.pageCalls, hasLength(1));
      expect(repo.pageCalls.single.query, '小马');
      expect(repo.pageCalls.single.category, isNull);
      expect(repo.searchCalls, isEmpty);

      // 5) Switching to a category scope -> 1 fresh category resource search.
      final videoChip = find.widgetWithText(ChoiceChip, '视频');
      await tester.ensureVisible(videoChip);
      await tester.tap(videoChip);
      await tester.pumpAndSettle();
      expect(repo.pageCalls, hasLength(2));
      expect(repo.pageCalls.last.query, '小马');
      expect(repo.pageCalls.last.category, ResourceKind.video.index);

      // 6) Closing search restores browse feed cleanly.
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(model.query, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiscoverScreen typing and cursor moves do not rebuild filter or time bars and toggle recent, trending, and suggestions cleanly',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      settings.recordRecentSearch('雪花莲');

      final repo = _RecordingSearchRepository();
      final model = DiscoverViewModel(repo, settings: settings);
      final deps = testDependencies();
      addTearDown(deps.dispose);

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

      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();

      final filterBarBefore = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('discover-search-filter-bar')),
      );
      final timeBarBefore = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('discover-search-time-bar')),
      );
      final recentBefore = tester.widget<Column>(
        find.byKey(const ValueKey('discover-recent-searches')),
      );
      final trendingBefore = tester.widget<Column>(
        find.byKey(const ValueKey('discover-trending-searches')),
      );

      // Whitespace-only input is treated as empty and must not rebuild filter,
      // time, recent, or trending widgets.
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-filter-bar')),
        ),
        same(filterBarBefore),
      );
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-time-bar')),
        ),
        same(timeBarBefore),
      );
      expect(
        tester.widget<Column>(
          find.byKey(const ValueKey('discover-recent-searches')),
        ),
        same(recentBefore),
      );
      expect(
        tester.widget<Column>(
          find.byKey(const ValueKey('discover-trending-searches')),
        ),
        same(trendingBefore),
      );

      // Multi-character typing and cursor movement before debounce must not
      // rebuild filter or time bars, while hiding recent and trending sections.
      for (final text in const ['小', '小马', '小马驹']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump();
        expect(
          tester.widget<SingleChildScrollView>(
            find.byKey(const ValueKey('discover-search-filter-bar')),
          ),
          same(filterBarBefore),
          reason: 'Filter bar must not rebuild on typing "$text"',
        );
        expect(
          tester.widget<SingleChildScrollView>(
            find.byKey(const ValueKey('discover-search-time-bar')),
          ),
          same(timeBarBefore),
          reason: 'Time bar must not rebuild on typing "$text"',
        );
        expect(
          find.byKey(const ValueKey('discover-recent-searches')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('discover-trending-searches')),
          findsNothing,
        );
      }

      // Moving the cursor without changing text must not rebuild filter/time bars.
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      controller.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-filter-bar')),
        ),
        same(filterBarBefore),
      );
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-time-bar')),
        ),
        same(timeBarBefore),
      );

      // Allow debounce to fire so suggestions load from the repository.
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, '小马驹动画'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '小马驹音乐'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '小马驹'), findsNothing);

      // Typing exact match for a suggestion updates suggestions without
      // rebuilding filter or time bars.
      final filterBarAfterDebounce = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('discover-search-filter-bar')),
      );
      final timeBarAfterDebounce = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('discover-search-time-bar')),
      );
      await tester.enterText(find.byType(TextField), '小马驹动画');
      await tester.pump();
      expect(find.widgetWithText(ActionChip, '小马驹动画'), findsNothing);
      expect(find.widgetWithText(ActionChip, '小马驹音乐'), findsOneWidget);
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-filter-bar')),
        ),
        same(filterBarAfterDebounce),
      );
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-time-bar')),
        ),
        same(timeBarAfterDebounce),
      );

      // Clearing search text immediately restores recent & trending sections
      // and hides suggestions.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-trending-searches')),
        findsOneWidget,
      );
      expect(find.widgetWithText(ActionChip, '小马驹音乐'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiscoverScreen launched with initialTag preserves tag filter and empty-search history state',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      settings.recordRecentSearch('雪花莲');

      final repo = _RecordingSearchRepository();
      final model = DiscoverViewModel(repo, settings: settings);
      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
              initialTag: '动画',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+动画'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-trending-searches')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiscoverScreen isolates loadNext pagination from TabBar and search chip bars, and isolates search metadata updates from ResourceFeed and TabBar',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _PaginatedIsolationRepository();
      final model = DiscoverViewModel(repo);
      final deps = testDependencies();
      addTearDown(deps.dispose);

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

      final tabBarBeforeLoadNext = tester.widget<TabBar>(find.byType(TabBar));
      final resourceFeedBeforeLoadNext = tester.widget<ResourceFeed>(
        find.byType(ResourceFeed),
      );
      final scrollViewBeforeLoadNext = tester.widget<CustomScrollView>(
        find.descendant(
          of: find.byType(ResourceFeed),
          matching: find.byType(CustomScrollView),
        ),
      );

      // Pause page 2 to verify shuffle button reflects loading state without
      // rebuilding TabBar or the main content switcher.
      repo.nextPageCompleter = Completer<PageSlice<Resource>>();
      final nextFuture = model.loadNext();
      await tester.pump();

      final shuffleButtonLoading = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('换一换'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(shuffleButtonLoading.onPressed, isNull);
      expect(
        tester.widget<TabBar>(find.byType(TabBar)),
        same(tabBarBeforeLoadNext),
      );
      expect(
        tester.widget<ResourceFeed>(find.byType(ResourceFeed)),
        same(resourceFeedBeforeLoadNext),
      );

      repo.nextPageCompleter!.complete(
        PageSlice([
          Resource(
            id: 201,
            title: '第二页作品',
            cover: '',
            author: '作者',
            authorId: 1,
            avatar: '',
            kind: ResourceKind.video,
          ),
        ], true),
      );
      repo.nextPageCompleter = null;
      await nextFuture;
      await tester.pumpAndSettle();

      final shuffleButtonReady = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('换一换'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(shuffleButtonReady.onPressed, isNotNull);
      expect(
        tester.widget<TabBar>(find.byType(TabBar)),
        same(tabBarBeforeLoadNext),
      );
      expect(
        tester.widget<ResourceFeed>(find.byType(ResourceFeed)),
        same(resourceFeedBeforeLoadNext),
      );
      expect(
        tester.widget<CustomScrollView>(
          find.descendant(
            of: find.byType(ResourceFeed),
            matching: find.byType(CustomScrollView),
          ),
        ),
        isNot(same(scrollViewBeforeLoadNext)),
      );

      // Enter search mode: verify loadTrendingTerms and updateSearchMeta do not
      // rebuild ResourceFeed or the collapsed section TabBar, and loadNext does
      // not rebuild TabBar or the search filter/time chip bars.
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();

      final tabBarInSearch = tester.widget<TabBar>(find.byType(TabBar));
      final filterBarInSearch = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('discover-search-filter-bar')),
      );
      final timeBarInSearch = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('discover-search-time-bar')),
      );
      final feedScrollViewInSearch = tester.widget<CustomScrollView>(
        find.descendant(
          of: find.byType(ResourceFeed),
          matching: find.byType(CustomScrollView),
        ),
      );

      await model.loadTrendingTerms(force: true);
      await tester.pumpAndSettle();
      expect(tester.widget<TabBar>(find.byType(TabBar)), same(tabBarInSearch));
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-filter-bar')),
        ),
        same(filterBarInSearch),
      );
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-time-bar')),
        ),
        same(timeBarInSearch),
      );
      expect(
        tester.widget<CustomScrollView>(
          find.descendant(
            of: find.byType(ResourceFeed),
            matching: find.byType(CustomScrollView),
          ),
        ),
        same(feedScrollViewInSearch),
      );

      await model.updateSearchMeta('小马');
      await tester.pumpAndSettle();
      expect(tester.widget<TabBar>(find.byType(TabBar)), same(tabBarInSearch));
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-filter-bar')),
        ),
        same(filterBarInSearch),
      );
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-time-bar')),
        ),
        same(timeBarInSearch),
      );
      expect(
        tester.widget<CustomScrollView>(
          find.descendant(
            of: find.byType(ResourceFeed),
            matching: find.byType(CustomScrollView),
          ),
        ),
        same(feedScrollViewInSearch),
      );

      await model.loadNext();
      await tester.pumpAndSettle();
      expect(tester.widget<TabBar>(find.byType(TabBar)), same(tabBarInSearch));
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-filter-bar')),
        ),
        same(filterBarInSearch),
      );
      expect(
        tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('discover-search-time-bar')),
        ),
        same(timeBarInSearch),
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _PaginatedIsolationRepository extends DemoResourceRepository {
  Completer<PageSlice<Resource>>? nextPageCompleter;

  @override
  Future<PageSlice<Resource>> recommendations(int page, {required int seed}) {
    if (nextPageCompleter != null) {
      return nextPageCompleter!.future;
    }
    return Future.value(
      PageSlice(
        List.generate(
          12,
          (index) => Resource(
            id: page * 100 + index + 1,
            title: '推荐作品第$page页-$index',
            cover: '',
            author: '作者',
            authorId: 1,
            avatar: '',
            kind: ResourceKind.video,
          ),
        ),
        page < 4,
      ),
    );
  }

  @override
  Future<List<TrendingSearchTerm>> trendingSearchTerms({
    int limit = 10,
  }) async => const [
    TrendingSearchTerm(term: '动画', tagId: '101', count: 15, score: 9.5),
    TrendingSearchTerm(term: '音乐', tagId: '102', count: 11, score: 7.2),
  ];

  @override
  Future<List<String>> searchSuggestions(String keyword) async => [
    '$keyword动画',
    '$keyword音乐',
  ];

  @override
  Future<SearchOverview> searchOverview(String keyword) async =>
      const SearchOverview(
        videoCount: 8,
        musicCount: 4,
        topicCount: 3,
        userCount: 2,
      );
}

class _RecordingCommunityRepository extends DemoCommunityRepository {
  final topicQueries = <String>[];

  @override
  Future<PageSlice<CommunityPost>> searchTopics(int page, String query) {
    topicQueries.add(query);
    return super.searchTopics(page, query);
  }
}

class _RecordingProfileRepository extends DemoProfileRepository {
  final userQueries = <String>[];

  @override
  Future<PageSlice<UserProfile>> searchUsers(int page, String query) {
    userQueries.add(query);
    return super.searchUsers(page, query);
  }
}
