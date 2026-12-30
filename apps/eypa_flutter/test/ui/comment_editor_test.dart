import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/features/comments/comment_editor.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';
import '../support/comment_fixture.dart';

class EditorHarness extends StatelessWidget {
  const EditorHarness(
    this.model, {
    super.key,
    this.replying,
    this.editing,
    this.dark = false,
  });
  final CommentsViewModel model;
  final Comment? replying, editing;
  final bool dark;
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: Scaffold(
      appBar: AppBar(title: const Text('作品详情')),
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showCommentEditor(
              context,
              model: model,
              onLogin: () {},
              editing: editing,
              replying: replying,
            ),
            child: const Text('打开评论'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  late Session session;
  late CommentFixture repository;
  late CommentsViewModel model;
  Future<void> prepare() async {
    session = Session(AccountFixture(), MemoryTokenStore());
    await session.login('first', 'fixture');
    repository = CommentFixture();
    model = CommentsViewModel(repository, 7, session);
  }

  tearDown(() {
    model.dispose();
    session.dispose();
  });

  void size(
    WidgetTester tester, {
    double scale = 1,
    Size viewport = const Size(360, 800),
  }) {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewInsets();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  }

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'bottom composer follows keyboard, expands and keeps draft in dark=$dark scale=$scale',
        (tester) async {
          size(tester, scale: scale);
          await prepare();
          await tester.pumpWidget(EditorHarness(model, dark: dark));
          await tester.tap(find.text('打开评论'));
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();
          final field = find.byKey(const ValueKey('comment-input'));
          final surface = find.byKey(
            const ValueKey('comment-composer-surface'),
          );
          expect(find.byType(AlertDialog), findsNothing);
          expect(tester.getRect(surface).bottom, closeTo(500, 1));
          expect(tester.getRect(surface).width, 360);
          expect(tester.getRect(surface).top, greaterThan(150));
          expect(
            tester.getRect(find.widgetWithText(FilledButton, '发送')).bottom,
            lessThanOrEqualTo(500),
          );
          expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
          expect(
            tester
                .widget<FilledButton>(find.widgetWithText(FilledButton, '发送'))
                .onPressed,
            isNull,
          );
          await tester.enterText(field, '第一行\n第二行 🌟');
          final controller = tester.widget<TextField>(field).controller!;
          final selection = controller.selection;
          final compactTop = tester.getRect(surface).top;
          await tester.tap(find.byTooltip('展开编辑区'));
          await tester.pumpAndSettle();
          expect(tester.getRect(surface).top, lessThan(compactTop));
          expect(controller.selection, selection);
          expect(controller.text, '第一行\n第二行 🌟');
          await tester.tap(find.byTooltip('收起编辑区'));
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding();
          await tester.pumpAndSettle();
          expect(tester.getRect(surface).bottom, 800);
          await tester.tap(find.byTooltip('收起评论'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('打开评论'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(field).controller!.text,
            '第一行\n第二行 🌟',
          );
          expect(repository.submissions, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'reply sends once, blocks dismissal while sending and retains content on failure',
    (tester) async {
      size(tester);
      await prepare();
      final pending = repository.pending = Completer<Comment>();
      await tester.pumpWidget(
        EditorHarness(model, replying: repository.sample),
      );
      await tester.tap(find.text('打开评论'));
      await tester.pumpAndSettle();
      expect(find.text('回复 社区伙伴'), findsOneWidget);
      expect(find.text(repository.sample.text), findsOneWidget);
      await tester.enterText(find.byType(TextField), '回复草稿');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '发送'));
      await tester.pump();
      expect(repository.submissions, hasLength(1));
      expect(repository.submissions.single.parentId, 90);
      await tester.tapAt(const Offset(10, 100));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(CommentEditor), findsOneWidget);
      pending.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('操作失败，请稍后重试'), findsOneWidget);
      expect(find.textContaining('offline'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '回复草稿',
      );
      repository.pending = null;
      await tester.tap(find.widgetWithText(FilledButton, '发送'));
      await tester.pumpAndSettle();
      expect(find.byType(CommentEditor), findsNothing);
      expect(repository.submissions, hasLength(2));
      expect(model.draft(replying: repository.sample), '');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'edits restore raw content and use save while short landscape can scroll to the action',
    (tester) async {
      size(tester, scale: 2, viewport: const Size(800, 420));
      await prepare();
      final editing = repository.sample.children.single;
      await tester.pumpWidget(EditorHarness(model, editing: editing));
      await tester.tap(find.text('打开评论'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).controller!.text, editing.rawText);
      await tester.enterText(field, '修改后的评论');
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, '保存');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(180));
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.edits.single, (id: editing.id, text: '修改后的评论'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching identity clears both the active controller and stored drafts',
    (tester) async {
      size(tester);
      await prepare();
      await tester.pumpWidget(EditorHarness(model));
      await tester.tap(find.text('打开评论'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '旧账号私密草稿');
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      await session.login('second', 'fixture');
      await tester.pumpAndSettle();
      expect(controller.text, '');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('登录状态已改变'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开评论'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
      expect(repository.submissions, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
