import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/components/paged_list.dart';
import 'package:eypa/design_system/components/state_panel.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/collections/collections_screen.dart';
import 'package:eypa/features/collections/collections_view_model.dart';
import 'package:eypa/features/resources/resource_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/ui_dependencies.dart';

void main() {
  testWidgets(
    'folder loading and folder mutations do not rebuild Scaffold, TabBar, TabBarView, or ResourceFeed',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(
        repo,
        deps.session,
        community: deps.community,
        commerce: deps.commerce,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            openTopic: (_) {},
            openProduct: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
      final tabBarBefore = tester.widget<TabBar>(find.byType(TabBar));
      final tabBarViewBefore = tester.widget<TabBarView>(
        find.byType(TabBarView),
      );
      final feedBefore = tester.widget<ResourceFeed>(find.byType(ResourceFeed));

      // Reloading folders must not rebuild Scaffold, TabBar, TabBarView, or ResourceFeed.
      await vm.loadFolders();
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<TabBar>(find.byType(TabBar)), tabBarBefore),
        isTrue,
      );
      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<ResourceFeed>(find.byType(ResourceFeed)),
          feedBefore,
        ),
        isTrue,
      );

      // Creating, updating, and deleting a non-selected folder must not rebuild
      // Scaffold, TabBar, TabBarView, or ResourceFeed.
      final created = await vm.createFolder(name: '临时收藏夹');
      expect(created, isNotNull);
      await tester.pumpAndSettle();
      expect(find.text('临时收藏夹 (0)'), findsOneWidget);

      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<TabBar>(find.byType(TabBar)), tabBarBefore),
        isTrue,
      );
      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<ResourceFeed>(find.byType(ResourceFeed)),
          feedBefore,
        ),
        isTrue,
      );

      final updated = await vm.updateFolder(
        created!.id,
        name: '临时收藏夹-改',
        visibility: CollectionVisibility.privateCollection,
      );
      expect(updated, isNotNull);
      await tester.pumpAndSettle();
      expect(find.text('临时收藏夹-改 (0)'), findsOneWidget);

      final deleted = await vm.deleteFolder(updated!);
      expect(deleted, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('临时收藏夹-改 (0)'), findsNothing);

      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<TabBar>(find.byType(TabBar)), tabBarBefore),
        isTrue,
      );
      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<ResourceFeed>(find.byType(ResourceFeed)),
          feedBefore,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'folder loading and item mutations do not rebuild TabBarView or sibling topics/products tabs',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(
        repo,
        deps.session,
        community: deps.community,
        commerce: deps.commerce,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            openTopic: (_) {},
            openProduct: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(vm.resources.items, isNotEmpty);
      expect(vm.folders.length, greaterThanOrEqualTo(2));
      final firstItem = vm.resources.items.first;
      final targetFolder = vm.folders.last;

      // Switch to Topics tab and verify its PagedList and TabBarView are untouched
      // when folders reload or items are moved/removed.
      await tester.tap(find.text('帖子'));
      await tester.pumpAndSettle();

      final tabBarViewOnTopics = tester.widget<TabBarView>(
        find.byType(TabBarView),
      );
      final topicsListBefore = tester.widget<PagedList<CommunityPost>>(
        find.byType(PagedList<CommunityPost>),
      );

      await vm.loadFolders();
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewOnTopics,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PagedList<CommunityPost>>(
            find.byType(PagedList<CommunityPost>),
          ),
          topicsListBefore,
        ),
        isTrue,
      );

      final moved = await vm.moveResourceToFolder(firstItem, targetFolder);
      expect(moved, isTrue);
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewOnTopics,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PagedList<CommunityPost>>(
            find.byType(PagedList<CommunityPost>),
          ),
          topicsListBefore,
        ),
        isTrue,
      );

      // Switch to Products tab and verify its PagedList and TabBarView are untouched
      // when an item is removed from collections.
      await tester.tap(find.text('商品'));
      await tester.pumpAndSettle();

      final tabBarViewOnProducts = tester.widget<TabBarView>(
        find.byType(TabBarView),
      );
      final productsListBefore = tester.widget<PagedList<StorefrontProduct>>(
        find.byType(PagedList<StorefrontProduct>),
      );

      final removed = await vm.removeResourceFromFolder(firstItem);
      expect(removed, isTrue);
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewOnProducts,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PagedList<StorefrontProduct>>(
            find.byType(PagedList<StorefrontProduct>),
          ),
          productsListBefore,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'filter and folder selection update ResourceFeed queryKey without rebuilding Scaffold or TabBarView',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(
        repo,
        deps.session,
        community: deps.community,
        commerce: deps.commerce,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            openTopic: (_) {},
            openProduct: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
      final tabBarViewBefore = tester.widget<TabBarView>(
        find.byType(TabBarView),
      );

      await vm.selectFolder(vm.folders.first.id);
      await tester.pumpAndSettle();
      expect(tester.widget<ResourceFeed>(find.byType(ResourceFeed)).queryKey, (
        vm.folders.first.id,
        null,
        null,
      ));

      await vm.selectType(ResourceKind.video);
      await tester.pumpAndSettle();
      expect(tester.widget<ResourceFeed>(find.byType(ResourceFeed)).queryKey, (
        vm.folders.first.id,
        ResourceKind.video,
        null,
      ));

      await vm.setKeyword('动画');
      await tester.pumpAndSettle();
      expect(tester.widget<ResourceFeed>(find.byType(ResourceFeed)).queryKey, (
        vm.folders.first.id,
        ResourceKind.video,
        '动画',
      ));

      await vm.resetFilters();
      await tester.pumpAndSettle();
      expect(tester.widget<ResourceFeed>(find.byType(ResourceFeed)).queryKey, (
        vm.folders.first.id,
        null,
        null,
      ));

      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<TabBarView>(find.byType(TabBarView)),
          tabBarViewBefore,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'auth gate toggles between StatePanel and tabbed CollectionsScreen on logout and login',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      final vm = CollectionsViewModel(
        repo,
        deps.session,
        community: deps.community,
        commerce: deps.commerce,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            openTopic: (_) {},
            openProduct: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StatePanel), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byType(TabBarView), findsNothing);

      await deps.session.login('first', 'password');
      await tester.pumpAndSettle();

      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byType(TabBarView), findsOneWidget);
      expect(
        find.byKey(const ValueKey('collections-create-folder-action')),
        findsOneWidget,
      );

      await deps.session.logout();
      await tester.pumpAndSettle();

      expect(find.byType(StatePanel), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byType(TabBarView), findsNothing);
    },
  );
}
