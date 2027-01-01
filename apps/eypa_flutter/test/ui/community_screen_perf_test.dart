import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/shimmer_skeleton.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/community/community_screen.dart';
import 'package:eypa/features/community/community_view_model.dart';

import '../support/ui_dependencies.dart';

void main() {
  test(
    'CommunityViewModel memoizes pinned/regular partitions and plain excerpts',
    () async {
      final repo = _PerfCommunityRepository(
        pages: {
          1: PageSlice<CommunityPost>(const [
            CommunityPost(
              id: 1,
              title: '置顶公告',
              author: '管理员',
              avatar: '',
              body: '<p>置顶公告</p>',
              plate: '公告',
              date: '今天',
              isSticky: true,
            ),
            CommunityPost(
              id: 2,
              title: '讨论帖',
              author: '暮光闪闪',
              avatar: '',
              body:
                  '<p>Hello&nbsp;[b]Equestria[/b] &amp; &lt;Friends&gt; &quot;2027&quot; &#39;ok&#39;</p>',
              plate: '综合',
              date: '今天',
            ),
          ], false),
        },
      );
      final model = CommunityViewModel(repo);
      addTearDown(model.dispose);

      await model.loadNext();
      final pinned1 = model.pinnedItems;
      final regular1 = model.regularItems;
      final initialPartitions = model.partitionComputeCount;

      expect(pinned1.map((p) => p.id), [1]);
      expect(regular1.map((p) => p.id), [2]);
      expect(initialPartitions, 1);

      // Repeated reads return the exact same cached lists without re-partitioning.
      expect(identical(model.pinnedItems, pinned1), isTrue);
      expect(identical(model.regularItems, regular1), isTrue);
      expect(model.partitionComputeCount, initialPartitions);

      // Non-item metadata updates do not invalidate cached partitions.
      await model.initializeCommunity();
      expect(identical(model.pinnedItems, pinned1), isTrue);
      expect(identical(model.regularItems, regular1), isTrue);
      expect(model.partitionComputeCount, initialPartitions);

      // Excerpt parsing strips HTML/BBCode/entities and caches per post.
      final sticky = pinned1.single;
      final regular = regular1.single;
      expect(model.plainExcerptFor(sticky), '');
      expect(
        model.plainExcerptFor(regular),
        'Hello Equestria & <Friends> "2027" \'ok\'',
      );
      expect(model.excerptParseCount, 2);

      // Subsequent lookups hit the O(1) cache with zero regex work.
      expect(model.plainExcerptFor(sticky), '');
      expect(
        model.plainExcerptFor(regular),
        'Hello Equestria & <Friends> "2027" \'ok\'',
      );
      expect(model.excerptParseCount, 2);

      // Updating a post's body invalidates its cached excerpt cleanly.
      const editedRegular = CommunityPost(
        id: 2,
        title: '讨论帖',
        author: '暮光闪闪',
        avatar: '',
        body: '<p>Updated&nbsp;body</p>',
        plate: '综合',
        date: '今天',
      );
      model.replaceItem(editedRegular);
      expect(model.partitionComputeCount, initialPartitions);
      expect(identical(model.regularItems, regular1), isFalse);
      expect(model.partitionComputeCount, initialPartitions + 1);
      expect(model.plainExcerptFor(editedRegular), 'Updated body');
      expect(model.excerptParseCount, 3);
    },
  );

  testWidgets(
    'CommunityScreen mounts a single hoisted ShimmerSweep during loading',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);

      final firstPage = Completer<PageSlice<CommunityPost>>();
      final repo = _PerfCommunityRepository(pendingFirstPage: firstPage);
      final vm = CommunityViewModel(repo, session: deps.session);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CommunityScreen(model: vm, images: deps.images, onOpen: (_) {}),
        ),
      );
      await tester.pump();

      expect(find.byType(ShimmerSweep), findsOneWidget);
      expect(find.byType(ForumPostSkeleton), findsNWidgets(4));

      firstPage.complete(PageSlice<CommunityPost>(const [], false));
      await tester.pumpAndSettle();
      expect(find.byType(ShimmerSweep), findsNothing);
    },
  );

  testWidgets(
    'CommunityScreen scopes rebuilds outside DefaultTabController/Scaffold and caches excerpts across rebuilds',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);

      final firstPage = Completer<PageSlice<CommunityPost>>();
      final boardsCompleter = Completer<List<ForumBoard>>();
      final highlightsCompleter = Completer<List<ForumHighlight>>();

      final posts = [
        for (var i = 1; i <= 12; i++)
          CommunityPost(
            id: i,
            title: '主题标题 $i',
            author: '作者 $i',
            avatar: '',
            body: '<p>这是第 $i 条帖子的&nbsp;[b]摘要正文[/b] &amp; 说明</p>',
            plate: '综合区',
            date: '刚刚',
            isSticky: i <= 2,
          ),
      ];

      final repo = _PerfCommunityRepository(
        pendingFirstPage: firstPage,
        pendingBoards: boardsCompleter,
        pendingHighlights: highlightsCompleter,
        pages: {1: PageSlice<CommunityPost>(posts, false)},
      );
      final vm = CommunityViewModel(repo, session: deps.session);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CommunityScreen(
            model: vm,
            images: deps.images,
            onOpen: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pump();

      final initialTabController = tester.widget<DefaultTabController>(
        find.byType(DefaultTabController),
      );
      final initialScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      final initialAppBar = tester.widget<AppBar>(find.byType(AppBar));
      final initialTabBar = tester.widget<TabBar>(find.byType(TabBar));

      // 1. Complete first page load -> shell widgets stay identical.
      firstPage.complete(PageSlice<CommunityPost>(posts, false));
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.widget<DefaultTabController>(
            find.byType(DefaultTabController),
          ),
          initialTabController,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          initialScaffold,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<AppBar>(find.byType(AppBar)), initialAppBar),
        isTrue,
      );
      expect(
        identical(tester.widget<TabBar>(find.byType(TabBar)), initialTabBar),
        isTrue,
      );
      expect(find.text('这是第 3 条帖子的 摘要正文 & 说明'), findsOneWidget);

      final parsesAfterFirstRender = vm.excerptParseCount;
      final partitionsAfterFirstRender = vm.partitionComputeCount;
      expect(parsesAfterFirstRender, greaterThan(0));

      // 2. Complete boards and highlights -> board bar updates, shell stays
      //    identical, and visible cards reuse cached excerpts & partitions.
      boardsCompleter.complete(const [
        ForumBoard(id: 10, slug: 'general', name: '综合讨论', topicCount: 42),
      ]);
      highlightsCompleter.complete(const [
        ForumHighlight(topicId: 99, title: '社区精选推荐', boardName: '精选'),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('综合讨论'), findsOneWidget);
      expect(find.text('社区精选推荐'), findsOneWidget);
      expect(
        identical(
          tester.widget<DefaultTabController>(
            find.byType(DefaultTabController),
          ),
          initialTabController,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          initialScaffold,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<AppBar>(find.byType(AppBar)), initialAppBar),
        isTrue,
      );
      expect(
        identical(tester.widget<TabBar>(find.byType(TabBar)), initialTabBar),
        isTrue,
      );
      expect(vm.partitionComputeCount, partitionsAfterFirstRender);
      expect(vm.excerptParseCount, parsesAfterFirstRender);

      // 3. Switch to 热门 feed -> AppBar sort menu hides without rebuilding
      //    DefaultTabController, Scaffold, AppBar, or TabBar.
      expect(find.byType(PopupMenuButton<CommunitySort>), findsOneWidget);
      await tester.tap(find.text('热门'));
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuButton<CommunitySort>), findsNothing);
      expect(
        identical(
          tester.widget<DefaultTabController>(
            find.byType(DefaultTabController),
          ),
          initialTabController,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          initialScaffold,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<AppBar>(find.byType(AppBar)), initialAppBar),
        isTrue,
      );
      expect(
        identical(tester.widget<TabBar>(find.byType(TabBar)), initialTabBar),
        isTrue,
      );

      // 4. Switch back to 最新 and scroll down & back up -> already-parsed
      //    posts are not reparsed when scrolled back into view.
      await tester.tap(find.text('最新'));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuButton<CommunitySort>), findsOneWidget);

      final scrollView = find.byType(CustomScrollView);
      await tester.drag(scrollView, const Offset(0, -1200));
      await tester.pumpAndSettle();
      final parsesAfterScrollDown = vm.excerptParseCount;

      await tester.drag(scrollView, const Offset(0, 1200));
      await tester.pumpAndSettle();
      expect(vm.excerptParseCount, parsesAfterScrollDown);
      expect(tester.takeException(), isNull);
    },
  );
}

class _PerfCommunityRepository extends DemoCommunityRepository {
  _PerfCommunityRepository({
    this.pendingFirstPage,
    this.pendingBoards,
    this.pendingHighlights,
    this.pages = const {},
  });

  final Completer<PageSlice<CommunityPost>>? pendingFirstPage;
  final Completer<List<ForumBoard>>? pendingBoards;
  final Completer<List<ForumHighlight>>? pendingHighlights;
  final Map<int, PageSlice<CommunityPost>> pages;
  bool _usedPendingFirstPage = false;

  @override
  Future<PageSlice<CommunityPost>> page(
    int page, {
    CommunityFeed feed = CommunityFeed.latest,
    CommunitySort? sort,
    String? boardSlug,
    int? subjectId,
  }) {
    if (page == 1 && pendingFirstPage != null && !_usedPendingFirstPage) {
      _usedPendingFirstPage = true;
      return pendingFirstPage!.future;
    }
    return Future.value(
      pages[page] ?? PageSlice<CommunityPost>(const [], false),
    );
  }

  @override
  Future<List<ForumBoard>> boards() => pendingBoards != null
      ? pendingBoards!.future
      : Future.value(const [
          ForumBoard(id: 1, slug: 'general', name: '综合讨论', topicCount: 10),
        ]);

  @override
  Future<List<ForumHighlight>> highlights() => pendingHighlights != null
      ? pendingHighlights!.future
      : Future.value(const <ForumHighlight>[]);

  @override
  Future<List<ForumSubject>> subjects({String query = ''}) =>
      Future.value(const <ForumSubject>[]);
}
