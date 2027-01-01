import 'dart:convert';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/smiley_rich_text.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/comments/comment_editor.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/comments/mention_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/comment_fixture.dart';
import '../support/next_fixture.dart';

class _SearchableProfileRepo extends DemoProfileRepository {
  _SearchableProfileRepo(this.users);

  final List<UserProfile> users;
  final List<String> queries = [];

  @override
  Future<PageSlice<UserProfile>> searchUsers(int page, String query) async {
    queries.add(query);
    final normalized = query.trim().toLowerCase();
    final matched = users
        .where((user) => user.name.toLowerCase().contains(normalized))
        .toList(growable: false);
    return PageSlice(matched, false);
  }
}

void main() {
  group('Mention domain claiming & pruning', () {
    test('prunes removed mentions, deduplicates IDs, and caps at 10', () {
      const mentions = [
        CommentMention(id: 42, name: '小马'),
        CommentMention(id: 99, name: '已删除用户'),
        CommentMention(id: 7, name: 'Alice'),
        CommentMention(id: 42, name: '小马'),
      ];
      const text = '你好 @Alice 和 @小马，再次提醒 @小马';

      final claims = claimCommentMentions(text, mentions);
      expect(claims.map((c) => (c.id, c.name)).toList(), [
        (7, 'Alice'),
        (42, '小马'),
        (42, '小马'),
      ]);

      final ids = resolveMentionUserIds(text, mentions);
      expect(ids, [7, 42]);

      final manyMentions = [
        for (var i = 1; i <= 15; i++) CommentMention(id: i, name: 'u$i'),
      ];
      final manyText = [for (var i = 1; i <= 15; i++) '@u$i'].join(' ');
      expect(resolveMentionUserIds(manyText, manyMentions), [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
      ]);
    });
  });

  group('Mention text helpers', () {
    test('detectActiveMentionQuery detects @query and ignores emails', () {
      final atStart = detectActiveMentionQuery(
        const TextEditingValue(
          text: '@小马',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      expect(atStart, isNotNull);
      expect(atStart!.start, 0);
      expect(atStart.end, 3);
      expect(atStart.query, '小马');

      final afterSpace = detectActiveMentionQuery(
        const TextEditingValue(
          text: 'hello @al',
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      expect(afterSpace, isNotNull);
      expect(afterSpace!.start, 6);
      expect(afterSpace.end, 9);
      expect(afterSpace.query, 'al');

      final email = detectActiveMentionQuery(
        const TextEditingValue(
          text: 'contact alice@example',
          selection: TextSelection.collapsed(offset: 21),
        ),
      );
      expect(email, isNull);

      final afterSpaceClosed = detectActiveMentionQuery(
        const TextEditingValue(
          text: '@alice ',
          selection: TextSelection.collapsed(offset: 7),
        ),
      );
      expect(afterSpaceClosed, isNull);
    });

    test(
      'insertMentionIntoController inserts at cursor or replaces @query',
      () {
        final controller = TextEditingController.fromValue(
          const TextEditingValue(
            text: '看看这个',
            selection: TextSelection.collapsed(offset: 4),
          ),
        );
        addTearDown(controller.dispose);

        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 12, name: '小马'),
          ),
          isTrue,
        );
        expect(controller.text, '看看这个 @小马 ');
        expect(controller.selection, const TextSelection.collapsed(offset: 9));

        controller.value = const TextEditingValue(
          text: '请问 @al 怎么看',
          selection: TextSelection.collapsed(offset: 6),
        );
        final active = detectActiveMentionQuery(controller.value);
        expect(active, isNotNull);
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 7, name: 'Alice'),
            replacing: active,
          ),
          isTrue,
        );
        expect(controller.text, '请问 @Alice  怎么看');
        expect(controller.selection, const TextSelection.collapsed(offset: 10));

        // Length guard rejects without mutating text
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 8, name: 'VeryLongUser'),
            canInsert: (next) => next.length <= 15,
          ),
          isFalse,
        );
        expect(controller.text, '请问 @Alice  怎么看');
      },
    );

    test(
      'ActiveMentionQuery equality and activeMentionQueryEquals compare spans',
      () {
        const a = ActiveMentionQuery(start: 3, end: 7, query: '小马');
        const same = ActiveMentionQuery(start: 3, end: 7, query: '小马');
        const diffStart = ActiveMentionQuery(start: 2, end: 7, query: '小马');
        const diffEnd = ActiveMentionQuery(start: 3, end: 8, query: '小马');
        const diffQuery = ActiveMentionQuery(start: 3, end: 7, query: 'Alice');

        expect(a, equals(same));
        expect(a.hashCode, equals(same.hashCode));
        expect(activeMentionQueryEquals(a, same), isTrue);
        expect(activeMentionQueryEquals(null, null), isTrue);

        expect(activeMentionQueryEquals(a, null), isFalse);
        expect(activeMentionQueryEquals(null, a), isFalse);
        expect(activeMentionQueryEquals(a, diffStart), isFalse);
        expect(activeMentionQueryEquals(a, diffEnd), isFalse);
        expect(activeMentionQueryEquals(a, diffQuery), isFalse);
      },
    );

    test('resolveActiveMentionQuery gates detection on enabled flag', () {
      const value = TextEditingValue(
        text: 'hello @al',
        selection: TextSelection.collapsed(offset: 9),
      );
      expect(
        resolveActiveMentionQuery(value, enabled: true),
        const ActiveMentionQuery(start: 6, end: 9, query: 'al'),
      );
      expect(resolveActiveMentionQuery(value, enabled: false), isNull);
    });

    test(
      'insertMentionIntoController updates selection, trims name, and invokes onInserted only on success',
      () {
        final inserted = <CommentMention>[];
        final controller = TextEditingController.fromValue(
          const TextEditingValue(
            text: '你好',
            selection: TextSelection.collapsed(offset: -1),
          ),
        );
        addTearDown(controller.dispose);

        // Invalid selection appends at end with leading space and collapses selection.
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 42, name: '  小马  '),
            onInserted: inserted.add,
          ),
          isTrue,
        );
        expect(controller.text, '你好 @小马 ');
        expect(controller.selection, const TextSelection.collapsed(offset: 7));
        expect(inserted.map((m) => (m.id, m.name)).toList(), [(42, '小马')]);

        // Replacing a non-collapsed text range updates text and collapses cursor.
        controller.value = const TextEditingValue(
          text: '请看 这里 吧',
          selection: TextSelection(baseOffset: 3, extentOffset: 5),
        );
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 7, name: 'Alice'),
            onInserted: inserted.add,
          ),
          isTrue,
        );
        expect(controller.text, '请看 @Alice  吧');
        expect(controller.selection, const TextSelection.collapsed(offset: 10));
        expect(inserted.map((m) => (m.id, m.name)).toList(), [
          (42, '小马'),
          (7, 'Alice'),
        ]);

        // Invalid mention or rejected canInsert does not mutate text or notify.
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 0, name: 'Bob'),
            onInserted: inserted.add,
          ),
          isFalse,
        );
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 9, name: '   '),
            onInserted: inserted.add,
          ),
          isFalse,
        );
        expect(
          insertMentionIntoController(
            controller,
            const CommentMention(id: 9, name: 'Bob'),
            canInsert: (_) => false,
            onInserted: inserted.add,
          ),
          isFalse,
        );
        expect(controller.text, '请看 @Alice  吧');
        expect(controller.selection, const TextSelection.collapsed(offset: 10));
        expect(inserted, hasLength(2));
      },
    );

    testWidgets(
      'pickAndInsertMention hides panel, replaces active span, updates selection, and restores focus',
      (tester) async {
        final controller = TextEditingController.fromValue(
          const TextEditingValue(
            text: '你好 @小 呀',
            selection: TextSelection.collapsed(offset: 5),
          ),
        );
        final focusNode = FocusNode();
        addTearDown(() {
          controller.dispose();
          focusNode.dispose();
        });

        var beforeOpenCount = 0;
        final inserted = <CommentMention>[];
        CommentMention? returned;
        final active = detectActiveMentionQuery(controller.value);
        expect(active, const ActiveMentionQuery(start: 3, end: 5, query: '小'));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  TextField(controller: controller, focusNode: focusNode),
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: () async {
                        returned = await pickAndInsertMention(
                          context,
                          controller: controller,
                          focusNode: focusNode,
                          searchUsers: (_) async => const [
                            UserProfile(42, '小马', '', '', '', level: 3),
                          ],
                          replacing: active,
                          onBeforeOpen: () => beforeOpenCount++,
                          onInserted: inserted.add,
                        );
                      },
                      child: const Text('打开选人'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开选人'));
        await tester.pumpAndSettle();
        expect(beforeOpenCount, 1);

        // Initial query from active mention triggers search automatically.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mention-picker-user-42')));
        await tester.pumpAndSettle();

        expect(controller.text, '你好 @小马  呀');
        expect(controller.selection, const TextSelection.collapsed(offset: 7));
        expect(returned?.id, 42);
        expect(returned?.name, '小马');
        expect(inserted.map((m) => (m.id, m.name)).toList(), [(42, '小马')]);
        expect(focusNode.hasFocus, isTrue);
      },
    );

    testWidgets(
      'pickAndInsertMention skips mutation when canApply returns false',
      (tester) async {
        final controller = TextEditingController(text: '草稿');
        final focusNode = FocusNode();
        addTearDown(() {
          controller.dispose();
          focusNode.dispose();
        });

        var allowApply = true;
        final inserted = <CommentMention>[];
        CommentMention? returned;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  TextField(controller: controller, focusNode: focusNode),
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: () async {
                        returned = await pickAndInsertMention(
                          context,
                          controller: controller,
                          focusNode: focusNode,
                          searchUsers: (_) async => const [
                            UserProfile(42, '小马', '', '', '', level: 3),
                          ],
                          canApply: () => allowApply,
                          onInserted: inserted.add,
                        );
                      },
                      child: const Text('打开选人'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开选人'));
        await tester.pumpAndSettle();

        // Simulate identity invalidation while the picker sheet is open.
        allowApply = false;
        await tester.enterText(
          find.byKey(const ValueKey('mention-picker-search')),
          '小',
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mention-picker-user-42')));
        await tester.pumpAndSettle();

        expect(returned, isNull);
        expect(controller.text, '草稿');
        expect(inserted, isEmpty);
      },
    );
  });

  group('CommentsViewModel mention tracking & pruning', () {
    late Session session;
    late CommentFixture repository;
    late _SearchableProfileRepo profiles;
    late CommentsViewModel model;

    setUp(() async {
      session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'fixture');
      repository = CommentFixture();
      profiles = _SearchableProfileRepo(const [
        UserProfile(42, '小马', '', '', '', level: 4),
        UserProfile(7, 'Alice', '', '', '', level: 2),
      ]);
      model = CommentsViewModel(repository, 10, session, profiles: profiles);
    });

    tearDown(() {
      model.dispose();
      session.dispose();
    });

    test(
      'prunes removed mentions before submitting and clears on success',
      () async {
        final results = await model.searchMentionUsers('小');
        expect(results.map((u) => u.id), [42]);
        expect(profiles.queries, ['小']);

        model.addDraftMention(
          const CommentMention(id: 42, name: '小马'),
          identityGeneration: session.generation,
        );
        model.addDraftMention(
          const CommentMention(id: 7, name: 'Alice'),
          identityGeneration: session.generation,
        );

        // User deleted @Alice before sending
        expect(model.resolvedMentionUserIds('赞同 @小马 的观点'), [42]);
        expect(await model.save('赞同 @小马 的观点'), isTrue);
        expect(repository.submittedMentionIds.single, [42]);
        expect(model.draftMentions(), isEmpty);
      },
    );

    test('clears draft mentions when switching account identity', () async {
      model.addDraftMention(
        const CommentMention(id: 42, name: '小马'),
        identityGeneration: session.generation,
      );
      expect(model.draftMentions(), hasLength(1));
      await session.login('second', 'fixture');
      expect(model.draftMentions(), isEmpty);
    });
  });

  group('NextCommentRepository mentionUserIds serialization', () {
    test(
      'serializes mentionUserIds and span[data-mention] for work comments and omits when empty',
      () async {
        final bodies = <Map<String, dynamic>>[];
        final paths = <String>[];
        final fixture = NextFixture((request) {
          paths.add(request.url.path);
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return {
            'id': '501',
            'userId': '1',
            'author': 'first',
            'contentHtml': '<p><span data-mention="42">@小马</span> 你好</p>',
            'createdAt': '2026-12-31T12:00:00Z',
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'fixture');

        final repo = NextCommentRepository(fixture.client, forum: false);
        await repo.submit(
          10,
          '@小马 和 @Alice 你好',
          mentionUserIds: const [42, 7, 42, 0, -1],
          mentions: const [
            CommentMention(id: 42, name: '小马'),
            CommentMention(id: 7, name: 'Alice'),
          ],
        );
        expect(paths.last, '/api/v1/interaction/articles/10/comments');
        expect(bodies.last['mentionUserIds'], [42, 7]);
        expect(
          bodies.last['content'],
          '<p><span data-mention="42">@小马</span> 和 <span data-mention="7">@Alice</span> 你好</p>',
        );

        await repo.submit(10, '普通评论');
        expect(bodies.last.containsKey('mentionUserIds'), isFalse);
      },
    );

    test(
      'serializes mentionUserIds and span[data-mention] for forum replies',
      () async {
        final bodies = <Map<String, dynamic>>[];
        final paths = <String>[];
        final fixture = NextFixture((request) {
          paths.add(request.url.path);
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return {
            'id': '601',
            'author': {'id': '1', 'displayName': 'first', 'avatarUrl': ''},
            'contentHtml': '<p><span data-mention="42">@小马</span> 来看</p>',
            'createdAt': '2026-12-31T12:00:00Z',
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'fixture');

        final repo = NextCommentRepository(fixture.client, forum: true);
        await repo.submit(
          22,
          '@小马 来看',
          mentionUserIds: const [42],
          mentions: const [CommentMention(id: 42, name: '小马')],
        );
        expect(paths.last, '/api/v1/forum/topics/22/replies');
        expect(bodies.last['mentionUserIds'], [42]);
        expect(
          bodies.last['content'],
          '<p><span data-mention="42">@小马</span> 来看</p>',
        );
      },
    );
  });

  group('CommentEditor mention picker & inline suggestions', () {
    testWidgets(
      'tapping @ button searches users, inserts mention, and submits mentionUserIds',
      (tester) async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first', 'fixture');
        final repo = CommentFixture();
        final profiles = _SearchableProfileRepo(const [
          UserProfile(42, '小马', '', '', '', level: 5),
          UserProfile(7, 'Alice', '', '', '', level: 2),
        ]);
        final model = CommentsViewModel(repo, 10, session, profiles: profiles);
        addTearDown(() {
          model.dispose();
          session.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showCommentEditor(context, model: model, onLogin: () {}),
                  child: const Text('打开评论'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开评论'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('comment-mention-button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('mention-picker-search')),
          '小',
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('mention-picker-user-42')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('mention-picker-user-42')));
        await tester.pumpAndSettle();

        final field = find.byKey(const ValueKey('comment-input'));
        expect(tester.widget<TextField>(field).controller!.text, '@小马 ');

        await tester.tap(find.widgetWithText(FilledButton, '发送'));
        await tester.pumpAndSettle();

        expect(repo.submissions.single.text, '@小马 ');
        expect(repo.submittedMentionIds.single, [42]);
      },
    );

    testWidgets(
      'typing @query shows inline suggestion strip and removing @name prunes mentionUserIds',
      (tester) async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first', 'fixture');
        final repo = CommentFixture();
        final profiles = _SearchableProfileRepo(const [
          UserProfile(42, '小马', '', '', '', level: 5),
        ]);
        final model = CommentsViewModel(repo, 10, session, profiles: profiles);
        addTearDown(() {
          model.dispose();
          session.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showCommentEditor(context, model: model, onLogin: () {}),
                  child: const Text('打开评论'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开评论'));
        await tester.pumpAndSettle();

        final field = find.byKey(const ValueKey('comment-input'));
        await tester.enterText(field, '你好 @小');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('comment-mention-strip')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('comment-mention-chip-42')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('comment-mention-chip-42')));
        await tester.pumpAndSettle();

        expect(tester.widget<TextField>(field).controller!.text, '你好 @小马 ');
        expect(
          find.byKey(const ValueKey('comment-mention-strip')),
          findsNothing,
        );

        // User removes the @小马 mention before submitting
        await tester.enterText(field, '你好 世界');
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, '发送'));
        await tester.pumpAndSettle();

        expect(repo.submissions.single.text, '你好 世界');
        expect(repo.submittedMentionIds.single, isEmpty);
      },
    );
  });

  group('Mention highlighting in rendered comments', () {
    testWidgets(
      'SmileyRichText highlights @username tokens and skips email addresses',
      (tester) async {
        final theme = AppTheme.light();
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SmileyRichText(
                text: '感谢 @小马 和 @Alice_01，联系 test@example.com',
                parts: [MessageText('感谢 @小马 和 @Alice_01，联系 test@example.com')],
                highlightMentions: true,
              ),
            ),
          ),
        );

        final textWidget = tester.widget<Text>(find.byType(Text));
        final rootSpan = textWidget.textSpan! as TextSpan;
        final children = rootSpan.children!.cast<TextSpan>();

        final highlighted = children
            .where((span) => span.style?.color == theme.colorScheme.primary)
            .map((span) => span.text)
            .toList();
        expect(highlighted, ['@小马', '@Alice_01']);

        final plain = children
            .where((span) => span.style == null)
            .map((span) => span.text)
            .join();
        expect(plain, contains('test@example.com'));
      },
    );

    testWidgets('CommentsPanel renders @username tokens highlighted', (
      tester,
    ) async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final repo = _MentionListCommentRepo();
      final model = CommentsViewModel(repo, 10, session);
      final media = MediaAccessCoordinator(DemoMediaGateway(), session);
      final images = MediaImageCache(media, session);
      addTearDown(() {
        images.dispose();
        media.dispose();
        model.dispose();
        session.dispose();
      });

      final theme = AppTheme.light();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: CommentsPanel(model: model, images: images, onLogin: () {}),
          ),
        ),
      );
      await model.comments.loadNext();
      await tester.pumpAndSettle();

      final richTexts = tester
          .widgetList<SmileyRichText>(find.byType(SmileyRichText))
          .toList();
      expect(richTexts, isNotEmpty);
      expect(richTexts.first.highlightMentions, isTrue);
    });
  });
}

class _MentionListCommentRepo extends DemoCommentRepository {
  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice(
    page == 1
        ? [
            Comment(
              1,
              '测试用户',
              '',
              '回复 @小马 这个想法很棒',
              '刚刚',
              authorId: 2,
              parts: const [MessageText('回复 @小马 这个想法很棒')],
            ),
          ]
        : const [],
    false,
  );
}
