import 'package:eypa/app/app_settings.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _TrackingTrendingRepository extends DemoResourceRepository {
  _TrackingTrendingRepository({this.throwOnTrending = false});

  static const _defaultTrending = [
    TrendingSearchTerm(term: '动画', tagId: '101', count: 15, score: 9.5),
    TrendingSearchTerm(term: '音乐', tagId: '102', count: 11, score: 7.2),
  ];

  final bool throwOnTrending;
  final recordedQueries = <String>[];
  int trendingCalls = 0;

  @override
  Future<List<TrendingSearchTerm>> trendingSearchTerms({int limit = 10}) async {
    trendingCalls++;
    if (throwOnTrending) {
      throw StateError('network error');
    }
    return _defaultTrending.take(limit.clamp(1, 10)).toList(growable: false);
  }

  @override
  Future<PageSlice<Resource>> page(int page, {String? query, int? category}) {
    if (query != null && query.trim().isNotEmpty) {
      recordedQueries.add(query.trim());
    }
    return super.page(page, query: query, category: category);
  }
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'DiscoverScreen renders recent and trending chips in empty search mode, executes search on tap, and supports delete/clear-all',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final store = MemoryPreferencesStore();
      final settings = AppSettings(store: store);
      addTearDown(settings.dispose);
      settings.recordRecentSearch('雪花莲');
      settings.recordRecentSearch('小马驹');

      final repo = _TrackingTrendingRepository();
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

      expect(repo.trendingCalls, 1);
      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-trending-searches')),
        findsOneWidget,
      );
      expect(find.widgetWithText(InputChip, '小马驹'), findsOneWidget);
      expect(find.widgetWithText(InputChip, '雪花莲'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '动画'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '音乐'), findsOneWidget);

      // Tapping a trending chip populates the search field, saves it to recent history,
      // hides empty-state chips, and executes the search immediately.
      await tester.tap(find.widgetWithText(ActionChip, '动画'));
      await tester.pumpAndSettle();

      expect(repo.recordedQueries, ['动画']);
      expect(settings.recentSearches.first, '动画');
      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('discover-trending-searches')),
        findsNothing,
      );

      // Clearing search input reveals updated recent searches with '动画' promoted to front.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsOneWidget,
      );
      expect(find.widgetWithText(InputChip, '动画'), findsOneWidget);

      // Delete a single recent chip ('动画').
      final animChip = find.widgetWithText(InputChip, '动画');
      final deleteButton = find.descendant(
        of: animChip,
        matching: find.byTooltip('删除搜索记录'),
      );
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();

      expect(settings.recentSearches, ['小马驹', '雪花莲']);
      expect(find.widgetWithText(InputChip, '动画'), findsNothing);

      // Tapping a recent chip executes the search immediately.
      await tester.tap(find.widgetWithText(InputChip, '雪花莲'));
      await tester.pumpAndSettle();
      expect(repo.recordedQueries.last, '雪花莲');
      expect(settings.recentSearches, ['雪花莲', '小马驹']);

      // Clear input and clear all recent searches.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('discover-clear-recent-searches')),
      );
      await tester.pumpAndSettle();

      expect(settings.recentSearches, isEmpty);
      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('discover-trending-searches')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiscoverScreen degrades gracefully to local recent history only when trending endpoint fails',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      settings.recordRecentSearch('本地历史');

      final repo = _TrackingTrendingRepository(throwOnTrending: true);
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

      expect(
        find.byKey(const ValueKey('discover-recent-searches')),
        findsOneWidget,
      );
      expect(find.widgetWithText(InputChip, '本地历史'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discover-trending-searches')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
