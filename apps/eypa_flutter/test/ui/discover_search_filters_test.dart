import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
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
