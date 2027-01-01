import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/paged_list.dart';
import 'package:eypa/design_system/components/smiley_rich_text.dart';
import 'package:eypa/design_system/components/user_avatar.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _PerfCommentsRepository extends DemoCommentRepository {
  _PerfCommentsRepository({required this.items});

  List<Comment> items;
  Completer<PageSlice<Comment>>? pendingChildReplies;
  Completer<LikeState>? pendingLike;

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice(page == 1 ? items : const [], false);

  @override
  Future<PageSlice<Comment>> childReplies(int postId, int parentId, int page) {
    final pending = pendingChildReplies;
    if (pending != null) return pending.future;
    return Future.value(PageSlice(const [], false));
  }

  @override
  Future<LikeState> toggleLike(int id) {
    final pending = pendingLike;
    if (pending != null) return pending.future;
    return Future.value(const LikeState(true, 1));
  }
}

void main() {
  testWidgets(
    'busy and loadingChildParents toggles do not rebuild PagedList or unrelated comment rows',
    (tester) async {
      final repo = _PerfCommentsRepository(
        items: [
          Comment(
            10,
            '用户甲',
            '',
            '第一条主评论正文',
            '2026-12-30 10:00',
            authorId: 2,
            remainingReplies: 2,
          ),
          Comment(
            20,
            '用户乙',
            '',
            '第二条无关评论正文',
            '2026-12-30 10:05',
            authorId: 1,
            rawText: '第二条无关评论正文',
          ),
        ],
      );
      final deps = testDependencies(comments: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CommentsViewModel(
        repo,
        42,
        deps.session,
        profiles: deps.profiles,
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CommentsPanel(model: vm, images: deps.images, onLogin: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Overflow PopupMenuEntry items are built lazily on tap, not eagerly.
      expect(find.byType(PopupMenuItem<String>), findsNothing);

      final initialPagedList = tester.widget<PagedList<Comment>>(
        find.byType(PagedList<Comment>),
      );
      final textsBefore = tester
          .widgetList<SmileyRichText>(find.byType(SmileyRichText))
          .toList();
      final avatarsBefore = tester
          .widgetList<UserAvatar>(find.byType(UserAvatar))
          .toList();
      expect(textsBefore, hasLength(2));
      expect(avatarsBefore, hasLength(2));
      final firstTextBefore = textsBefore[0];
      final secondTextBefore = textsBefore[1];
      final firstAvatarBefore = avatarsBefore[0];
      final secondAvatarBefore = avatarsBefore[1];

      // 1. Toggle loadingChildParents for comment 10 -> shows spinner on row 10
      //    without rebuilding PagedList or unrelated row 20 (or row 10 body).
      final childCompleter = Completer<PageSlice<Comment>>();
      repo.pendingChildReplies = childCompleter;

      await tester.tap(find.text('展开 2 条回复'));
      await tester.pump();

      expect(vm.loadingChildParents, contains(10));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        identical(
          tester.widget<PagedList<Comment>>(find.byType(PagedList<Comment>)),
          initialPagedList,
        ),
        isTrue,
      );
      final textsDuringChildLoad = tester
          .widgetList<SmileyRichText>(find.byType(SmileyRichText))
          .toList();
      final avatarsDuringChildLoad = tester
          .widgetList<UserAvatar>(find.byType(UserAvatar))
          .toList();
      expect(identical(textsDuringChildLoad[0], firstTextBefore), isTrue);
      expect(identical(textsDuringChildLoad[1], secondTextBefore), isTrue);
      expect(identical(avatarsDuringChildLoad[0], firstAvatarBefore), isTrue);
      expect(identical(avatarsDuringChildLoad[1], secondAvatarBefore), isTrue);

      // Complete child replies load.
      childCompleter.complete(
        PageSlice([
          Comment(
            11,
            '回复者',
            '',
            '加载出来的子回复',
            '2026-12-30 10:02',
            authorId: 3,
            parentId: 10,
          ),
        ], false),
      );
      await tester.pumpAndSettle();
      expect(vm.loadingChildParents, isEmpty);
      expect(find.text('共 1 条回复'), findsOneWidget);

      // Re-capture widget instances after comments.replaceItem updated row 10.
      final pagedListBeforeBusy = tester.widget<PagedList<Comment>>(
        find.byType(PagedList<Comment>),
      );
      final textsBeforeBusy = tester
          .widgetList<SmileyRichText>(find.byType(SmileyRichText))
          .toList();
      final avatarsBeforeBusy = tester
          .widgetList<UserAvatar>(find.byType(UserAvatar))
          .toList();

      // 2. Toggle busy via in-flight like mutation -> composer disables while
      //    PagedList and comment row bodies stay identical.
      final likeCompleter = Completer<LikeState>();
      repo.pendingLike = likeCompleter;

      await tester.tap(find.byTooltip('点赞').first);
      await tester.pump();

      expect(vm.busy, isTrue);
      expect(
        identical(
          tester.widget<PagedList<Comment>>(find.byType(PagedList<Comment>)),
          pagedListBeforeBusy,
        ),
        isTrue,
      );
      final textsDuringBusy = tester
          .widgetList<SmileyRichText>(find.byType(SmileyRichText))
          .toList();
      final avatarsDuringBusy = tester
          .widgetList<UserAvatar>(find.byType(UserAvatar))
          .toList();
      expect(identical(textsDuringBusy[0], textsBeforeBusy[0]), isTrue);
      expect(identical(textsDuringBusy[1], textsBeforeBusy[1]), isTrue);
      expect(identical(avatarsDuringBusy[0], avatarsBeforeBusy[0]), isTrue);
      expect(identical(avatarsDuringBusy[1], avatarsBeforeBusy[1]), isTrue);

      likeCompleter.complete(const LikeState(true, 1));
      await tester.pumpAndSettle();
      expect(vm.busy, isFalse);

      // 3. Tapping overflow button lazily constructs menu items.
      await tester.tap(find.byTooltip('评论操作').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(PopupMenuItem<String>, '编辑'), findsOneWidget);
      expect(find.widgetWithText(PopupMenuItem<String>, '删除'), findsOneWidget);
    },
  );

  testWidgets(
    'replies sheet caches merged listenable across updates and resolves shifted or removed parent',
    (tester) async {
      final repo = _PerfCommentsRepository(
        items: [
          Comment(
            10,
            '用户甲',
            '',
            '带回复的主评论',
            '2026-12-30 10:00',
            authorId: 2,
            remainingReplies: 1,
            children: [
              Comment(
                11,
                '回复者一',
                '',
                '第一条子回复',
                '2026-12-30 10:01',
                authorId: 3,
                parentId: 10,
              ),
            ],
          ),
        ],
      );
      final deps = testDependencies(comments: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CommentsViewModel(
        repo,
        42,
        deps.session,
        profiles: deps.profiles,
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CommentsPanel(
              model: vm,
              images: deps.images,
              onLogin: () {},
              showComposer: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open replies bottom sheet.
      await tester.tap(find.text('共 2 条回复'));
      await tester.pumpAndSettle();

      final sheetBuilderFinder = find.byKey(
        const ValueKey('comment-replies-sheet-builder'),
      );
      expect(sheetBuilderFinder, findsOneWidget);
      final initialListenable = tester
          .widget<ListenableBuilder>(sheetBuilderFinder)
          .listenable;

      // Trigger model + comments updates via loadMoreReplies and verify
      // Listenable.merge is not reallocated.
      final moreCompleter = Completer<PageSlice<Comment>>();
      repo.pendingChildReplies = moreCompleter;

      await tester.tap(find.text('展开更多回复 (1)'));
      await tester.pump();
      expect(
        identical(
          tester.widget<ListenableBuilder>(sheetBuilderFinder).listenable,
          initialListenable,
        ),
        isTrue,
      );

      moreCompleter.complete(
        PageSlice([
          Comment(
            12,
            '回复者二',
            '',
            '第二条子回复',
            '2026-12-30 10:03',
            authorId: 4,
            parentId: 10,
          ),
        ], false),
      );
      await tester.pumpAndSettle();
      expect(find.text('第二条子回复'), findsOneWidget);
      expect(
        identical(
          tester.widget<ListenableBuilder>(sheetBuilderFinder).listenable,
          initialListenable,
        ),
        isTrue,
      );

      // Shift parent comment from index 0 to index 1 -> fallback scan still
      // resolves it cleanly and listenable stays cached.
      vm.comments.prepend(
        Comment(99, '新评论作者', '', '插入到顶部的新评论', '2026-12-30 10:10', authorId: 5),
      );
      await tester.pumpAndSettle();
      expect(find.text('评论回复 (2)'), findsOneWidget);
      expect(find.text('第二条子回复'), findsOneWidget);
      expect(
        identical(
          tester.widget<ListenableBuilder>(sheetBuilderFinder).listenable,
          initialListenable,
        ),
        isTrue,
      );

      // Remove parent comment -> sheet shows empty/updated fallback message
      // without reallocating the merged listenable.
      vm.comments.reset();
      await tester.pumpAndSettle();
      expect(find.text('评论已更新，请返回重新查看'), findsOneWidget);
      expect(
        identical(
          tester.widget<ListenableBuilder>(sheetBuilderFinder).listenable,
          initialListenable,
        ),
        isTrue,
      );
    },
  );
}
