import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/collections/collections_screen.dart';
import 'package:eypa/features/collections/collections_view_model.dart';
import 'package:eypa/features/resources/collection_picker_sheet.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/features/resources/resource_feed.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

void main() {
  testWidgets(
    'multi-folder picker bottom sheet syncs collected state, deduplicated favorite count, and supports inline folder creation',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      // Article 6 ('Portals') starts uncollected with favorites = 10.
      final summary = DemoResourceRepository.resources
          .firstWhere((r) => r.id == 6)
          .copyWith(isFavorited: false, favorites: 10);
      final detailModel = ResourceDetailViewModel(
        repo,
        summary,
        deps.session,
        profiles: deps.profiles,
      );
      final commentsModel = CommentsViewModel(
        deps.comments,
        summary.id,
        deps.session,
        profiles: deps.profiles,
      );
      final player = deps.createPlayer();

      await tester.pumpWidget(
        MaterialApp(
          home: ResourceDetailScreen(
            model: detailModel,
            sharing: deps.sharing,
            comments: commentsModel,
            images: deps.images,
            player: player,
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (_, _) {},
            onDownload: (_) {},
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Set deterministic starting count on loaded detail.
      detailModel.resource = detailModel.resource.copyWith(
        isFavorited: false,
        favorites: 10,
      );

      // Tap Collect button in bottom bar -> opens CollectionPickerSheet.
      await tester.tap(find.byIcon(Icons.star_outline));
      await tester.pumpAndSettle();

      expect(find.byType(CollectionPickerSheet), findsOneWidget);
      expect(find.text('收藏到收藏夹'), findsOneWidget);
      expect(find.text('默认收藏夹'), findsOneWidget);
      expect(find.text('精选动画与音乐'), findsOneWidget);
      expect(find.text('私人参考图集'), findsOneWidget);

      // Check folder 1 -> collected becomes true, favorites increments 10 -> 11.
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-folder-1')),
      );
      await tester.pumpAndSettle();
      expect(detailModel.favorited, isTrue);
      expect(detailModel.resource.favorites, 11);

      // Check folder 2 -> still collected, deduplicated favorites stays 11.
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-folder-2')),
      );
      await tester.pumpAndSettle();
      expect(detailModel.favorited, isTrue);
      expect(detailModel.resource.favorites, 11);

      // Inline "+ 新建收藏夹" creates a private folder and auto-collects article 6 into it.
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-new-folder-toggle')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('collection-picker-name-input')),
        '解谜游戏清单',
      );
      await tester.enterText(
        find.byKey(const ValueKey('collection-picker-desc-input')),
        '待玩独立游戏',
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-visibility-switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-create-submit')),
      );
      await tester.pumpAndSettle();

      expect(find.text('解谜游戏清单'), findsOneWidget);
      expect(detailModel.favorited, isTrue);
      expect(detailModel.resource.favorites, 11);

      final foldersAfterCreate = await repo.collectionFolders();
      final created = foldersAfterCreate.firstWhere((f) => f.name == '解谜游戏清单');
      expect(created.visibility, CollectionVisibility.privateCollection);
      final membership = await repo.articleCollectionMembership(6);
      expect(membership.collectionIds, containsAll([1, 2, created.id]));

      // Uncheck folder 1 and folder 2 -> still in created folder, favorites stays 11.
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-folder-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-picker-folder-2')),
      );
      await tester.pumpAndSettle();
      expect(detailModel.favorited, isTrue);
      expect(detailModel.resource.favorites, 11);

      // Uncheck last folder -> collected becomes false, favorites decrements 11 -> 10.
      await tester.tap(
        find.byKey(ValueKey('collection-picker-folder-${created.id}')),
      );
      await tester.pumpAndSettle();
      expect(detailModel.favorited, isFalse);
      expect(detailModel.resource.favorites, 10);
    },
  );

  testWidgets(
    'CollectionsScreen filters works by folder, toggles visibility, creates/edits/deletes folders, and protects default folder',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(repo, deps.session);
      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Folder chips render: "全部" + 3 seeded folders.
      expect(
        find.byKey(const ValueKey('collection-folder-chip-all')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-chip-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-chip-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-chip-3')),
        findsOneWidget,
      );

      // Select private folder 3 ('私人参考图集' contains items 4 & 5).
      await tester.tap(find.byKey(const ValueKey('collection-folder-chip-3')));
      await tester.pumpAndSettle();
      expect(vm.selectedFolderId, 3);
      expect(vm.resources.items.map((r) => r.id).toList(), [4, 5]);
      expect(find.text('仅自己可见的构图参考'), findsOneWidget);

      // Toggle folder 3 visibility from PRIVATE -> PUBLIC.
      await tester.tap(
        find.byKey(const ValueKey('collection-folder-toggle-visibility')),
      );
      await tester.pumpAndSettle();
      expect(vm.selectedFolder?.isPublic, isTrue);

      // Edit folder 3 name and description.
      await tester.tap(find.byKey(const ValueKey('collection-folder-edit')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('folder-dialog-name-input')),
        '公开参考画集',
      );
      await tester.tap(find.byKey(const ValueKey('folder-dialog-submit')));
      await tester.pumpAndSettle();
      expect(vm.selectedFolder?.name, '公开参考画集');

      // Select default folder 1 -> delete button must NOT be shown.
      await tester.tap(find.byKey(const ValueKey('collection-folder-chip-1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('collection-folder-delete')),
        findsNothing,
      );

      // Create a new folder via AppBar action.
      await tester.tap(
        find.byKey(const ValueKey('collections-create-folder-action')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('folder-dialog-name-input')),
        '临时收藏',
      );
      await tester.tap(find.byKey(const ValueKey('folder-dialog-submit')));
      await tester.pumpAndSettle();
      final created = vm.folders.firstWhere((f) => f.name == '临时收藏');

      // Select newly created folder and delete it with confirmation.
      await tester.tap(
        find.byKey(ValueKey('collection-folder-chip-${created.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('collection-folder-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-delete-folder')));
      await tester.pumpAndSettle();
      expect(vm.folders.any((f) => f.id == created.id), isFalse);
      expect(vm.selectedFolderId, isNull);
    },
  );

  testWidgets(
    'CollectionsScreen public visitor view shows only public folders and hides management controls',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      final vm = CollectionsViewModel(
        repo,
        deps.session,
        ownerId: 99,
        ownerName: '暮光闪闪',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('暮光闪闪 的收藏'), findsOneWidget);
      // Only public folders (1 & 2) appear; private folder 3 is hidden.
      expect(
        find.byKey(const ValueKey('collection-folder-chip-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-chip-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-chip-3')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('collections-create-folder-action')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('collection-folder-chip-2')));
      await tester.pumpAndSettle();
      expect(vm.resources.items.map((r) => r.id).toList(), [1, 3]);
      expect(
        find.byKey(const ValueKey('collection-folder-toggle-visibility')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-edit')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('collection-folder-delete')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('resource-card-more-1')), findsNothing);
    },
  );

  testWidgets(
    'CollectionsScreen demo mode supports full interactive folder browsing and creation without login',
    (tester) async {
      final repo = DemoResourceRepository(seedDemoCollections: true);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      expect(deps.session.isLoggedIn, isFalse);
      final vm = CollectionsViewModel(repo, deps.session, demo: true);
      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            onLogin: () {},
            demo: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('登录后查看收藏'), findsNothing);
      expect(
        find.byKey(const ValueKey('collection-folder-chip-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collections-create-folder-action')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('collections-create-folder-action')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('folder-dialog-name-input')),
        '演示自定义夹',
      );
      await tester.tap(find.byKey(const ValueKey('folder-dialog-submit')));
      await tester.pumpAndSettle();
      expect(vm.folders.any((f) => f.name == '演示自定义夹'), isTrue);
    },
  );

  testWidgets(
    'CollectionsScreen debounces keyword search, filters by media-type chips, and supports resetting filtered empty state',
    (tester) async {
      final repo = _RecordingCollectionRepository();
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(repo, deps.session);
      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Media-type chips are rendered (All + 5 ResourceKinds).
      expect(
        find.byKey(const ValueKey('collection-type-chip-all')),
        findsOneWidget,
      );
      for (final kind in ResourceKind.values) {
        expect(
          find.byKey(ValueKey('collection-type-chip-${kind.name}')),
          findsOneWidget,
        );
      }

      // Select folder 2 ('精选动画与音乐', items 1 [video] & 3 [music]).
      await tester.tap(find.byKey(const ValueKey('collection-folder-chip-2')));
      await tester.pumpAndSettle();
      expect(vm.resources.items.map((r) => r.id).toList(), [1, 3]);

      // Filter by Music chip -> reloads folder 2 with ResourceKind.music.
      await tester.tap(
        find.byKey(const ValueKey('collection-type-chip-music')),
      );
      await tester.pumpAndSettle();
      expect(repo.favoriteCalls.last, (
        collectionId: 2,
        type: ResourceKind.music,
        keyword: null,
      ));
      expect(vm.resources.items.map((r) => r.id).toList(), [3]);

      // Switch back to All types.
      await tester.tap(find.byKey(const ValueKey('collection-type-chip-all')));
      await tester.pumpAndSettle();
      expect(vm.resources.items.map((r) => r.id).toList(), [1, 3]);

      // Debounced keyword search (300ms) with trimmed keyword.
      final callsBeforeSearch = repo.favoriteCalls.length;
      final searchField = find.byKey(
        const ValueKey('collections-search-field'),
      );
      final item1Title = DemoResourceRepository.resources
          .firstWhere((r) => r.id == 1)
          .title;
      final queryPart = item1Title.substring(0, 3);
      await tester.enterText(searchField, '  $queryPart  ');
      await tester.pump(const Duration(milliseconds: 200));
      expect(repo.favoriteCalls.length, callsBeforeSearch);

      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(repo.favoriteCalls.length, callsBeforeSearch + 1);
      expect(repo.favoriteCalls.last, (
        collectionId: 2,
        type: null,
        keyword: queryPart,
      ));
      expect(vm.resources.items.map((r) => r.id).toList(), [1]);

      // Clear search restores full folder items.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      expect(repo.favoriteCalls.last, (
        collectionId: 2,
        type: null,
        keyword: null,
      ));
      expect(vm.resources.items.map((r) => r.id).toList(), [1, 3]);

      // Immediate submit with non-matching keyword shows filtered empty state & reset button.
      await tester.enterText(searchField, '不存在的作品关键词');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('没有找到符合条件的收藏作品'), findsOneWidget);
      expect(find.text('重置筛选'), findsOneWidget);

      await tester.tap(find.text('重置筛选'));
      await tester.pumpAndSettle();
      expect(vm.resources.items.map((r) => r.id).toList(), [1, 3]);
    },
  );

  testWidgets(
    'CollectionsScreen toggles search clear icon on intermediate keystrokes without rebuilding Scaffold or ResourceFeed',
    (tester) async {
      final repo = _RecordingCollectionRepository();
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(repo, deps.session);
      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
      final feedBefore = tester.widget<ResourceFeed>(find.byType(ResourceFeed));
      final searchField = find.byKey(
        const ValueKey('collections-search-field'),
      );

      expect(find.byTooltip('清除搜索'), findsNothing);

      // Typing intermediate characters toggles clear icon immediately without
      // rebuilding the screen scaffold or ResourceFeed.
      await tester.enterText(searchField, '暮');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byTooltip('清除搜索'), findsOneWidget);
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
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

      await tester.enterText(searchField, '暮光');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byTooltip('清除搜索'), findsOneWidget);
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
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

      // Clearing before debounce hides clear icon without rebuilding Scaffold or ResourceFeed.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pump();
      expect(find.byTooltip('清除搜索'), findsNothing);
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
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
    'CollectionsScreen owner per-item overflow menu removes and moves items cleanly',
    (tester) async {
      final repo = _RecordingCollectionRepository();
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CollectionsViewModel(repo, deps.session);
      await tester.pumpWidget(
        MaterialApp(
          home: CollectionsScreen(
            model: vm,
            images: deps.images,
            openResource: (_) {},
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select folder 3 ('私人参考图集' contains items 4 & 5).
      await tester.tap(find.byKey(const ValueKey('collection-folder-chip-3')));
      await tester.pumpAndSettle();
      expect(vm.resources.items.map((r) => r.id).toList(), [4, 5]);
      expect(vm.folders.firstWhere((f) => f.id == 3).itemCount, 2);

      // Open overflow menu on item 4 -> Remove from folder 3.
      await tester.tap(find.byKey(const ValueKey('resource-card-more-4')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-item-action-remove')),
      );
      await tester.pumpAndSettle();
      expect(vm.resources.items.map((r) => r.id).toList(), [5]);
      expect(vm.folders.firstWhere((f) => f.id == 3).itemCount, 1);
      final membership4 = await repo.articleCollectionMembership(4);
      expect(membership4.collectionIds, isNot(contains(3)));

      // Open overflow menu on item 5 -> Move to folder 2 ('精选动画与音乐').
      await tester.tap(find.byKey(const ValueKey('resource-card-more-5')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-item-action-move')),
      );
      await tester.pumpAndSettle();
      // Folder 3 (current) must not be offered as move target; folder 2 must be shown.
      expect(
        find.byKey(const ValueKey('collection-move-target-3')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('collection-move-target-2')));
      await tester.pumpAndSettle();

      // Item 5 is removed from folder 3 view and now lives in folder 2.
      expect(vm.resources.items, isEmpty);
      expect(vm.folders.firstWhere((f) => f.id == 3).itemCount, 0);
      expect(vm.folders.firstWhere((f) => f.id == 2).itemCount, 3);
      final membership5 = await repo.articleCollectionMembership(5);
      expect(membership5.collectionIds, contains(2));
      expect(membership5.collectionIds, isNot(contains(3)));

      // Switch to "全部" and remove item 2 from all folders.
      await tester.tap(
        find.byKey(const ValueKey('collection-folder-chip-all')),
      );
      await tester.pumpAndSettle();
      expect(vm.resources.items.any((r) => r.id == 2), isTrue);
      await tester.tap(find.byKey(const ValueKey('resource-card-more-2')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-item-action-remove')),
      );
      await tester.pumpAndSettle();
      expect(vm.resources.items.any((r) => r.id == 2), isFalse);
      final membership2 = await repo.articleCollectionMembership(2);
      expect(membership2.collected, isFalse);
    },
  );

  group('CollectionsViewModel parallel per-folder removals', () {
    test(
      'removeResourceFromFolder fans out 5-folder removals in parallel, deduplicates IDs, and reduces 7 serial waves to 3 waves',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: const [1, 2, 3, 4, 5, 2],
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        addTearDown(vm.dispose);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        repo.resetTracking();

        final ok = await vm.removeResourceFromFolder(resource);

        expect(ok, isTrue);
        expect(vm.actionError, isNull);
        expect(vm.mutatingItem, isFalse);
        expect(vm.resources.items.any((r) => r.id == resource.id), isFalse);
        // 5 unique folders removed concurrently in a single batch (duplicate 2 skipped).
        expect(repo.removedFolderIds, [1, 2, 3, 4, 5]);
        expect(repo.maxInFlightRemovals, 5);
        // Before: 1 membership + 5 serial removes + 1 loadFolders = 7 waves.
        // After: 1 membership + 1 parallel batch of 5 removes + 1 loadFolders = 3 waves.
        expect(repo.roundTripWaves, 3);
        expect(repo.loadFoldersCalls, 1);
      },
    );

    test(
      'removeResourceFromFolder caps removal concurrency to bounded batches of 5',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: List<int>.generate(12, (index) => index + 1),
          gateRemovals: true,
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        addTearDown(vm.dispose);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        repo.resetTracking();

        final future = vm.removeResourceFromFolder(resource);
        await Future<void>.delayed(Duration.zero);

        // Batch 1: 5 in-flight removals.
        expect(repo.inFlightRemovals, 5);
        expect(repo.removedFolderIds, [1, 2, 3, 4, 5]);
        repo.completePendingRemovals();
        await Future<void>.delayed(Duration.zero);

        // Batch 2: next 5 in-flight removals.
        expect(repo.inFlightRemovals, 5);
        expect(repo.removedFolderIds, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
        repo.completePendingRemovals();
        await Future<void>.delayed(Duration.zero);

        // Batch 3: remaining 2 in-flight removals.
        expect(repo.inFlightRemovals, 2);
        expect(repo.removedFolderIds, List<int>.generate(12, (i) => i + 1));
        repo.completePendingRemovals();

        final ok = await future;
        expect(ok, isTrue);
        expect(repo.maxInFlightRemovals, 5);
        // 1 membership + 3 batches (5, 5, 2) + 1 loadFolders = 5 waves.
        expect(repo.roundTripWaves, 5);
      },
    );

    test(
      'moveResourceToFolder adds to target before removing from 5 source folders in parallel (4 waves vs 8 serial waves)',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: const [1, 2, 3, 4, 5],
          gateAdds: true,
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        addTearDown(vm.dispose);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        const target = CollectionFolder(id: 6, name: '目标收藏夹');
        repo.resetTracking();

        final future = vm.moveResourceToFolder(resource, target);
        await Future<void>.delayed(Duration.zero);

        // Target add is in flight; no removals may start until it completes.
        expect(repo.addedFolderIds, [6]);
        expect(repo.removedFolderIds, isEmpty);
        expect(repo.inFlightRemovals, 0);

        repo.completePendingAdds();
        final ok = await future;

        expect(ok, isTrue);
        expect(vm.actionError, isNull);
        expect(vm.mutatingItem, isFalse);
        expect(repo.removedFolderIds, [1, 2, 3, 4, 5]);
        expect(repo.removedFolderIds, isNot(contains(6)));
        expect(repo.maxInFlightRemovals, 5);
        // Before: 1 membership + 1 add + 5 serial removes + 1 loadFolders = 8 waves.
        // After: 1 membership + 1 add + 1 parallel batch of 5 removes + 1 loadFolders = 4 waves.
        expect(repo.roundTripWaves, 4);
        expect(repo.loadFoldersCalls, 1);
      },
    );

    test(
      'moveResourceToFolder skips add and removals when item is already only in target folder',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: const [6],
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        addTearDown(vm.dispose);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        const target = CollectionFolder(id: 6, name: '目标收藏夹');
        repo.resetTracking();

        final ok = await vm.moveResourceToFolder(resource, target);

        expect(ok, isTrue);
        expect(repo.addedFolderIds, isEmpty);
        expect(repo.removedFolderIds, isEmpty);
        expect(repo.roundTripWaves, 2); // membership + loadFolders
      },
    );

    test(
      'partial batch failure waits for sibling requests (eagerError: false), reports actionError, and skips loadFolders',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: const [1, 2, 3, 4],
          gateRemovals: true,
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        addTearDown(vm.dispose);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        repo.resetTracking();

        var resolved = false;
        final future = vm.removeResourceFromFolder(resource).then((value) {
          resolved = true;
          return value;
        });
        await Future<void>.delayed(Duration.zero);
        expect(repo.inFlightRemovals, 4);

        // Fail folder 2 while folders 1, 3, 4 are still pending.
        repo.failRemoval(2, StateError('network failed'));
        await Future<void>.delayed(Duration.zero);

        // Must wait for remaining sibling requests in the batch before resolving.
        expect(resolved, isFalse);
        expect(repo.inFlightRemovals, 3);

        // Complete siblings (including another failure on folder 4) without unhandled errors.
        repo.completeRemoval(1);
        repo.completeRemoval(3);
        repo.failRemoval(4, StateError('second failure'));

        final ok = await future;
        expect(ok, isFalse);
        expect(vm.actionError, isNotNull);
        expect(vm.mutatingItem, isFalse);
        expect(repo.loadFoldersCalls, 0);
        expect(vm.resources.items.any((r) => r.id == resource.id), isTrue);
      },
    );

    test(
      'disposal mid-batch cancels subsequent removal batches, resource mutation, and loadFolders',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: List<int>.generate(8, (index) => index + 1),
          gateRemovals: true,
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        repo.resetTracking();

        final future = vm.removeResourceFromFolder(resource);
        await Future<void>.delayed(Duration.zero);
        expect(repo.inFlightRemovals, 5);

        // Dispose while batch 1 is still in flight.
        vm.dispose();
        repo.completePendingRemovals();

        final ok = await future;
        expect(ok, isFalse);
        // Batch 2 (folders 6, 7, 8) and loadFolders must never start.
        expect(repo.removedFolderIds, [1, 2, 3, 4, 5]);
        expect(repo.loadFoldersCalls, 0);
      },
    );

    test(
      'session logout mid-batch cancels subsequent batches and loadFolders in moveResourceToFolder',
      () async {
        final repo = _ConcurrencyTrackingCollectionRepository(
          membershipIds: List<int>.generate(8, (index) => index + 1),
          gateRemovals: true,
        );
        final deps = testDependencies(resources: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');

        final vm = CollectionsViewModel(repo, deps.session);
        addTearDown(vm.dispose);
        await vm.resources.refresh();
        await Future<void>.delayed(Duration.zero);

        final resource = vm.resources.items.first;
        const target = CollectionFolder(id: 99, name: '新收藏夹');
        repo.resetTracking();

        final future = vm.moveResourceToFolder(resource, target);
        // Allow articleCollectionMembership and addArticleToCollection to finish.
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(repo.inFlightRemovals, 5);

        // Session logout increments revision mid-batch.
        await deps.session.logout();
        repo.completePendingRemovals();

        final ok = await future;
        expect(ok, isFalse);
        expect(repo.removedFolderIds, [1, 2, 3, 4, 5]);
        expect(repo.loadFoldersCalls, 0);
      },
    );
  });
}

typedef _FavoriteQuery = ({
  int? collectionId,
  ResourceKind? type,
  String? keyword,
});

class _RecordingCollectionRepository extends DemoResourceRepository {
  _RecordingCollectionRepository() : super(seedDemoCollections: true);

  final List<_FavoriteQuery> favoriteCalls = [];

  @override
  Future<PageSlice<Resource>> favorites(
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) {
    favoriteCalls.add((
      collectionId: collectionId,
      type: type,
      keyword: keyword,
    ));
    return super.favorites(
      page,
      collectionId: collectionId,
      type: type,
      keyword: keyword,
    );
  }
}

class _ConcurrencyTrackingCollectionRepository extends DemoResourceRepository {
  _ConcurrencyTrackingCollectionRepository({
    required this.membershipIds,
    this.gateAdds = false,
    this.gateRemovals = false,
  }) : super(seedDemoCollections: true);

  final List<int> membershipIds;
  final bool gateAdds;
  final bool gateRemovals;

  final List<int> addedFolderIds = [];
  final List<int> removedFolderIds = [];
  final Map<int, Completer<bool>> _pendingRemovals = {};
  final List<Completer<bool>> _pendingAdds = [];

  int inFlightRemovals = 0;
  int maxInFlightRemovals = 0;
  int loadFoldersCalls = 0;
  int _inFlightAny = 0;
  int roundTripWaves = 0;

  void resetTracking() {
    addedFolderIds.clear();
    removedFolderIds.clear();
    _pendingRemovals.clear();
    _pendingAdds.clear();
    inFlightRemovals = 0;
    maxInFlightRemovals = 0;
    loadFoldersCalls = 0;
    _inFlightAny = 0;
    roundTripWaves = 0;
  }

  Future<T> _trackWave<T>(Future<T> Function() action) async {
    if (_inFlightAny == 0) {
      roundTripWaves++;
    }
    _inFlightAny++;
    try {
      return await action();
    } finally {
      _inFlightAny--;
    }
  }

  void completePendingAdds() {
    final pending = List<Completer<bool>>.of(_pendingAdds);
    _pendingAdds.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.complete(true);
      }
    }
  }

  void completePendingRemovals() {
    final pending = Map<int, Completer<bool>>.of(_pendingRemovals);
    _pendingRemovals.clear();
    for (final completer in pending.values) {
      if (!completer.isCompleted) {
        completer.complete(true);
      }
    }
  }

  void completeRemoval(int folderId) {
    final completer = _pendingRemovals.remove(folderId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(true);
    }
  }

  void failRemoval(int folderId, Object error) {
    final completer = _pendingRemovals.remove(folderId);
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error);
    }
  }

  @override
  Future<ArticleCollectionMembership> articleCollectionMembership(
    int articleId,
  ) => _trackWave(() async {
    await Future<void>.delayed(Duration.zero);
    return ArticleCollectionMembership(
      collected: membershipIds.isNotEmpty,
      collectionIds: List<int>.of(membershipIds),
    );
  });

  @override
  Future<bool> addArticleToCollection(int collectionId, int articleId) =>
      _trackWave(() async {
        addedFolderIds.add(collectionId);
        if (gateAdds) {
          final completer = Completer<bool>();
          _pendingAdds.add(completer);
          return completer.future;
        }
        await Future<void>.delayed(Duration.zero);
        return true;
      });

  @override
  Future<bool> removeArticleFromCollection(int collectionId, int articleId) =>
      _trackWave(() async {
        removedFolderIds.add(collectionId);
        inFlightRemovals++;
        if (inFlightRemovals > maxInFlightRemovals) {
          maxInFlightRemovals = inFlightRemovals;
        }
        try {
          if (gateRemovals) {
            final completer = Completer<bool>();
            _pendingRemovals[collectionId] = completer;
            return await completer.future;
          }
          await Future<void>.delayed(Duration.zero);
          return true;
        } finally {
          inFlightRemovals--;
        }
      });

  @override
  Future<List<CollectionFolder>> collectionFolders() => _trackWave(() async {
    loadFoldersCalls++;
    await Future<void>.delayed(Duration.zero);
    return super.collectionFolders();
  });
}
