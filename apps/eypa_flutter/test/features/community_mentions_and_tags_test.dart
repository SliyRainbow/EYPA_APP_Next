import 'dart:convert';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/community/community_detail_screen.dart';
import 'package:eypa/features/community/community_detail_view_model.dart';
import 'package:eypa/features/community/topic_composer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';
import '../support/next_fixture.dart';

const _sampleBoards = [
  ForumBoard(id: 1, slug: 'chat', name: '交流讨论', canPost: true),
];

const _sampleUsers = [
  UserProfile(42, '小马', '', '', '', level: 4),
  UserProfile(7, 'Alice', '', '', '', level: 2),
];

Future<List<UserProfile>> _searchSampleUsers(String query) async {
  final normalized = query.trim().toLowerCase();
  return _sampleUsers
      .where((user) => user.name.toLowerCase().contains(normalized))
      .toList(growable: false);
}

class _TaggedCommunityRepo extends DemoCommunityRepository {
  _TaggedCommunityRepo(this.post);

  final CommunityPost post;

  @override
  Future<CommunityPost> detail(int id) async => post;

  @override
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId) async =>
      const [];

  @override
  Future<List<CommunityPost>> relatedTopics(int topicId) async => const [];
}

void main() {
  group('NextCommunityRepository mention HTML serialization & decoding', () {
    test(
      'serializes <span data-mention> across paragraphs on create and preserves on decode/update',
      () async {
        Map<String, dynamic>? lastCreateBody;
        Map<String, dynamic>? lastUpdateBody;
        final fixture = NextFixture((request) {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/forum/topics') {
            lastCreateBody = jsonDecode(request.body) as Map<String, dynamic>;
            return {
              'id': '301',
              'title': lastCreateBody!['title'],
              'accessible': true,
              'version': 1,
              'boardSlug': 'chat',
              'boardName': '交流讨论',
              'contentHtml': lastCreateBody!['content'],
              'createdAt': '2026-12-31T00:00:00Z',
            };
          }
          if (request.method == 'GET' && path == '/api/v1/forum/topics/301') {
            return {
              'id': '301',
              'title': '提及测试帖',
              'accessible': true,
              'version': 2,
              'boardSlug': 'chat',
              'boardName': '交流讨论',
              'contentHtml':
                  '<p>你好 <span data-mention="42">@小马</span></p>'
                  '<p>抄送 <span data-mention="7">@Alice</span> &amp; 大家</p>',
              'createdAt': '2026-12-31T00:00:00Z',
            };
          }
          if (request.method == 'PUT' && path == '/api/v1/forum/topics/301') {
            lastUpdateBody = jsonDecode(request.body) as Map<String, dynamic>;
            return {
              'id': '301',
              'title': lastUpdateBody!['title'],
              'accessible': true,
              'version': 3,
              'boardSlug': 'chat',
              'boardName': '交流讨论',
              'contentHtml': lastUpdateBody!['content'],
              'createdAt': '2026-12-31T00:00:00Z',
            };
          }
          throw StateError('Unexpected request: ${request.method} $path');
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'fixture');

        final repo = NextCommunityRepository(fixture.client);

        // 1) Create serializes active mentions across paragraphs and drops removed mentions.
        await repo.createTopic(
          CreateForumTopic(
            boardSlug: 'chat',
            title: '提及测试帖',
            content: '你好 @小马\n请看 <细节>\n\n抄送 @Alice & 大家',
            mentions: const [
              CommentMention(id: 42, name: '小马'),
              CommentMention(id: 99, name: '已删用户'),
              CommentMention(id: 7, name: 'Alice'),
            ],
          ),
        );
        expect(
          lastCreateBody?['content'],
          '<p>你好 <span data-mention="42">@小马</span><br>请看 &lt;细节&gt;</p>'
          '<p>抄送 <span data-mention="7">@Alice</span> &amp; 大家</p>',
        );

        // 2) Decode extracts editableMentions for edit-mode round-tripping.
        final decoded = await repo.detail(301);
        expect(decoded.editableText, '你好 @小马\n\n抄送 @Alice & 大家');
        expect(decoded.editableMentions.map((m) => (m.id, m.name)).toList(), [
          (42, '小马'),
          (7, 'Alice'),
        ]);

        // 3) Update serializes mentions back into <span data-mention>.
        await repo.updateTopic(
          301,
          UpdateForumTopic(
            title: '提及测试帖（已编辑）',
            content: decoded.editableText,
            mentions: decoded.editableMentions,
            version: decoded.version,
          ),
        );
        expect(
          lastUpdateBody?['content'],
          '<p>你好 <span data-mention="42">@小马</span></p>'
          '<p>抄送 <span data-mention="7">@Alice</span> &amp; 大家</p>',
        );
      },
    );
  });

  group('TopicComposerScreen @mention picker & inline suggestions', () {
    testWidgets(
      'tapping @ button inserts mention via MentionPickerSheet and submits serialized HTML',
      (tester) async {
        Map<String, dynamic>? submittedPayload;
        final fixture = NextFixture((request) {
          submittedPayload = jsonDecode(request.body) as Map<String, dynamic>;
          return {
            'id': '401',
            'title': submittedPayload!['title'],
            'accessible': true,
            'boardSlug': 'chat',
            'boardName': '交流讨论',
            'contentHtml': submittedPayload!['content'],
            'createdAt': '2026-12-31T00:00:00Z',
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'fixture');
        final repo = NextCommunityRepository(fixture.client);

        CreateForumTopic? capturedDraft;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TopicComposerScreen(
              boards: _sampleBoards,
              onSearchMentionUsers: _searchSampleUsers,
              onSubmit: (draft) async {
                capturedDraft = draft;
                return repo.createTopic(draft);
              },
            ),
          ),
        );

        await tester.enterText(
          find.byKey(const ValueKey('topic-title-input')),
          '关于同人创作的讨论',
        );
        await tester.enterText(
          find.byKey(const ValueKey('topic-body-input')),
          '想听听',
        );
        await tester.pump();

        // Scroll to and tap @ toolbar button to open MentionPickerSheet
        final mentionButton = find.byKey(
          const ValueKey('topic-mention-button'),
        );
        await tester.scrollUntilVisible(
          mentionButton,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(mentionButton, findsOneWidget);
        await tester.tap(mentionButton);
        await tester.pumpAndSettle();

        // Search and pick @小马
        await tester.enterText(
          find.byKey(const ValueKey('mention-picker-search')),
          '小',
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('mention-picker-user-42')));
        await tester.pumpAndSettle();

        final bodyField = tester.widget<TextField>(
          find.byKey(const ValueKey('topic-body-input')),
        );
        expect(bodyField.controller!.text, '想听听 @小马 ');

        // Submit topic
        await tester.tap(find.text('发布'));
        await tester.pumpAndSettle();

        expect(capturedDraft, isNotNull);
        expect(capturedDraft!.mentions.map((m) => (m.id, m.name)).toList(), [
          (42, '小马'),
        ]);
        expect(
          submittedPayload?['content'],
          '<p>想听听 <span data-mention="42">@小马</span></p>',
        );
      },
    );

    testWidgets(
      'typing @query shows MentionSuggestionStrip, replaces token, and preserves existing mentions on edit',
      (tester) async {
        UpdateForumTopic? capturedPatch;
        const editingPost = CommunityPost(
          id: 501,
          title: '原帖标题',
          author: '测试用户',
          avatar: '',
          body: '<p>先问问 <span data-mention="42">@小马</span></p>',
          editableText: '先问问 @小马',
          editableMentions: [CommentMention(id: 42, name: '小马')],
          plate: '交流讨论',
          boardSlug: 'chat',
          date: '2026-12-31',
          version: 4,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TopicComposerScreen(
              boards: _sampleBoards,
              editingPost: editingPost,
              onSearchMentionUsers: _searchSampleUsers,
              onUpdate: (patch) async {
                capturedPatch = patch;
                return editingPost;
              },
            ),
          ),
        );

        // Type an inline @query in body
        final bodyFinder = find.byKey(const ValueKey('topic-body-input'));
        await tester.tap(bodyFinder);
        await tester.pump();
        final bodyField = tester.widget<TextField>(bodyFinder);
        const updatedText = '先问问 @小马 再问 @al';
        bodyField.controller!.value = const TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(offset: updatedText.length),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('comment-mention-strip')),
          findsOneWidget,
        );

        // Wait for debounce and tap suggestion chip for Alice
        await tester.pump(const Duration(milliseconds: 280));
        await tester.pumpAndSettle();

        final chipFinder = find.byKey(const ValueKey('comment-mention-chip-7'));
        expect(chipFinder, findsOneWidget);
        await tester.tap(chipFinder);
        await tester.pumpAndSettle();

        expect(bodyField.controller!.text, '先问问 @小马 再问 @Alice ');
        expect(
          find.byKey(const ValueKey('comment-mention-strip')),
          findsNothing,
        );

        // Save edited topic
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(capturedPatch, isNotNull);
        expect(capturedPatch!.mentions?.map((m) => (m.id, m.name)).toList(), [
          (42, '小马'),
          (7, 'Alice'),
        ]);
      },
    );

    testWidgets(
      'hides @ toolbar button when onSearchMentionUsers is not provided',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const TopicComposerScreen(boards: _sampleBoards),
          ),
        );
        expect(
          find.byKey(const ValueKey('topic-mention-button')),
          findsNothing,
        );
      },
    );
  });

  group('CommunityDetailScreen tappable #tag chips', () {
    late Session session;
    late MediaImageCache images;

    setUp(() {
      session = Session(AccountFixture(), MemoryTokenStore());
      images = MediaImageCache(
        MediaAccessCoordinator(DemoMediaGateway(), session),
        session,
      );
    });

    tearDown(() {
      images.dispose();
      session.dispose();
    });

    testWidgets(
      'tapping a forum topic #tag chip invokes onOpenTag navigation and long-press copies tag',
      (tester) async {
        String? copiedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copiedText = (call.arguments as Map)['text'] as String?;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        const taggedPost = CommunityPost(
          id: 777,
          title: '标签可点击测试帖',
          author: '作者',
          avatar: '',
          body: '<p>正文内容</p>',
          plate: '交流讨论',
          date: '2026-12-31',
          tags: ['同人音乐', '马聚纪实'],
        );
        final repo = _TaggedCommunityRepo(taggedPost);
        final model = CommunityDetailViewModel(repo, taggedPost, session);

        final openedTags = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: CommunityDetailScreen(
              model: model,
              images: images,
              onAuthor: (_) {},
              onComments: () {},
              onLogin: () {},
              onOpenTag: openedTags.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tagChip = find.byKey(const ValueKey('community-topic-tag-同人音乐'));
        expect(tagChip, findsOneWidget);
        expect(tester.getSize(tagChip).height, greaterThanOrEqualTo(36));

        // Tap triggers tag search navigation callback
        await tester.tap(tagChip);
        await tester.pumpAndSettle();
        expect(openedTags, ['同人音乐']);

        // Long-press copies tag and shows feedback
        await tester.longPress(
          find.byKey(const ValueKey('community-topic-tag-马聚纪实')),
        );
        await tester.pumpAndSettle();
        expect(copiedText, '马聚纪实');
        expect(find.text('已复制标签 #马聚纪实'), findsOneWidget);
      },
    );
  });
}
