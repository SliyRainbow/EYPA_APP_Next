import 'package:eypa/core/paging/paged_list_view_model.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/features/resources/resource_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

List<Resource> resources(int start, int count) => List.generate(
  count,
  (i) => Resource(
    id: start + i,
    title: '作品 ${start + i}',
    cover: '',
    author: '作者',
    authorId: 1,
    avatar: '',
    kind: ResourceKind.article,
  ),
);

class BrowseResources extends DemoResourceRepository {
  @override
  Future<PageSlice<Resource>> page(
    int page, {
    String? query,
    int? category,
  }) async => PageSlice(
    resources(
      query != null
          ? 200
          : category != null
          ? 100
          : 1,
      30,
    ),
    false,
  );
  @override
  Future<List<ContentSection>> sections() async => const [
    ContentSection(null, '推荐'),
    ContentSection(0, '视频'),
  ];
}

void phoneSize(WidgetTester tester, {Size size = const Size(360, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'short pages fill the viewport and scrolling continues to the actual end',
    (tester) async {
      phoneSize(tester);
      final calls = <int>[];
      final model = PagedListViewModel<Resource>((page) async {
        calls.add(page);
        final items = switch (page) {
          1 => resources(1, 2),
          2 => resources(3, 20),
          3 => resources(23, 3),
          _ => <Resource>[],
        };
        return PageSlice(items, items.isNotEmpty);
      }, (item) => item.id);
      final deps = testDependencies();
      addTearDown(model.dispose);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResourceFeed(
              model: model,
              images: deps.images,
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, [1, 2]);
      expect(model.items, hasLength(22));
      expect(find.text('已显示全部内容'), findsNothing);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(calls, [1, 2, 3, 4]);
      expect(model.items, hasLength(25));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('已显示全部内容'), findsOneWidget);
      expect(calls, hasLength(4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed automatic page preserves content and waits for an explicit retry',
    (tester) async {
      phoneSize(tester);
      final calls = <int>[];
      var fail = true;
      final model = PagedListViewModel<Resource>((page) async {
        calls.add(page);
        if (page == 2 && fail) throw StateError('加载失败');
        return PageSlice(resources(page == 1 ? 1 : 3, 2), page == 1);
      }, (item) => item.id);
      final deps = testDependencies();
      addTearDown(model.dispose);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResourceFeed(
              model: model,
              images: deps.images,
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, [1, 2]);
      expect(model.items, hasLength(2));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(calls, [1, 2]);
      fail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(calls, [1, 2, 2]);
      expect(model.items, hasLength(4));
      expect(model.error, isNull);
    },
  );

  testWidgets('repeated pages cannot create an automatic request loop', (
    tester,
  ) async {
    phoneSize(tester);
    final calls = <int>[];
    final model = PagedListViewModel<Resource>((page) async {
      calls.add(page);
      return PageSlice(resources(page < 4 ? 1 : 3, 2), page < 4);
    }, (item) => item.id);
    final deps = testDependencies();
    addTearDown(model.dispose);
    addTearDown(deps.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResourceFeed(model: model, images: deps.images, onOpen: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, [1, 2, 3]);
    expect(model.items, hasLength(2));
    expect(find.text('已显示全部内容'), findsNothing);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(calls, [1, 2, 3, 4]);
    expect(model.items, hasLength(4));
  });

  testWidgets(
    'resizing a sparse feed triggers another page without a scroll gesture',
    (tester) async {
      phoneSize(tester, size: const Size(360, 450));
      final calls = <int>[];
      final model = PagedListViewModel<Resource>((page) async {
        calls.add(page);
        return PageSlice(resources(page == 1 ? 1 : 21, 20), page == 1);
      }, (item) => item.id);
      final deps = testDependencies();
      addTearDown(model.dispose);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResourceFeed(
              model: model,
              images: deps.images,
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, [1]);
      tester.view.physicalSize = const Size(900, 1400);
      await tester.pumpAndSettle();
      expect(calls, [1, 2]);
      expect(model.items, hasLength(40));
    },
  );

  testWidgets(
    'changing a discover category or search starts the new list at the top',
    (tester) async {
      phoneSize(tester);
      final model = DiscoverViewModel(BrowseResources());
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
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(900);
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      await tester.tap(find.widgetWithText(Tab, '视频'));
      await tester.pumpAndSettle();
      expect(model.category, 0);
      expect(scroll.offset, 0);
      expect(find.text('作品 100'), findsOneWidget);
      scroll.jumpTo(900);
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '新查询');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(find.text('作品 200'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
