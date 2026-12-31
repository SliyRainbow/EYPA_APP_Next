import 'package:eypa/app/app_router.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/mall/after_sale_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

class _FakePlaybackAdapter extends PlaybackAdapter {
  bool _initialized = false;
  bool _playing = false;
  String? _currentSource;

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get currentSource => _currentSource;
  @override
  String? get error => null;

  @override
  Future<void> open(String source) async {
    _currentSource = source;
    _initialized = true;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Widget surface() => const SizedBox.shrink();
}

class _TrackingResourceRepository extends DemoResourceRepository {
  _TrackingResourceRepository(this.detailResource);

  final Resource detailResource;
  final requestedIds = <int>[];

  @override
  Future<Resource> detail(int id) async {
    requestedIds.add(id);
    return detailResource;
  }
}

class _ThreadCommentRepository extends DemoCommentRepository {
  _ThreadCommentRepository({
    this.firstPage = const [],
    this.threadById = const {},
    this.failThread = false,
  });

  final List<Comment> firstPage;
  final Map<int, Comment> threadById;
  final bool failThread;
  final threadRequests = <({int postId, int commentId})>[];

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice(page == 1 ? firstPage : const [], false);

  @override
  Future<Comment?> commentThread(int postId, int commentId) async {
    threadRequests.add((postId: postId, commentId: commentId));
    if (failThread) throw const ApiException('评论不存在');
    return threadById[commentId];
  }
}

class _TrackingCommerceRepository extends DemoCommerceRepository {
  final requestedAfterSaleIds = <int>[];

  @override
  Future<AfterSaleDetail> afterSaleDetail(int afterSaleId) async {
    requestedAfterSaleIds.add(afterSaleId);
    return AfterSaleDetail(
      claim: AfterSaleClaim(
        id: afterSaleId,
        orderId: 500,
        orderNo: 'ORD-500',
        type: AfterSaleType.values.first,
        status: AfterSaleStatus.values.first,
        reason: '尺码不合适',
        createdAt: '2026-12-31T08:00:00Z',
      ),
    );
  }
}

void main() {
  group('NextCommentRepository.commentThread', () {
    test(
      'fetches /api/v1/interaction/articles/{articleId}/comments/{commentId}/thread and decodes root + children',
      () async {
        final requests =
            <({String method, String path, Map<String, String> query})>[];
        final fixture = NextFixture((request) {
          requests.add((
            method: request.method,
            path: request.url.path,
            query: request.url.queryParameters,
          ));
          if (request.url.path.endsWith('/thread')) {
            return {
              'id': '200',
              'author': '主评论作者',
              'avatarUrl': '',
              'userId': '11',
              'content': '<p>主评论内容</p>',
              'createdAt': '2026-12-31T08:00:00Z',
              'childCount': 6,
              'likes': 5,
              'children': [
                {
                  'id': '201',
                  'author': '回复1',
                  'userId': '12',
                  'content': '<p>第一条回复</p>',
                  'createdAt': '2026-12-31T08:01:00Z',
                },
                {
                  'id': '202',
                  'author': '回复2',
                  'userId': '13',
                  'content': '<p>第二条回复</p>',
                  'createdAt': '2026-12-31T08:02:00Z',
                },
                {
                  'id': '203',
                  'author': '回复3',
                  'userId': '14',
                  'content': '<p>第三条回复</p>',
                  'createdAt': '2026-12-31T08:03:00Z',
                },
                {
                  'id': '301',
                  'author': '目标回复者',
                  'userId': '15',
                  'content': '<p>目标回复正文</p>',
                  'createdAt': '2026-12-31T08:10:00Z',
                },
              ],
            };
          }
          return {'items': [], 'hasMore': false};
        });
        addTearDown(fixture.dispose);
        final repo = NextCommentRepository(fixture.client);

        final root = await repo.commentThread(45, 301);
        expect(root, isNotNull);
        expect(root!.id, 200);
        expect(root.children.map((item) => item.id), [201, 202, 203, 301]);
        expect(root.remainingReplies, 2);
        expect(requests.single.method, 'GET');
        expect(
          requests.single.path,
          '/api/v1/interaction/articles/45/comments/301/thread',
        );

        // Subsequent childReplies call should use the 3rd preview item (203)
        // as cursor so replies between 203 and target 301 are not skipped.
        await repo.childReplies(45, 200, 1);
        expect(
          requests.last.path,
          '/api/v1/interaction/articles/45/comments/200/replies',
        );
        expect(requests.last.query['cursor'], '203');

        // Forum repository does not support article comment threads.
        final forumRepo = NextCommentRepository(fixture.client, forum: true);
        expect(await forumRepo.commentThread(45, 301), isNull);
      },
    );
  });

  group('CommentsViewModel.focusInitialComment', () {
    test(
      'fetches remote thread when target is not in first page, prepends root, highlights target, and expands replies',
      () async {
        final deps = testDependencies(
          comments: _ThreadCommentRepository(
            firstPage: [Comment(10, '路人', '', '普通评论', '2026-12-31')],
            threadById: {
              301: Comment(
                200,
                '楼主',
                '',
                '主评论',
                '2026-12-31',
                children: [
                  Comment(201, '甲', '', '回复1', '2026-12-31', parentId: 200),
                  Comment(202, '乙', '', '回复2', '2026-12-31', parentId: 200),
                  Comment(301, '丙', '', '目标回复', '2026-12-31', parentId: 200),
                ],
              ),
            },
          ),
        );
        addTearDown(deps.dispose);

        final model = CommentsViewModel(
          deps.comments,
          45,
          deps.session,
          initialCommentId: 301,
        );
        addTearDown(model.dispose);

        await model.comments.loadNext();
        final focused = await model.focusInitialComment();
        expect(focused?.id, 200);
        expect(model.comments.items.first.id, 200);
        expect(model.comments.items.map((item) => item.id), [200, 10]);
        expect(model.highlightedCommentId, 301);
        expect(model.expandedThreadRootId, 200);
      },
    );

    test(
      'handles missing/deleted thread gracefully without breaking comments list',
      () async {
        final deps = testDependencies(
          comments: _ThreadCommentRepository(
            firstPage: [Comment(10, '路人', '', '普通评论', '2026-12-31')],
            failThread: true,
          ),
        );
        addTearDown(deps.dispose);

        final model = CommentsViewModel(
          deps.comments,
          45,
          deps.session,
          initialCommentId: 999,
        );
        addTearDown(model.dispose);

        await model.comments.loadNext();
        expect(await model.focusInitialComment(), isNull);
        expect(model.highlightedCommentId, isNull);
        expect(model.comments.items.map((item) => item.id), [10]);
      },
    );
  });

  group('AppRouter.notice routing and comment deep-link', () {
    testWidgets(
      'routes NotificationTargetKind.afterSale directly to AfterSaleDetailScreen',
      (tester) async {
        final commerce = _TrackingCommerceRepository();
        final deps = testDependencies(commerce: commerce);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'fixture');
        final router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => router.notice(
                      context,
                      const MessageSummary(
                        '5010',
                        '售后申请已通过',
                        '店主同意了你的退货，请把商品寄回 · 订单号 ORD-500',
                        '2026-12-31T08:00:00Z',
                        targetId: 901,
                        targetKind: NotificationTargetKind.afterSale,
                      ),
                    ),
                    child: const Text('打开通知'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开通知'));
        await tester.pumpAndSettle();

        expect(find.text('查看售后详情'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('notice-open-target')));
        await tester.pumpAndSettle();

        expect(find.byType(AfterSaleDetailScreen), findsOneWidget);
        expect(commerce.requestedAfterSaleIds, [901]);
      },
    );

    testWidgets(
      'hides open-target action button for NotificationTargetKind.none notices',
      (tester) async {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => router.notice(
                      context,
                      const MessageSummary(
                        '5020',
                        '作品已被删除 · 旧作品',
                        '你的作品已被管理员删除',
                        '2026-12-31T08:00:00Z',
                        targetId: 45,
                        targetKind: NotificationTargetKind.none,
                      ),
                    ),
                    child: const Text('打开通知'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开通知'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('notice-open-target')), findsNothing);
      },
    );

    testWidgets(
      'propagates ResourceKind.music through AppRouter.notice and jumps to/highlights/expands initialCommentId in ResourceDetailScreen',
      (tester) async {
        final musicResource = Resource(
          id: 45,
          title: '星空下的独奏',
          cover: '',
          author: '音乐人',
          authorId: 8,
          avatar: '',
          kind: ResourceKind.music,
          comments: 4,
          episodes: [
            Episode('星空下的独奏', 'https://example.invalid/audio.mp3', id: 1),
          ],
        );
        final commentRepo = _ThreadCommentRepository(
          firstPage: [Comment(10, '其他听众', '', '先赞再听', '2026-12-31')],
          threadById: {
            301: Comment(
              200,
              '首评用户',
              '',
              '前奏太好听了',
              '2026-12-31',
              children: [
                Comment(201, '听众A', '', '确实好听', '2026-12-31', parentId: 200),
                Comment(202, '听众B', '', '循环播放中', '2026-12-31', parentId: 200),
                Comment(
                  301,
                  '小马粉丝',
                  '',
                  '副歌部分太震撼了',
                  '2026-12-31',
                  parentId: 200,
                ),
              ],
            ),
          },
        );
        final deps = testDependencies(
          resources: _TrackingResourceRepository(musicResource),
          comments: commentRepo,
          playerFactory: _FakePlaybackAdapter.new,
        );
        addTearDown(deps.dispose);
        final router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => router.notice(
                      context,
                      const MessageSummary(
                        '4101',
                        '小马粉丝 · 星空下的独奏',
                        '赞了你的评论：副歌部分太震撼了',
                        '2026-12-31T08:10:00Z',
                        targetId: 45,
                        targetKind: NotificationTargetKind.article,
                        targetResourceKind: ResourceKind.music,
                        targetCommentId: 301,
                      ),
                    ),
                    child: const Text('打开音乐通知'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开音乐通知'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('notice-open-target')));
        await tester.pumpAndSettle();

        final detailScreen = tester.widget<ResourceDetailScreen>(
          find.byType(ResourceDetailScreen),
        );
        expect(detailScreen.model.resource.kind, ResourceKind.music);
        expect(detailScreen.initialCommentId, 301);
        expect(find.byType(CommentsPanel), findsOneWidget);
        expect(commentRepo.threadRequests, [(postId: 45, commentId: 301)]);
        // 3rd child reply (index 2, normally collapsed behind take(2)) is expanded and highlighted.
        expect(
          find.byKey(const ValueKey('comment-highlighted-301')),
          findsOneWidget,
        );
        expect(find.textContaining('副歌部分太震撼了'), findsOneWidget);
      },
    );

    testWidgets(
      'opens CommentsSheet and highlights target comment when initialCommentId is passed for non-media article',
      (tester) async {
        final articleResource = Resource(
          id: 46,
          title: '小马谷笔记',
          cover: '',
          author: '作者',
          authorId: 9,
          avatar: '',
          kind: ResourceKind.article,
        );
        final commentRepo = _ThreadCommentRepository(
          firstPage: [Comment(10, '读者甲', '', '好文章', '2026-12-31')],
          threadById: {405: Comment(405, '读者乙', '', '非常赞同这个观点', '2026-12-31')},
        );
        final deps = testDependencies(
          resources: _TrackingResourceRepository(articleResource),
          comments: commentRepo,
          playerFactory: _FakePlaybackAdapter.new,
        );
        addTearDown(deps.dispose);
        final router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => router.notice(
                      context,
                      const MessageSummary(
                        '4105',
                        '读者乙 · 小马谷笔记',
                        '评论了你的作品',
                        '2026-12-31T08:10:00Z',
                        targetId: 46,
                        targetKind: NotificationTargetKind.article,
                        targetResourceKind: ResourceKind.article,
                        targetCommentId: 405,
                      ),
                    ),
                    child: const Text('打开文章通知'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开文章通知'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('notice-open-target')));
        await tester.pumpAndSettle();

        expect(commentRepo.threadRequests, [(postId: 46, commentId: 405)]);
        expect(
          find.byKey(const ValueKey('comment-highlighted-405')),
          findsOneWidget,
        );
        expect(find.text('非常赞同这个观点'), findsOneWidget);
      },
    );
  });
}
