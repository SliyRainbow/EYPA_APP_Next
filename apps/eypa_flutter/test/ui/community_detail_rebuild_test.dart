import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/features/community/community_detail_screen.dart';
import 'package:eypa/features/community/community_detail_view_model.dart';
import 'package:eypa/features/resources/resource_body.dart';

import '../support/ui_dependencies.dart';

void main() {
  testWidgets(
    'CommunityDetailScreen keeps ResourceBody rebuild count at 0 during _loadExtras, togglePollOption, submitPollVote, vote, toggleFavorite, and actionError',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('demo', 'password');

      final repo = _RebuildTestCommunityRepository();
      final model = CommunityDetailViewModel(
        repo,
        _RebuildTestCommunityRepository.summaryPost,
        deps.session,
        profiles: deps.profiles,
      );

      var resourceBodyRebuilds = 0;
      var highlightedSectionRebuilds = 0;
      final previousRebuildHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (element.widget is ResourceBody) {
          resourceBodyRebuilds++;
        } else if (element.widget.runtimeType.toString() ==
            '_HighlightedRepliesSection') {
          highlightedSectionRebuilds++;
        }
        previousRebuildHook?.call(element, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousRebuildHook;
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CommunityDetailScreen(
            model: model,
            images: deps.images,
            onAuthor: (_) {},
            onComments: () {},
            onLogin: () {},
            onOpenTopic: (_) {},
            onOpenTag: (_) {},
          ),
        ),
      );

      // Complete core detail first while extras are still pending.
      repo.detailGate.complete(_RebuildTestCommunityRepository.loadedPost);
      await tester.pumpAndSettle();

      final initialResourceBody = tester.widget<ResourceBody>(
        find.byType(ResourceBody),
      );
      final initialHtmlWidget = tester.widget<HtmlWidget>(
        find.byType(HtmlWidget),
      );

      // Reset counters after initial post load.
      resourceBodyRebuilds = 0;
      highlightedSectionRebuilds = 0;
      var coreStateNotifications = 0;
      var highlightedRepliesNotifications = 0;
      void onCoreState() => coreStateNotifications++;
      void onHighlightedReplies() => highlightedRepliesNotifications++;
      model.coreStateListenable.addListener(onCoreState);
      model.highlightedRepliesListenable.addListener(onHighlightedReplies);

      // 1. _loadExtras completes -> highlighted replies and related topics render
      //    without rebuilding ResourceBody.
      repo.highlightsGate.complete(const [
        ForumHighlightReply(
          id: 11,
          author: '热心马迷',
          text: '同意 @暮光闪闪 的观点，这个细节很赞！',
          floorNo: 2,
          likes: 5,
        ),
      ]);
      repo.relatedGate.complete(const [
        CommunityPost(
          id: 502,
          title: '相关讨论：小马谷动画配乐赏析',
          author: '云宝',
          avatar: '',
          body: '内容',
          plate: '综合',
          date: '2026-01-02',
          replies: 8,
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('精彩回复'), findsOneWidget);
      expect(find.text('相关讨论：小马谷动画配乐赏析'), findsOneWidget);
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedRepliesNotifications, 1);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );

      // Reset highlighted replies rebuild counter now that extras are loaded.
      highlightedSectionRebuilds = 0;
      highlightedRepliesNotifications = 0;

      // 2. togglePollOption -> poll card updates selection without rebuilding
      //    ResourceBody or _HighlightedRepliesSection.
      await tester.tap(find.text('选项 A'));
      await tester.pumpAndSettle();

      expect(model.selectedPollOptions, {1});
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedSectionRebuilds, 0);
      expect(highlightedRepliesNotifications, 0);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );

      // Switch option before submitting.
      await tester.tap(find.text('选项 B'));
      await tester.pumpAndSettle();

      expect(model.selectedPollOptions, {2});
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedSectionRebuilds, 0);

      // 3. submitPollVote -> poll card switches to results without rebuilding
      //    ResourceBody or _HighlightedRepliesSection.
      await tester.tap(find.text('提交投票'));
      await tester.pumpAndSettle();

      expect(find.textContaining('票 ('), findsWidgets);
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedSectionRebuilds, 0);
      expect(highlightedRepliesNotifications, 0);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );

      // 4. vote -> bottom action bar updates score and icon without rebuilding
      //    ResourceBody or _HighlightedRepliesSection.
      await tester.tap(find.byTooltip('赞同'));
      await tester.pumpAndSettle();

      expect(find.text('11'), findsOneWidget);
      expect(find.byIcon(Icons.thumb_up), findsOneWidget);
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedSectionRebuilds, 0);
      expect(highlightedRepliesNotifications, 0);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );

      // 5. toggleFavorite -> bottom action bar updates star icon without
      //    rebuilding ResourceBody or _HighlightedRepliesSection.
      await tester.tap(find.byTooltip('收藏帖子'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('取消收藏'), findsOneWidget);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedSectionRebuilds, 0);
      expect(highlightedRepliesNotifications, 0);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );

      // 6. actionError -> error banner updates without rebuilding ResourceBody
      //    or _HighlightedRepliesSection.
      repo.failNextVote = true;
      await tester.tap(find.byTooltip('不赞同'));
      await tester.pumpAndSettle();

      expect(model.actionError, isNotNull);
      expect(find.text(model.actionError!), findsOneWidget);
      expect(resourceBodyRebuilds, 0);
      expect(coreStateNotifications, 0);
      expect(highlightedSectionRebuilds, 0);
      expect(highlightedRepliesNotifications, 0);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );

      model.coreStateListenable.removeListener(onCoreState);
      model.highlightedRepliesListenable.removeListener(onHighlightedReplies);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CommunityDetailScreen still updates core post header when acceptReply succeeds',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('demo', 'password');

      final repo = _RebuildTestCommunityRepository(
        postOverride: CommunityPost(
          id: 501,
          title: '提问帖标题',
          author: '演示用户',
          authorId: deps.session.profile!.id,
          avatar: '',
          body: '<p>这是一个待解决的问题。</p>',
          plate: '问答',
          type: 'QUESTION',
          solved: false,
          date: '2026-01-01',
        ),
      );
      final model = CommunityDetailViewModel(
        repo,
        _RebuildTestCommunityRepository.summaryPost,
        deps.session,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CommunityDetailScreen(
            model: model,
            images: deps.images,
            onAuthor: (_) {},
            onComments: () {},
            onLogin: () {},
          ),
        ),
      );

      repo.detailGate.complete(repo.postToReturn);
      repo.highlightsGate.complete(const []);
      repo.relatedGate.complete(const []);
      await tester.pumpAndSettle();

      expect(find.text('提问'), findsOneWidget);
      expect(find.text('提问 · 已解决'), findsNothing);

      await model.acceptReply(99);
      await tester.pumpAndSettle();

      expect(find.text('提问 · 已解决'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _RebuildTestCommunityRepository extends DemoCommunityRepository {
  _RebuildTestCommunityRepository({CommunityPost? postOverride})
    : postToReturn = postOverride ?? loadedPost;

  final CommunityPost postToReturn;
  final detailGate = Completer<CommunityPost>();
  final highlightsGate = Completer<List<ForumHighlightReply>>();
  final relatedGate = Completer<List<CommunityPost>>();
  bool failNextVote = false;

  static const summaryPost = CommunityPost(
    id: 501,
    title: '社区帖子摘要',
    author: '暮光闪闪',
    avatar: '',
    body: '<p>摘要内容</p>',
    plate: '综合',
    date: '2026-01-01',
  );

  static final loadedPost = CommunityPost(
    id: 501,
    title: '社区帖子完整标题',
    author: '暮光闪闪',
    authorId: 42,
    avatar: '',
    body: '<p>这是完整的社区帖子正文，用于验证交互不会重建正文。</p>',
    plate: '综合',
    date: '2026-01-01',
    score: 10,
    replies: 4,
    tags: const ['测试标签'],
    poll: ForumPoll(
      id: 77,
      kind: ForumPollKind.single,
      voterCount: 3,
      options: const [
        ForumPollOption(id: 1, label: '选项 A', voteCount: 2),
        ForumPollOption(id: 2, label: '选项 B', voteCount: 1),
      ],
    ),
  );

  @override
  Future<CommunityPost> detail(int id) => detailGate.future;

  @override
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId) =>
      highlightsGate.future;

  @override
  Future<List<CommunityPost>> relatedTopics(int topicId) => relatedGate.future;

  @override
  Future<ForumPoll> votePoll(int topicId, List<int> optionIds) async =>
      ForumPoll(
        id: 77,
        kind: ForumPollKind.single,
        voterCount: 4,
        options: const [
          ForumPollOption(id: 1, label: '选项 A', voteCount: 2),
          ForumPollOption(id: 2, label: '选项 B', voteCount: 2),
        ],
        votedOptionIds: optionIds,
      );

  @override
  Future<CommunityScore> vote(int id, {required bool positive}) async {
    if (failNextVote) {
      failNextVote = false;
      throw Exception('投票服务暂时不可用');
    }
    return CommunityScore(
      positive ? 11 : 9,
      positive ? CommunityVote.up : CommunityVote.down,
    );
  }

  @override
  Future<CommunityFavoriteState> setTopicFavorite(
    int topicId,
    bool favorite,
  ) async => CommunityFavoriteState(favorite, favorite ? 1 : 0);

  @override
  Future<void> acceptReply(int topicId, int replyId) async {}
}
