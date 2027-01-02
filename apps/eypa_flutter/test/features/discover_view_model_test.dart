import 'dart:async';

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/search_history.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter_test/flutter_test.dart';

class ControlledResources extends DemoResourceRepository {
  final calls = <Completer<List<Resource>>>[];
  final requests = <({int page, String? query, int? category, int? seed})>[];
  final searchRequests =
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
  Future<PageSlice<Resource>> recommendations(int page, {required int seed}) =>
      _fetch(page, seed: seed);
  @override
  Future<PageSlice<Resource>> page(int page, {String? query, int? category}) =>
      _fetch(page, query: query, category: category);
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
    final call = Completer<List<Resource>>();
    calls.add(call);
    searchRequests.add((
      page: page,
      query: query,
      category: category,
      sort: sort,
      publishedWithin: publishedWithin,
      tags: List<String>.unmodifiable(tags),
      excludeTags: List<String>.unmodifiable(excludeTags),
    ));
    return call.future.then((items) => PageSlice(items, items.isNotEmpty));
  }

  Future<PageSlice<Resource>> _fetch(
    int page, {
    String? query,
    int? category,
    int? seed,
  }) {
    final call = Completer<List<Resource>>();
    calls.add(call);
    requests.add((page: page, query: query, category: category, seed: seed));
    return call.future.then((items) => PageSlice(items, items.isNotEmpty));
  }
}

List<Resource> resources(int start, int count) => List.generate(
  count,
  (index) => Resource(
    id: start + index,
    title: 'Resource ${start + index}',
    cover: '',
    author: '',
    authorId: 1,
    avatar: '',
    kind: ResourceKind.article,
  ),
);

void main() {
  test(
    'concurrent pagination does not duplicate the request or rows',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh();
      final second = model.loadNext();
      expect(repository.calls, hasLength(1));
      repository.calls[0].complete(resources(1, 20));
      await first;
      await second;
      final next = model.loadNext();
      repository.calls[1].complete(resources(15, 20));
      await next;
      expect(model.items, hasLength(34));
      expect(model.items.map((v) => v.id).toSet(), hasLength(34));
    },
  );
  test('late search response cannot overwrite the current query', () async {
    final repository = ControlledResources();
    final model = DiscoverViewModel(repository);
    addTearDown(model.dispose);
    final old = model.refresh(query: 'old');
    final current = model.refresh(query: 'new');
    repository.calls[1].complete(resources(100, 2));
    await current;
    repository.calls[0].complete(resources(1, 20));
    await old;
    expect(model.items.map((v) => v.id), [100, 101]);
    expect(model.loading, isFalse);
  });
  test(
    'short search pages keep loading until the repository reports the end',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh(query: 'video');
      repository.calls[0].complete(resources(1, 10));
      await first;
      expect(model.hasMore, isTrue);
      final next = model.loadNext();
      repository.calls[1].complete(resources(11, 3));
      await next;
      expect(model.hasMore, isTrue);
      final end = model.loadNext();
      repository.calls[2].complete([]);
      await end;
      expect(model.hasMore, isFalse);
      expect(model.items, hasLength(13));
    },
  );
  test('failure retains loaded rows and can retry the same page', () async {
    final repository = ControlledResources();
    final model = DiscoverViewModel(repository);
    addTearDown(model.dispose);
    final first = model.refresh();
    repository.calls[0].complete(resources(1, 20));
    await first;
    final next = model.loadNext();
    repository.calls[1].completeError(StateError('offline'));
    await next;
    expect(model.items, hasLength(20));
    expect(model.error, '加载失败，请稍后重试');
    final retry = model.loadNext();
    repository.calls[2].complete(resources(21, 2));
    await retry;
    expect(model.items, hasLength(22));
    expect(model.error, isNull);
    expect(repository.requests.map((r) => r.page), [1, 2, 2]);
    expect(repository.requests.map((r) => r.seed).toSet(), hasLength(1));
  });

  test(
    'recommendations keep their seed across short pages and change it on refresh',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh();
      final seed = repository.requests.single.seed!;
      expect(seed, inInclusiveRange(1, 0x7fffffff));
      repository.calls[0].complete(resources(1, 19));
      await first;
      final next = model.loadNext();
      repository.calls[1].complete(resources(20, 17));
      await next;
      expect(model.items, hasLength(36));
      expect(repository.requests[1].seed, seed);
      final refresh = model.reload();
      expect(repository.requests.last.page, 1);
      expect(repository.requests.last.seed, isNot(seed));
      repository.calls[2].complete(resources(50, 3));
      await refresh;
      expect(model.items.map((r) => r.id), [50, 51, 52]);
    },
  );

  test(
    'categories and search use their own queries without a recommendation seed',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final category = model.refresh(category: 0);
      repository.calls[0].complete(resources(1, 17));
      await category;
      final next = model.loadNext();
      repository.calls[1].complete(resources(18, 15));
      await next;
      expect(repository.requests.take(2).map((r) => r.category), [0, 0]);
      expect(repository.requests.take(2).map((r) => r.page), [1, 2]);
      final search = model.refresh(query: '  video  ', category: 0);
      expect(model.items, isEmpty);
      expect(repository.requests.last.query, 'video');
      expect(repository.requests.last.category, 0);
      expect(repository.requests.every((r) => r.seed == null), isTrue);
      repository.calls[2].complete(resources(100, 2));
      await search;
      final recommended = model.refresh();
      expect(repository.requests.last.seed, isNotNull);
      expect(repository.requests.last.page, 1);
      repository.calls[3].complete(resources(200, 2));
      await recommended;
    },
  );

  test(
    'refresh invalidates an in-flight recommendation page and retries the new seed',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh();
      repository.calls[0].complete(resources(1, 19));
      await first;
      final oldPage = model.loadNext();
      final refresh = model.reload();
      final seed = repository.requests.last.seed;
      repository.calls[2].completeError(StateError('offline'));
      await refresh;
      repository.calls[1].complete(resources(20, 17));
      await oldPage;
      expect(model.items, hasLength(19));
      expect(model.canLoadNextAutomatically, isFalse);
      final retry = model.loadNext();
      expect(repository.requests.last.page, 1);
      expect(repository.requests.last.seed, seed);
      repository.calls[3].complete(resources(100, 3));
      await retry;
      expect(model.items.map((r) => r.id), [100, 101, 102]);
      expect(model.canLoadNextAutomatically, isTrue);
    },
  );
  test('disposing during a query prevents notifications', () async {
    final repository = ControlledResources();
    final model = DiscoverViewModel(repository);
    final pending = model.refresh();
    model.dispose();
    repository.calls[0].complete(resources(1, 1));
    await pending;
  });

  test(
    'changing sort, publish window, or tag filters resets pagination to page 1 and forwards params',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);

      // Start a keyword search and advance to page 2.
      final first = model.refresh(query: 'pony', category: 0);
      repository.calls[0].complete(resources(1, 20));
      await first;
      final page2 = model.loadNext();
      repository.calls[1].complete(resources(21, 5));
      await page2;
      expect(model.items, hasLength(25));
      expect(repository.requests.last.page, 2);

      // Change sort -> must reset to page 1 and call searchAll.
      final sorted = model.setSearchSort(SearchSort.popular);
      expect(model.items, isEmpty);
      expect(repository.searchRequests.last.page, 1);
      expect(repository.searchRequests.last.sort, SearchSort.popular);
      expect(
        repository.searchRequests.last.publishedWithin,
        SearchPublishedWithin.all,
      );
      repository.calls[2].complete(resources(100, 3));
      await sorted;
      expect(model.items.map((r) => r.id), [100, 101, 102]);

      // Advance to page 2 under filtered search, then change publish window -> resets to page 1.
      final sortedPage2 = model.loadNext();
      repository.calls[3].complete(resources(103, 2));
      await sortedPage2;
      expect(repository.searchRequests.last.page, 2);

      final windowed = model.setPublishedWithin(SearchPublishedWithin.week);
      expect(repository.searchRequests.last.page, 1);
      expect(
        repository.searchRequests.last.publishedWithin,
        SearchPublishedWithin.week,
      );
      repository.calls[4].complete(resources(200, 2));
      await windowed;

      // Apply include and exclude tags (deduped, conflict resolved, capped at 10).
      final tagged = model.setTagFilters(
        tags: ['动画', '同人'],
        excludeTags: ['动画', '剧透'],
      );
      expect(model.includeTags, ['动画', '同人']);
      expect(model.excludeTags, ['剧透']);
      expect(repository.searchRequests.last.page, 1);
      expect(repository.searchRequests.last.tags, ['动画', '同人']);
      expect(repository.searchRequests.last.excludeTags, ['剧透']);
      repository.calls[5].complete(resources(300, 1));
      await tagged;

      // Clearing filters resets filter state and restarts at page 1.
      final cleared = model.clearSearchFilters();
      expect(model.hasActiveSearchFilters, isFalse);
      expect(model.searchSort, SearchSort.relevance);
      expect(model.publishedWithin, SearchPublishedWithin.all);
      expect(model.includeTags, isEmpty);
      expect(model.excludeTags, isEmpty);
      expect(repository.requests.last.page, 1);
      expect(repository.requests.last.query, 'pony');
      repository.calls[6].complete(resources(400, 1));
      await cleared;
    },
  );

  test(
    'tag-only search executes searchAll without a keyword and clears cleanly',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);

      final tagSearch = model.setTagFilters(tags: ['插画'], excludeTags: ['条漫']);
      expect(model.hasActiveSearch, isTrue);
      expect(repository.searchRequests.single.query, '');
      expect(repository.searchRequests.single.tags, ['插画']);
      expect(repository.searchRequests.single.excludeTags, ['条漫']);
      expect(repository.searchRequests.single.page, 1);
      repository.calls[0].complete(resources(10, 2));
      await tagSearch;
      expect(model.items.map((r) => r.id), [10, 11]);

      final cleared = model.clearSearchFilters();
      expect(model.hasActiveSearch, isFalse);
      expect(repository.requests.last.page, 1);
      repository.calls[1].complete(resources(20, 1));
      await cleared;
    },
  );

  test(
    'SearchHistory trims/normalizes whitespace, skips blank or overly long queries, deduplicates, caps at 10, and supports remove/clear',
    () {
      final history = SearchHistory();
      expect(history.record('   '), isFalse);
      expect(history.record('a' * 61), isFalse);
      expect(history.isEmpty, isTrue);

      for (var i = 1; i <= 12; i++) {
        expect(history.record('  query   $i  '), isTrue);
      }
      expect(history.entries, hasLength(10));
      expect(history.entries.first, 'query 12');
      expect(history.entries.last, 'query 3');

      // Case-insensitive deduplication promotes existing term to front.
      expect(history.record('QUERY   5'), isTrue);
      expect(history.entries.first, 'QUERY 5');
      expect(history.entries, hasLength(10));
      expect(
        history.entries.where((e) => e.toLowerCase() == 'query 5'),
        hasLength(1),
      );

      // Single removal and clear-all.
      expect(history.remove('query 5'), isTrue);
      expect(history.remove('missing'), isFalse);
      expect(history.entries, hasLength(9));
      expect(history.clear(), isTrue);
      expect(history.clear(), isFalse);
      expect(history.isEmpty, isTrue);
    },
  );

  test(
    'AppSettings persists recent searches across restarts and DiscoverViewModel reflects updates',
    () async {
      final store = MemoryPreferencesStore();
      final firstSettings = AppSettings(store: store);
      addTearDown(firstSettings.dispose);
      final repository = DemoResourceRepository();
      final model = DiscoverViewModel(repository, settings: firstSettings);
      addTearDown(model.dispose);

      model.recordSearchQuery('  小马   动画  ');
      model.recordSearchQuery('同人短片');
      model.recordSearchQuery('小马 动画');
      expect(model.recentSearches, ['小马 动画', '同人短片']);

      model.removeRecentSearch('同人短片');
      expect(model.recentSearches, ['小马 动画']);

      // Restore into a fresh AppSettings instance using the same store.
      final restoredSettings = AppSettings(store: store);
      addTearDown(restoredSettings.dispose);
      await restoredSettings.restore();
      expect(restoredSettings.recentSearches, ['小马 动画']);

      restoredSettings.clearRecentSearches();
      final afterClear = AppSettings(store: store);
      addTearDown(afterClear.dispose);
      await afterClear.restore();
      expect(afterClear.recentSearches, isEmpty);
    },
  );

  test(
    'DiscoverViewModel loads trending terms on search mode, degrades gracefully on error, and refreshes safely on session change',
    () async {
      var failTrending = true;
      var callCount = 0;
      final repository = _TrendingTestRepository((limit) async {
        callCount++;
        if (failTrending) {
          throw StateError('trending unavailable');
        }
        return [
          TrendingSearchTerm(
            term: callCount <= 2 ? '公开热词' : '登录后热词',
            tagId: '$callCount',
            count: 10,
            score: 5.0,
          ),
        ];
      });
      final session = Session(_StubAccountRepository(), MemoryTokenStore());
      addTearDown(session.dispose);
      final model = DiscoverViewModel(repository, session: session);
      addTearDown(model.dispose);

      // Failure degrades gracefully to empty trending list without throwing.
      await model.loadTrendingTerms();
      expect(model.trendingTerms, isEmpty);
      expect(model.trendingLoading, isFalse);

      // Subsequent open retries because failed load was not cached.
      failTrending = false;
      model.setSearchMode(true);
      await Future<void>.delayed(Duration.zero);
      expect(model.trendingTerms.map((t) => t.term), ['公开热词']);

      // Session change invalidates previous trending terms and refreshes while in search mode.
      await session.authorize();
      await Future<void>.delayed(Duration.zero);
      expect(model.trendingTerms.map((t) => t.term), ['登录后热词']);
    },
  );

  test(
    'setCategorySort reloads page 1 with the selected sort and preserves or resets appropriately',
    () async {
      final repository = _CategorySortTestRepository();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);

      // Home feed ignores setCategorySort.
      await model.setCategorySort(CategoryFeedSort.trending);
      expect(model.categorySort, CategoryFeedSort.latest);
      expect(repository.categoryCalls, isEmpty);

      // Load category page 1 & page 2 with default 'latest'.
      await model.refresh(category: ResourceKind.video.index);
      await model.loadNext();
      expect(model.categorySort, CategoryFeedSort.latest);
      expect(repository.categoryCalls, [
        (
          page: 1,
          category: ResourceKind.video.index,
          taxonomyKey: null,
          sort: 'latest',
        ),
        (
          page: 2,
          category: ResourceKind.video.index,
          taxonomyKey: null,
          sort: 'latest',
        ),
      ]);

      // Switch to 'trending' -> reloads page 1 and discards old items.
      await model.setCategorySort(CategoryFeedSort.trending);
      expect(model.categorySort, CategoryFeedSort.trending);
      expect(repository.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: null,
        sort: 'trending',
      ));

      // Re-selecting the same sort is a no-op.
      final countBefore = repository.categoryCalls.length;
      await model.setCategorySort(CategoryFeedSort.trending);
      expect(repository.categoryCalls.length, countBefore);

      // Selecting a taxonomy preserves the active category sort.
      await model.selectTaxonomy('pmv');
      expect(model.categorySort, CategoryFeedSort.trending);
      expect(repository.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'trending',
      ));

      // Reloading the same category preserves the active sort and taxonomy.
      await model.reload();
      expect(model.categorySort, CategoryFeedSort.trending);
      expect(repository.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'trending',
      ));

      // Switch to 'recommended'.
      await model.setCategorySort(CategoryFeedSort.recommended);
      expect(model.categorySort, CategoryFeedSort.recommended);
      expect(repository.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'recommended',
      ));

      // Switching to another category resets sort to 'latest'.
      await model.refresh(category: ResourceKind.music.index);
      expect(model.categorySort, CategoryFeedSort.latest);
      expect(repository.categoryCalls.last, (
        page: 1,
        category: ResourceKind.music.index,
        taxonomyKey: null,
        sort: 'latest',
      ));
    },
  );

  test(
    'setSearchQuery syncs query without fetching resources and forces discard on next refresh',
    () async {
      final repository = ControlledResources();
      final community = _RecordingCommunityRepository();
      final profiles = _RecordingProfileRepository();
      final model = DiscoverViewModel(
        repository,
        community: community,
        profiles: profiles,
      );
      addTearDown(model.dispose);

      // Seed initial resource search in All Works scope.
      final initial = model.refresh(query: 'alpha', searchAllCategories: true);
      expect(repository.calls, hasLength(1));
      repository.calls[0].complete(resources(1, 3));
      await initial;
      expect(model.items.map((r) => r.id), [1, 2, 3]);

      var rootNotifications = 0;
      var contentSwitchNotifications = 0;
      model.addListener(() => rootNotifications++);
      model.contentSwitchListenable.addListener(
        () => contentSwitchNotifications++,
      );

      // Sync query for Topics/Users without firing any resource request.
      model.setSearchQuery('  beta  ');
      expect(model.query, 'beta');
      expect(rootNotifications, 0);
      expect(contentSwitchNotifications, 1);
      expect(repository.calls, hasLength(1));
      expect(repository.requests, hasLength(1));
      expect(repository.searchRequests, isEmpty);

      await model.topicResults.refresh(discard: true);
      await model.userResults.refresh(discard: true);
      expect(community.topicQueries, ['beta']);
      expect(profiles.userQueries, ['beta']);
      expect(repository.calls, hasLength(1));

      // Returning to All Works with the same query must discard stale rows
      // immediately while loading the new page.
      final refreshed = model.refresh(query: 'beta', searchAllCategories: true);
      expect(model.items, isEmpty);
      expect(repository.calls, hasLength(2));
      expect(repository.requests.last.query, 'beta');
      expect(repository.requests.last.category, isNull);
      repository.calls[1].complete(resources(100, 2));
      await refreshed;
      expect(model.items.map((r) => r.id), [100, 101]);

      // Blank input normalizes to null without triggering a resource fetch.
      model.setSearchQuery('   ');
      expect(model.query, isNull);
      expect(repository.calls, hasLength(2));
    },
  );

  test(
    'non-feed mutations emit zero root notifications and fire their scoped listenables',
    () async {
      final repository = _ScopedMetaTestRepository();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);

      var rootCount = 0;
      var sectionsCount = 0;
      var taxonomyCount = 0;
      var historyTrendingCount = 0;
      var searchMetaCount = 0;
      var searchFiltersCount = 0;
      var contentSwitchCount = 0;

      model.addListener(() => rootCount++);
      model.sectionsListenable.addListener(() => sectionsCount++);
      model.taxonomyListenable.addListener(() => taxonomyCount++);
      model.searchHistoryTrendingListenable.addListener(
        () => historyTrendingCount++,
      );
      model.searchMetaListenable.addListener(() => searchMetaCount++);
      model.searchFiltersListenable.addListener(() => searchFiltersCount++);
      model.contentSwitchListenable.addListener(() => contentSwitchCount++);

      await model.loadSections();
      expect(rootCount, 0);
      expect(sectionsCount, 1);

      await model.ensureTaxonomyLoaded();
      expect(rootCount, 0);
      expect(taxonomyCount, 1);
      expect(contentSwitchCount, 1);

      await model.loadTrendingTerms();
      expect(rootCount, 0);
      expect(historyTrendingCount, 2);

      await model.updateSearchMeta('demo');
      expect(rootCount, 0);
      expect(searchMetaCount, 1);
      expect(model.suggestions, isNotEmpty);

      model.clearSearchMeta();
      expect(rootCount, 0);
      expect(searchMetaCount, 2);
      expect(model.suggestions, isEmpty);

      model.recordSearchQuery('flutter');
      model.removeRecentSearch('flutter');
      model.recordSearchQuery('dart');
      model.clearRecentSearches();
      expect(rootCount, 0);
      expect(historyTrendingCount, 6);

      await model.setSearchSort(SearchSort.popular);
      await model.setPublishedWithin(SearchPublishedWithin.week);
      await model.clearSearchFilters();
      expect(rootCount, 0);
      expect(searchFiltersCount, 3);
      expect(contentSwitchCount, 4);

      // Verify AppSettings-backed recent-search changes also stay off root.
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      final settingsModel = DiscoverViewModel(repository, settings: settings);
      addTearDown(settingsModel.dispose);
      var settingsRootCount = 0;
      var settingsHistoryCount = 0;
      settingsModel.addListener(() => settingsRootCount++);
      settingsModel.searchHistoryTrendingListenable.addListener(
        () => settingsHistoryCount++,
      );

      settingsModel.recordSearchQuery('pony');
      settingsModel.removeRecentSearch('pony');
      settingsModel.recordSearchQuery('music');
      settingsModel.clearRecentSearches();
      expect(settingsRootCount, 0);
      expect(settingsHistoryCount, 4);
    },
  );

  test(
    'activeTaxonomyTerms returns identical cached unmodifiable list per category',
    () async {
      final repository = _ScopedMetaTestRepository();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);

      await model.ensureTaxonomyLoaded();

      await model.refresh(category: ResourceKind.video.index);
      final videoFirst = model.activeTaxonomyTerms;
      final videoSecond = model.activeTaxonomyTerms;
      expect(videoFirst, hasLength(2));
      expect(identical(videoFirst, videoSecond), isTrue);
      expect(
        () => videoFirst.add(
          const TaxonomyTerm(
            id: 99,
            kind: ResourceKind.video,
            key: 'extra',
            nameZh: '额外',
          ),
        ),
        throwsUnsupportedError,
      );

      await model.refresh(category: ResourceKind.music.index);
      final musicFirst = model.activeTaxonomyTerms;
      final musicSecond = model.activeTaxonomyTerms;
      expect(musicFirst, hasLength(1));
      expect(identical(musicFirst, musicSecond), isTrue);
      expect(identical(videoFirst, musicFirst), isFalse);

      // Category without terms returns the empty constant list without allocating.
      await model.refresh(category: ResourceKind.game.index);
      final gameFirst = model.activeTaxonomyTerms;
      final gameSecond = model.activeTaxonomyTerms;
      expect(gameFirst, isEmpty);
      expect(identical(gameFirst, gameSecond), isTrue);
    },
  );
}

class _ScopedMetaTestRepository extends DemoResourceRepository {
  @override
  Future<List<TaxonomyTerm>> taxonomyTerms({ResourceKind? kind}) async {
    const terms = [
      TaxonomyTerm(id: 1, kind: ResourceKind.video, key: 'pmv', nameZh: 'PMV'),
      TaxonomyTerm(
        id: 2,
        kind: ResourceKind.video,
        key: 'animation',
        nameZh: '动画',
      ),
      TaxonomyTerm(id: 3, kind: ResourceKind.music, key: 'ost', nameZh: '原声'),
    ];
    if (kind == null) return terms;
    return terms.where((t) => t.kind == kind).toList(growable: false);
  }

  @override
  Future<List<String>> searchSuggestions(String keyword) async => [
    '$keyword-1',
    '$keyword-2',
  ];

  @override
  Future<SearchOverview> searchOverview(String keyword) async =>
      const SearchOverview(videoCount: 3, topicCount: 1);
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

class _CategorySortTestRepository extends DemoResourceRepository {
  final categoryCalls =
      <({int page, int category, String? taxonomyKey, String sort})>[];

  @override
  Future<PageSlice<Resource>> categoryFeed(
    int page, {
    required int category,
    String? taxonomyKey,
    String sort = 'latest',
  }) async {
    categoryCalls.add((
      page: page,
      category: category,
      taxonomyKey: taxonomyKey,
      sort: sort,
    ));
    return PageSlice(resources(page * 10, 2), page < 2);
  }
}

class _TrendingTestRepository extends DemoResourceRepository {
  _TrendingTestRepository(this._onTrending);

  final Future<List<TrendingSearchTerm>> Function(int limit) _onTrending;

  @override
  Future<List<TrendingSearchTerm>> trendingSearchTerms({int limit = 10}) =>
      _onTrending(limit);
}

class _StubAccountRepository extends DemoAccountRepository {
  @override
  Future<AuthenticatedUser> authorize({
    AuthMode authMode = AuthMode.login,
  }) async =>
      const AuthenticatedUser(UserProfile(1, 'Tester', '', '', ''), 'token-1');
}
