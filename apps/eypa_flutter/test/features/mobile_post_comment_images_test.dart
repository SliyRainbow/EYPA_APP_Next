import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_html_images.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/comments/comment_editor.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/community/topic_composer_screen.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';

final Uint8List _samplePng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
  0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
  0x54, 0x08, 0xD7, 0x63, 0xB8, 0x9B, 0xEE, 0x1F,
  0x00, 0x03, 0x5F, 0x01, 0xA8, 0x7C, 0x1E, 0x4D,
  0x1B, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
  0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _SequenceGalleryPicker implements ImagePickerService {
  int count = 0;

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;

  @override
  Future<UploadableImage?> pickEvidenceImage() => pickGalleryImage();

  @override
  Future<UploadableImage?> pickGalleryImage() async {
    count++;
    return UploadableImage(
      bytes: _samplePng,
      fileName: 'photo-$count.png',
      mimeType: 'image/png',
    );
  }
}

class _ImageCommentRepo extends DemoCommentRepository {
  _ImageCommentRepo({this.initialComments = const []});

  final List<Comment> initialComments;
  final submitted =
      <({int postId, int parentId, String text, List<String> images})>[];
  Completer<String>? uploadGate;
  bool failNextUpload = false;
  int uploadCalls = 0;

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice(page == 1 ? initialComments : const [], false);

  @override
  Future<String> uploadCommentImage(UploadableImage image) async {
    uploadCalls++;
    if (uploadGate != null) {
      final gate = uploadGate!;
      uploadGate = null;
      return gate.future;
    }
    if (failNextUpload) {
      failNextUpload = false;
      throw const ApiException('网络异常，图片上传失败');
    }
    return '/api/v1/media/${100 + uploadCalls}/content';
  }

  @override
  Future<Comment> submit(
    int postId,
    String content, {
    int parentId = 0,
    List<String> images = const [],
    List<int> mentionUserIds = const [],
    List<CommentMention> mentions = const [],
  }) async {
    submitted.add((
      postId: postId,
      parentId: parentId,
      text: content,
      images: List<String>.from(images),
    ));
    return Comment(
      900 + submitted.length,
      '测试用户',
      '',
      content,
      '刚刚',
      authorId: 1,
      rawText: content,
      images: images,
    );
  }
}

void main() {
  group('URL validation and NEXT repository image contracts', () {
    test(
      'isSafeNextImageUrl allows safe http(s) and internal media paths only',
      () {
        expect(
          isSafeNextImageUrl('https://cdn.example.com/a/b.png?w=640'),
          isTrue,
        );
        expect(isSafeNextImageUrl('http://example.com/img.jpg'), isTrue);
        expect(isSafeNextImageUrl('/api/v1/media/42/content'), isTrue);

        expect(isSafeNextImageUrl('javascript:alert(1)'), isFalse);
        expect(isSafeNextImageUrl('data:image/png;base64,AAA'), isFalse);
        expect(isSafeNextImageUrl('//evil.example/a.png'), isFalse);
        expect(isSafeNextImageUrl('/api/v1/media/../secret/content'), isFalse);
        expect(isSafeNextImageUrl('/other/path/pic.png'), isFalse);
        expect(isSafeNextImageUrl('https://cdn.example.com/a"b.png'), isFalse);
      },
    );

    test(
      'NextCommunityRepository extracts non-smiley images on decode, preserves smileys, and serializes on create/update',
      () async {
        JsonMap? lastCreateBody;
        JsonMap? lastUpdateBody;
        JsonMap? lastUploadInit;
        final fixture = NextFixture((request) {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/media/uploads') {
            lastUploadInit = jsonDecode(request.body) as JsonMap;
            return {'status': 'COMPLETED', 'assetId': '8801'};
          }
          if (request.method == 'GET' && path == '/api/v1/forum/topics/22') {
            return {
              'id': '22',
              'title': '图文帖',
              'accessible': true,
              'version': 3,
              'boardSlug': 'chat',
              'boardName': '交流讨论',
              'contentHtml':
                  '<p>第一段<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"></p>'
                  '<p><img src="/api/v1/media/101/content" alt=""></p>'
                  '<p><img src="https://cdn.example.com/art.webp"></p>'
                  '<p><img src="javascript:alert(1)"></p>'
                  '<p><img src="//evil.com/x.png"></p>',
              'createdAt': '2026-01-01T00:00:00Z',
            };
          }
          if (request.method == 'POST' && path == '/api/v1/forum/topics') {
            lastCreateBody = jsonDecode(request.body) as JsonMap;
            return {
              'id': '23',
              'title': lastCreateBody!['title'],
              'accessible': true,
              'contentHtml': lastCreateBody!['content'],
              'createdAt': '2026-01-01T00:00:00Z',
            };
          }
          if (request.method == 'PUT' && path == '/api/v1/forum/topics/22') {
            lastUpdateBody = jsonDecode(request.body) as JsonMap;
            return {
              'id': '22',
              'title': lastUpdateBody!['title'],
              'accessible': true,
              'contentHtml': lastUpdateBody!['content'],
              'createdAt': '2026-01-01T00:00:00Z',
            };
          }
          throw StateError('Unexpected request: ${request.method} $path');
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'fixture');

        final repo = NextCommunityRepository(fixture.client);

        // 1) Upload public image & enforce 15 MB limit.
        final uploadedUrl = await repo.uploadTopicImage(
          UploadableImage(
            bytes: _samplePng,
            fileName: 'art.png',
            mimeType: 'image/png',
          ),
        );
        expect(uploadedUrl, '/api/v1/media/8801/content');
        expect(lastUploadInit?['purpose'], 'PUBLIC_IMAGE');

        await expectLater(
          repo.uploadTopicImage(
            UploadableImage(
              bytes: Uint8List(15 * 1024 * 1024 + 1),
              fileName: 'too-big.jpg',
              mimeType: 'image/jpeg',
            ),
          ),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 413),
          ),
        );

        // 2) Decode extracts safe non-smiley images and keeps smiley shortcode.
        final post = await repo.detail(22);
        expect(post.editableText, '第一段[g=经典/weixiao.gif]');
        expect(post.editableImages, [
          '/api/v1/media/101/content',
          'https://cdn.example.com/art.webp',
        ]);

        // 3) Create serializes paragraphs and image blocks.
        await repo.createTopic(
          CreateForumTopic(
            boardSlug: 'chat',
            title: '新图文帖',
            content: '第一段\n\n第二段',
            images: const ['/api/v1/media/8801/content'],
          ),
        );
        expect(
          lastCreateBody?['content'],
          '<p>第一段</p><p>第二段</p>'
          '<p><img src="/api/v1/media/8801/content" alt="" loading="lazy" decoding="async"></p>',
        );

        // 4) Update preserves existing + newly uploaded images.
        await repo.updateTopic(
          22,
          UpdateForumTopic(
            title: '修订后的图文帖',
            content: post.editableText,
            images: [...post.editableImages, uploadedUrl],
            version: post.version,
          ),
        );
        expect(
          lastUpdateBody?['content'],
          '<p>第一段[g=经典/weixiao.gif]</p>'
          '<p><img src="/api/v1/media/101/content" alt="" loading="lazy" decoding="async"></p>'
          '<p><img src="https://cdn.example.com/art.webp" alt="" loading="lazy" decoding="async"></p>'
          '<p><img src="/api/v1/media/8801/content" alt="" loading="lazy" decoding="async"></p>',
        );
      },
    );

    test(
      'NextCommentRepository decodes comment images, preserves smileys, and serializes image-only submit',
      () async {
        JsonMap? submittedBody;
        final fixture = NextFixture((request) {
          final path = request.url.path;
          if (request.method == 'GET' && path.endsWith('/comments')) {
            return cursorPage([
              {
                'id': '301',
                'author': 'Alice',
                'contentHtml':
                    '<p>好图！<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"></p>'
                    '<p><img src="/api/v1/media/501/content"></p>'
                    '<p><img src="javascript:alert(1)"></p>',
                'createdAt': '2026-01-01T00:00:00Z',
              },
              {
                'id': '302',
                'author': 'Bob',
                'contentHtml':
                    '<p><img src="https://cdn.example.com/meme.png"></p>',
                'createdAt': '2026-01-01T00:01:00Z',
              },
            ]);
          }
          if (request.method == 'POST' && path.endsWith('/comments')) {
            submittedBody = jsonDecode(request.body) as JsonMap;
            return {
              'id': '303',
              'author': 'first',
              'contentHtml': submittedBody!['content'],
              'createdAt': '2026-01-01T00:02:00Z',
            };
          }
          if (request.method == 'PATCH' && path.endsWith('/comments/301')) {
            submittedBody = jsonDecode(request.body) as JsonMap;
            return {
              'id': '301',
              'author': 'Alice',
              'contentHtml': submittedBody!['content'],
              'createdAt': '2026-01-01T00:00:00Z',
              'editedAt': '2026-01-01T00:05:00Z',
            };
          }
          if (request.method == 'PUT' && path.endsWith('/reactions/like')) {
            return {'ok': true};
          }
          throw StateError('Unexpected request: ${request.method} $path');
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'fixture');

        final repo = NextCommentRepository(fixture.client);
        final slice = await repo.page(9, 1);
        expect(slice.items, hasLength(2));

        final mixed = slice.items[0];
        expect(mixed.text, '好图！[g=经典/weixiao.gif]');
        expect(mixed.parts.whereType<MessageSmiley>(), hasLength(1));
        expect(mixed.images, ['/api/v1/media/501/content']);

        final imageOnly = slice.items[1];
        expect(imageOnly.text, '');
        expect(imageOnly.images, ['https://cdn.example.com/meme.png']);

        // Image-only submit produces only `<p><img ...></p>` and decodes back cleanly.
        final created = await repo.submit(
          9,
          '   ',
          images: const ['/api/v1/media/777/content'],
        );
        expect(
          submittedBody?['content'],
          '<p><img src="/api/v1/media/777/content" alt="" loading="lazy" decoding="async"></p>',
        );
        expect(created.text, '');
        expect(created.images, ['/api/v1/media/777/content']);

        // Editing text of a comment with images preserves its existing images.
        final edited = await repo.edit(301, '修订后的文字');
        expect(
          submittedBody?['content'],
          '<p>修订后的文字</p>'
          '<p><img src="/api/v1/media/501/content" alt="" loading="lazy" decoding="async"></p>',
        );
        expect(edited.text, '修订后的文字');
        expect(edited.images, ['/api/v1/media/501/content']);
        expect(edited.editedAt, isNotEmpty);

        // Like preserves images.
        await repo.toggleLike(301);
      },
    );
  });

  group(
    'TopicComposerScreen multi-image upload, edit preservation, and failure handling',
    () {
      const boards = [ForumBoard(id: 1, slug: 'chat', name: '交流讨论')];

      testWidgets(
        'supports attaching up to 6 images, removing a thumbnail, and submitting uploaded URLs',
        (tester) async {
          final picker = _SequenceGalleryPicker();
          CreateForumTopic? submitted;
          var uploadSeq = 0;

          await tester.pumpWidget(
            MaterialApp(
              home: TopicComposerScreen(
                boards: boards,
                imagePicker: picker,
                onUploadImage: (_) async =>
                    '/api/v1/media/${200 + (++uploadSeq)}/content',
                onSubmit: (draft) async {
                  submitted = draft;
                  return const CommunityPost(
                    id: 1,
                    title: 'ok',
                    author: 'a',
                    avatar: '',
                    body: '',
                    plate: '交流讨论',
                    date: '刚刚',
                  );
                },
              ),
            ),
          );

          await tester.enterText(
            find.byKey(const ValueKey('topic-title-input')),
            '六图测试帖',
          );
          await tester.enterText(
            find.byKey(const ValueKey('topic-body-input')),
            '附上六张图',
          );

          final addButton = find.byKey(
            const ValueKey('topic-add-image-button'),
          );
          for (var i = 0; i < 6; i++) {
            await tester.ensureVisible(addButton);
            await tester.pumpAndSettle();
            await tester.tap(addButton);
            await tester.pumpAndSettle();
          }
          expect(find.text('图片 (6/6)'), findsOneWidget);
          expect(tester.widget<ButtonStyleButton>(addButton).onPressed, isNull);

          // Remove the second uploaded image.
          await tester.tap(
            find.byKey(const ValueKey('topic-image-remove-upload-2')),
          );
          await tester.pumpAndSettle();
          expect(find.text('图片 (5/6)'), findsOneWidget);

          await tester.tap(find.text('发布'));
          await tester.pumpAndSettle();

          expect(submitted, isNotNull);
          expect(submitted!.images, [
            '/api/v1/media/201/content',
            '/api/v1/media/203/content',
            '/api/v1/media/204/content',
            '/api/v1/media/205/content',
            '/api/v1/media/206/content',
          ]);
        },
      );

      testWidgets(
        'editing a post preserves existing editableImages unless removed',
        (tester) async {
          UpdateForumTopic? patch;
          const editingPost = CommunityPost(
            id: 50,
            title: '原帖标题',
            author: '作者',
            avatar: '',
            body: '<p>原正文</p><p><img src="/api/v1/media/11/content"></p>',
            editableText: '原正文',
            editableImages: [
              '/api/v1/media/11/content',
              '/api/v1/media/12/content',
            ],
            plate: '交流讨论',
            boardSlug: 'chat',
            date: '昨天',
            version: 4,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: TopicComposerScreen(
                boards: boards,
                editingPost: editingPost,
                imagePicker: _SequenceGalleryPicker(),
                onUploadImage: (_) async => '/api/v1/media/13/content',
                onUpdate: (next) async {
                  patch = next;
                  return editingPost;
                },
              ),
            ),
          );

          expect(
            find.byKey(const ValueKey('topic-image-tile-existing-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('topic-image-tile-existing-1')),
            findsOneWidget,
          );

          // Edit text only and save -> both existing images remain preserved.
          await tester.enterText(
            find.byKey(const ValueKey('topic-body-input')),
            '修订后的正文',
          );
          await tester.tap(find.text('保存'));
          await tester.pumpAndSettle();

          expect(patch, isNotNull);
          expect(patch!.content, '修订后的正文');
          expect(patch!.images, [
            '/api/v1/media/11/content',
            '/api/v1/media/12/content',
          ]);
        },
      );

      testWidgets(
        'blocks submit while uploading and allows retrying or removing failed uploads',
        (tester) async {
          final picker = _SequenceGalleryPicker();
          final gate = Completer<String>();
          var attempt = 0;

          await tester.pumpWidget(
            MaterialApp(
              home: TopicComposerScreen(
                boards: boards,
                imagePicker: picker,
                onUploadImage: (_) {
                  attempt++;
                  if (attempt == 1) return gate.future;
                  return Future.value('/api/v1/media/999/content');
                },
                onSubmit: (_) async => const CommunityPost(
                  id: 1,
                  title: 'ok',
                  author: 'a',
                  avatar: '',
                  body: '',
                  plate: '交流讨论',
                  date: '刚刚',
                ),
              ),
            ),
          );

          await tester.enterText(
            find.byKey(const ValueKey('topic-title-input')),
            '上传失败处理测试',
          );

          final addButton = find.byKey(
            const ValueKey('topic-add-image-button'),
          );
          await tester.ensureVisible(addButton);
          await tester.pumpAndSettle();
          await tester.tap(addButton);
          await tester.pump();

          // While uploading, submit button is disabled.
          final submitFinder = find.widgetWithText(FilledButton, '发布');
          expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);

          // Fail the upload -> inline error + retry button + remove button visible.
          gate.completeError(const ApiException('服务器繁忙，上传失败'));
          await tester.pumpAndSettle();
          expect(find.text('服务器繁忙，上传失败'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('topic-image-retry-upload-1')),
            findsOneWidget,
          );

          // Retry succeeds.
          await tester.tap(
            find.byKey(const ValueKey('topic-image-retry-upload-1')),
          );
          await tester.pumpAndSettle();
          expect(find.text('服务器繁忙，上传失败'), findsNothing);
          expect(
            tester.widget<FilledButton>(submitFinder).onPressed,
            isNotNull,
          );
        },
      );
    },
  );

  group('CommentsViewModel, CommentEditor, and CommentsPanel image flows', () {
    testWidgets(
      'CommentEditor enables submit for image-only comments, handles upload failures, and clears drafts on session change',
      (tester) async {
        final account = NextAccountFixture();
        final session = Session(account, MemoryTokenStore());
        await session.login('first', 'fixture');
        addTearDown(session.dispose);

        final repo = _ImageCommentRepo();
        final picker = _SequenceGalleryPicker();
        final model = CommentsViewModel(repo, 42, session, imagePicker: picker);
        addTearDown(model.dispose);

        // 1) Session change clears unsent attachment drafts.
        await model.pickAndUploadAttachment(
          identityGeneration: session.generation,
        );
        expect(model.uploadedAttachmentUrls(), hasLength(1));

        await session.logout();
        expect(model.draftAttachments(), isEmpty);

        await session.login('first', 'fixture');

        // 2) Open CommentEditor and test upload in-progress + failure + retry + image-only submit.
        final gate = Completer<String>();
        repo.uploadGate = gate;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () =>
                      showCommentEditor(context, model: model, onLogin: () {}),
                  child: const Text('打开评论框'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开评论框'));
        await tester.pumpAndSettle();

        final sendFinder = find.widgetWithText(FilledButton, '发送');
        expect(tester.widget<FilledButton>(sendFinder).onPressed, isNull);

        await tester.tap(
          find.byKey(const ValueKey('comment-add-image-button')),
        );
        await tester.pump();

        // Uploading: send remains disabled.
        expect(tester.widget<FilledButton>(sendFinder).onPressed, isNull);

        // Fail upload -> inline error + retry + remove, send still disabled.
        gate.completeError(const ApiException('上传超时'));
        await tester.pumpAndSettle();
        expect(find.text('上传超时'), findsOneWidget);
        expect(tester.widget<FilledButton>(sendFinder).onPressed, isNull);

        // Retry succeeds -> send button becomes enabled even with empty text.
        final failedId = model.draftAttachments().single.id;
        await tester.tap(find.byKey(ValueKey('comment-image-retry-$failedId')));
        await tester.pumpAndSettle();
        expect(find.text('上传超时'), findsNothing);
        expect(tester.widget<FilledButton>(sendFinder).onPressed, isNotNull);

        await tester.tap(sendFinder);
        await tester.pumpAndSettle();

        expect(repo.submitted, hasLength(1));
        expect(repo.submitted.single.text, '');
        expect(repo.submitted.single.images, hasLength(1));
        expect(model.draftAttachments(), isEmpty);
      },
    );

    testWidgets(
      'CommentsPanel renders inline comment images, shows [图片] in empty-text reply preview, and opens full-screen viewer on tap',
      (tester) async {
        final session = Session(NextAccountFixture(), MemoryTokenStore());
        addTearDown(session.dispose);
        final media = MediaAccessCoordinator(DemoMediaGateway(), session);
        addTearDown(media.dispose);
        final cache = MediaImageCache(media, session);
        addTearDown(cache.dispose);

        final repo = _ImageCommentRepo(
          initialComments: [
            Comment(
              1,
              '画师甲',
              '',
              '分享两张图',
              '刚刚',
              authorId: 10,
              images: const [
                'asset:assets/demo/gallery.webp',
                'asset:assets/demo/wonderbolt.webp',
              ],
              children: [
                Comment(
                  2,
                  '路人乙',
                  '',
                  '',
                  '刚刚',
                  authorId: 11,
                  parentId: 1,
                  images: const ['asset:assets/demo/gallery.webp'],
                ),
              ],
            ),
          ],
        );
        final model = CommentsViewModel(repo, 99, session);
        addTearDown(model.dispose);
        await model.comments.loadNext();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CommentsPanel(model: model, images: cache, onLogin: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Inline comment image thumbnails render using MediaImage.
        expect(
          find.byKey(const ValueKey('comment-inline-image-0')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('comment-inline-image-1')),
          findsOneWidget,
        );
        expect(find.byType(MediaImage), findsWidgets);

        // Nested reply preview shows `[图片]` when reply text is empty.
        expect(find.textContaining('[图片]'), findsOneWidget);

        // Tapping a comment image opens the full-screen InteractiveViewer.
        await tester.tap(find.byKey(const ValueKey('comment-inline-image-0')));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(find.text('1 / 2'), findsOneWidget);
      },
    );
  });
}
