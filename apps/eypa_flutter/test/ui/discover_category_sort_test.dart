import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _RecordingCategorySortRepository extends DemoResourceRepository {
  _RecordingCategorySortRepository({this.terms = const []});

  final List<TaxonomyTerm> terms;
  final categoryCalls =
      <({int page, int category, String? taxonomyKey, String sort})>[];

  @override
  Future<List<TaxonomyTerm>> taxonomyTerms({ResourceKind? kind}) async {
    if (kind == null) return terms;
    return terms.where((t) => t.kind == kind).toList(growable: false);
  }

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
    return PageSlice([
      Resource(
        id: category * 100 + page,
        title: '$sort-${taxonomyKey ?? 'all'}-p$page',
        cover: '',
        author: 'Creator',
        authorId: 1,
        avatar: '',
        kind: ResourceKind.values[category],
      ),
    ], false);
  }
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'DiscoverScreen shows category sort switcher alongside taxonomy chips and reloads on selection',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingCategorySortRepository(
        terms: const [
          TaxonomyTerm(
            id: 1,
            kind: ResourceKind.video,
            key: 'pmv',
            nameZh: 'PMV',
          ),
          TaxonomyTerm(
            id: 2,
            kind: ResourceKind.video,
            key: 'animation',
            nameZh: '动画',
          ),
        ],
      );
      final model = DiscoverViewModel(repo);
      addTearDown(model.dispose);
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

      // Home feed does not render the category sort switcher.
      expect(
        find.byKey(const ValueKey('discover-category-sort-bar')),
        findsNothing,
      );

      // Switch to Video category feed.
      await model.refresh(category: ResourceKind.video.index);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('discover-category-sort-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-category-sort-latest')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-category-sort-trending')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('discover-category-sort-recommended')),
        findsOneWidget,
      );
      expect(find.widgetWithText(ChoiceChip, '全部'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'PMV'), findsOneWidget);
      expect(repo.categoryCalls.last.sort, 'latest');

      // Tap 热门 (trending).
      await tester.tap(
        find.byKey(const ValueKey('discover-category-sort-trending')),
      );
      await tester.pumpAndSettle();

      expect(model.categorySort, CategoryFeedSort.trending);
      expect(repo.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: null,
        sort: 'trending',
      ));
      expect(find.text('trending-all-p1'), findsOneWidget);

      // Select taxonomy PMV while keeping trending sort.
      await tester.tap(find.widgetWithText(ChoiceChip, 'PMV'));
      await tester.pumpAndSettle();
      expect(repo.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'trending',
      ));

      // Tap 推荐 (recommended).
      await tester.tap(
        find.byKey(const ValueKey('discover-category-sort-recommended')),
      );
      await tester.pumpAndSettle();
      expect(model.categorySort, CategoryFeedSort.recommended);
      expect(repo.categoryCalls.last, (
        page: 1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'recommended',
      ));
      expect(find.text('recommended-pmv-p1'), findsOneWidget);
    },
  );

  testWidgets(
    'DiscoverScreen still renders category sort switcher when category has no taxonomy terms',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingCategorySortRepository();
      final model = DiscoverViewModel(repo);
      addTearDown(model.dispose);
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
      await model.refresh(category: ResourceKind.music.index);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('discover-category-sort-bar')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('discover-category-sort-trending')),
      );
      await tester.pumpAndSettle();

      expect(repo.categoryCalls.last, (
        page: 1,
        category: ResourceKind.music.index,
        taxonomyKey: null,
        sort: 'trending',
      ));
    },
  );
}
