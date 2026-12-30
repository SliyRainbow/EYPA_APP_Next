import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _PinEditTestRepository extends DemoCommentRepository {
  final List<int> toggledStickyIds = [];
  List<Comment> items = [
    Comment(
      10,
      '其他读者',
      '',
      '这是一条已置顶且编辑过的评论',
      '2026-12-30 10:00',
      authorId: 2,
      isSticky: true,
      editedAt: '2026-12-30 10:05',
      children: [
        Comment(
          11,
          '回复者',
          '',
          '这是一条子回复',
          '2026-12-30 10:02',
          authorId: 3,
          parentId: 10,
        ),
      ],
    ),
    Comment(
      20,
      '当前登录用户',
      '',
      '我自己的主评论',
      '2026-12-30 10:10',
      authorId: 1,
      rawText: '我自己的主评论',
    ),
  ];

  @override
  bool get canEdit => true;

  @override
  bool get canPin => true;

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice(page == 1 ? items : const [], false);

  @override
  Future<bool> toggleSticky(int commentId) async {
    toggledStickyIds.add(commentId);
    final current = items.firstWhere((c) => c.id == commentId);
    final nextPinned = !current.isSticky;
    items = [
      for (final item in items)
        Comment(
          item.id,
          item.author,
          item.avatar,
          item.text,
          item.date,
          authorId: item.authorId,
          parentId: item.parentId,
          rawText: item.rawText,
          isSticky: item.id == commentId
              ? nextPinned
              : (nextPinned ? false : item.isSticky),
          editedAt: item.editedAt,
          children: item.children,
        ),
    ];
    return nextPinned;
  }
}

void main() {
  testWidgets(
    'article creator sees pin/unpin on any root comment, not on child replies, and pinned/edited indicators render',
    (tester) async {
      final repo = _PinEditTestRepository();
      final deps = testDependencies(comments: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');
      final myId = deps.session.profile!.id;

      final vm = CommentsViewModel(
        repo,
        42,
        deps.session,
        profiles: deps.profiles,
        articleAuthorId: myId,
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

      // Pinned badge and edited indicator are rendered cleanly
      expect(find.text('置顶'), findsOneWidget);
      expect(find.text('2026-12-30 10:00 · 已编辑'), findsOneWidget);

      // Open menu on another user's pinned root comment (first more button)
      final menuButtons = find.byTooltip('评论操作');
      expect(menuButtons, findsNWidgets(2));
      await tester.tap(menuButtons.first);
      await tester.pumpAndSettle();
      expect(find.text('取消置顶'), findsOneWidget);
      expect(find.text('编辑'), findsNothing);

      // Dismiss menu
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Open menu on second root comment and pin it -> replaces previous pin
      await tester.tap(menuButtons.last);
      await tester.pumpAndSettle();
      expect(find.text('置顶'), findsNWidgets(2)); // badge + menu item
      expect(find.text('编辑'), findsOneWidget);
      await tester.tap(find.text('置顶').last);
      await tester.pumpAndSettle();
      expect(repo.toggledStickyIds, [20]);
      expect(find.text('置顶'), findsOneWidget);

      // Open replies sheet for first comment and verify child reply has no pin action
      await tester.tap(find.text('共 1 条回复'));
      await tester.pumpAndSettle();
      final sheetMenus = find.byTooltip('评论操作');
      await tester.tap(sheetMenus.last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(PopupMenuItem<String>, '置顶'), findsNothing);
      expect(find.widgetWithText(PopupMenuItem<String>, '取消置顶'), findsNothing);
      expect(find.widgetWithText(PopupMenuItem<String>, '举报'), findsOneWidget);
    },
  );

  testWidgets(
    'non-creator cannot see pin option even on own root comment, while own edit stays visible',
    (tester) async {
      final repo = _PinEditTestRepository();
      final deps = testDependencies(comments: repo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      final vm = CommentsViewModel(
        repo,
        42,
        deps.session,
        profiles: deps.profiles,
        articleAuthorId: 999,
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

      final menuButtons = find.byTooltip('评论操作');
      expect(menuButtons, findsNWidgets(2));

      // Own root comment (second item) shows Edit & Delete, NOT Pin
      await tester.tap(menuButtons.last);
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      expect(find.text('取消置顶'), findsNothing);
      // Only the badge on item 10 says '置顶', no menu item for pinning
      expect(find.text('置顶'), findsOneWidget);
    },
  );
}
