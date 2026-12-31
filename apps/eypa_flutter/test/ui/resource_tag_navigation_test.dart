import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _RecordingTagSearchRepository extends DemoResourceRepository {
  final searchCalls =
      <
        ({
          int page,
          String query,
          int? category,
          List<String> tags,
          List<String> excludeTags,
        })
      >[];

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
    'tapping a tag chip on ResourceDetailScreen navigates to Discover with that tag filter active',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingTagSearchRepository();
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      String? copiedText;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = call.arguments['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      // Open the first demo resource, which has tags ['动画', '同人短片'].
      await tester.tap(find.text('小马驹和朋友：梦游之行'));
      await tester.pumpAndSettle();
      expect(find.byType(ResourceDetailScreen), findsOneWidget);

      final tagChip = find.text('#同人短片');
      await tester.ensureVisible(tagChip);
      await tester.tap(tagChip);
      await tester.pumpAndSettle();

      // Navigated to a DiscoverScreen in search mode with the include-tag chip active.
      expect(find.byType(DiscoverScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discover-active-tags-bar')),
        findsOneWidget,
      );
      expect(find.widgetWithText(InputChip, '+同人短片'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discover-search-filter-bar')),
        findsOneWidget,
      );
      expect(repo.searchCalls, isNotEmpty);
      expect(repo.searchCalls.last.tags, ['同人短片']);
      expect(repo.searchCalls.last.category, isNull);
      expect(copiedText, isNull);

      // Back button returns directly to ResourceDetailScreen.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(ResourceDetailScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long-pressing a tag chip on ResourceDetailScreen copies the tag text and shows feedback without navigating',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingTagSearchRepository();
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      String? copiedText;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = call.arguments['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('小马驹和朋友：梦游之行'));
      await tester.pumpAndSettle();
      expect(find.byType(ResourceDetailScreen), findsOneWidget);

      final tagChip = find.text('#同人短片');
      await tester.ensureVisible(tagChip);
      await tester.longPress(tagChip);
      await tester.pumpAndSettle();

      expect(copiedText, '同人短片');
      expect(find.text('已复制标签 #同人短片'), findsOneWidget);
      expect(find.byType(ResourceDetailScreen), findsOneWidget);
      expect(repo.searchCalls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiscoverScreen initialTag activates search mode with include-tag chip immediately and ignores blank values',
    (tester) async {
      _setViewport(tester, const Size(420, 860));
      final repo = _RecordingTagSearchRepository();
      final model = DiscoverViewModel(repo);
      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              initialTag: ' 动画 ',
              openResource: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(model.includeTags, ['动画']);
      expect(
        find.byKey(const ValueKey('discover-active-tags-bar')),
        findsOneWidget,
      );
      expect(find.widgetWithText(InputChip, '+动画'), findsOneWidget);
      expect(repo.searchCalls, isNotEmpty);
      expect(repo.searchCalls.last.tags, ['动画']);

      // Blank initialTag stays in browse mode.
      final blankRepo = _RecordingTagSearchRepository();
      final blankModel = DiscoverViewModel(blankRepo);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: blankModel,
              images: deps.images,
              initialTag: '   ',
              openResource: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(blankModel.includeTags, isEmpty);
      expect(
        find.byKey(const ValueKey('discover-active-tags-bar')),
        findsNothing,
      );
      expect(blankRepo.searchCalls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
