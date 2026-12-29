import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/features/collections/collections_screen.dart';
import 'package:eypa/features/collections/collections_view_model.dart';
import 'package:eypa/features/resources/collection_picker_sheet.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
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
}
