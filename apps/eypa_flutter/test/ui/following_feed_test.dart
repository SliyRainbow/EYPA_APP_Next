import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/following_feed.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/discover/discover_screen.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _TrackingFollowingResourceRepository extends DemoResourceRepository {
  _TrackingFollowingResourceRepository({
    this.items = const [],
    this.followingAnyone = true,
    this.creators = const [],
  });

  List<FollowingFeedItem> items;
  bool followingAnyone;
  List<SuggestedCreator> creators;
  final followingSourcesRequested = <FollowingFeedSource>[];
  int suggestionsCalls = 0;
  int recommendationsCalls = 0;
  int latestCalls = 0;

  @override
  Future<PageSlice<Resource>> recommendations(int page, {required int seed}) {
    recommendationsCalls++;
    return super.recommendations(page, seed: seed);
  }

  @override
  Future<PageSlice<Resource>> latestFeed(int page) {
    latestCalls++;
    return super.latestFeed(page);
  }

  @override
  Future<FollowingFeedPage> followingFeed(
    int page, {
    FollowingFeedSource source = FollowingFeedSource.all,
  }) async {
    followingSourcesRequested.add(source);
    if (page > 1) {
      return FollowingFeedPage(
        const [],
        false,
        followingAnyone: followingAnyone,
      );
    }
    final filtered = items.where((item) {
      return switch (source) {
        FollowingFeedSource.all => true,
        FollowingFeedSource.content => item is FollowingContentItem,
        FollowingFeedSource.forumTopic => item is FollowingForumTopicItem,
      };
    });
    return FollowingFeedPage(filtered, false, followingAnyone: followingAnyone);
  }

  @override
  Future<List<SuggestedCreator>> suggestedCreators({int size = 8}) async {
    suggestionsCalls++;
    return creators.take(size.clamp(1, 24)).toList(growable: false);
  }
}

class _TrackingProfileRepository extends DemoProfileRepository {
  final followCalls = <({int id, bool active})>[];

  @override
  Future<bool> setFollowing(int id, bool active) async {
    followCalls.add((id: id, active: active));
    return active;
  }
}

void _setPhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'Following tab switches source filter chips (全部/作品/帖子) and opens forum topic detail on tap',
    (tester) async {
      _setPhoneSize(tester);
      final sampleResource = DemoResourceRepository.resources.first;
      final sampleTopic = FollowingForumTopicItem(
        topic: const CommunityPost(
          id: 501,
          title: '如何制作氛围感原声配乐',
          author: '声景工坊',
          authorId: 202,
          avatar: '',
          body: '从采样到混响的空间感处理经验分享。',
          plate: '音乐交流',
          boardSlug: 'music-talk',
          date: '2026-04-02 20:00',
          replies: 15,
          views: 320,
          favorites: 11,
        ),
        publishedAt: '2026-04-02 20:00',
        excerpt: '从采样到混响的空间感处理经验分享。',
        favorited: true,
      );

      final repo = _TrackingFollowingResourceRepository(
        items: [
          FollowingContentItem(
            content: sampleResource,
            publishedAt: sampleResource.date,
          ),
          sampleTopic,
        ],
      );
      final profiles = _TrackingProfileRepository();
      final deps = testDependencies(resources: repo, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final model = DiscoverViewModel(
        repo,
        profiles: profiles,
        session: deps.session,
      );
      addTearDown(model.dispose);

      CommunityPost? openedTopic;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
              openTopic: (post) => openedTopic = post,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Following tab.
      await tester.tap(find.text('关注'));
      await tester.pumpAndSettle();

      expect(repo.followingSourcesRequested, [FollowingFeedSource.all]);
      expect(
        find.byKey(const ValueKey('following-filter-all')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-filter-content')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-filter-forumTopic')),
        findsOneWidget,
      );

      // Both content card and forum topic card render.
      expect(
        find.byKey(ValueKey('following-content-card-${sampleResource.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-topic-card-501')),
        findsOneWidget,
      );
      expect(find.text('如何制作氛围感原声配乐'), findsOneWidget);
      expect(find.text('音乐交流'), findsOneWidget);
      expect(find.text('从采样到混响的空间感处理经验分享。'), findsOneWidget);

      // Switch to 作品 (CONTENT).
      await tester.tap(find.byKey(const ValueKey('following-filter-content')));
      await tester.pumpAndSettle();
      expect(repo.followingSourcesRequested.last, FollowingFeedSource.content);
      expect(
        find.byKey(ValueKey('following-content-card-${sampleResource.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-topic-card-501')),
        findsNothing,
      );

      // Switch to 帖子 (FORUM_TOPIC).
      await tester.tap(
        find.byKey(const ValueKey('following-filter-forumTopic')),
      );
      await tester.pumpAndSettle();
      expect(
        repo.followingSourcesRequested.last,
        FollowingFeedSource.forumTopic,
      );
      expect(
        find.byKey(const ValueKey('following-topic-card-501')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('following-content-card-${sampleResource.id}')),
        findsNothing,
      );

      // Tapping forum topic card navigates to topic detail.
      await tester.tap(find.byKey(const ValueKey('following-topic-card-501')));
      await tester.pumpAndSettle();
      expect(openedTopic, isNotNull);
      expect(openedTopic!.id, 501);
      expect(openedTopic!.title, '如何制作氛围感原声配乐');

      // Switching back to 最新 and 推荐 still works unaffected.
      final latestBefore = repo.latestCalls;
      await tester.tap(find.text('最新'));
      await tester.pumpAndSettle();
      expect(repo.latestCalls, greaterThan(latestBefore));

      final recBefore = repo.recommendationsCalls;
      await tester.tap(find.text('推荐').last);
      await tester.pumpAndSettle();
      expect(repo.recommendationsCalls, greaterThan(recBefore));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Following empty state shows suggested creators when followingAnyone is false, toggles Follow/Unfollow, and refreshes feed',
    (tester) async {
      _setPhoneSize(tester);
      final newWork = DemoResourceRepository.resources.first;
      final repo = _TrackingFollowingResourceRepository(
        items: const [],
        followingAnyone: false,
        creators: const [
          SuggestedCreator(
            id: 301,
            displayName: '星野画师',
            bio: '原创插画与幕后分享',
            level: 5,
            works: 12,
            likes: 480,
          ),
        ],
      );
      final profiles = _TrackingProfileRepository();
      final deps = testDependencies(resources: repo, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final model = DiscoverViewModel(
        repo,
        profiles: profiles,
        session: deps.session,
      );
      addTearDown(model.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
              openTopic: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('关注'));
      await tester.pumpAndSettle();

      expect(find.text('还没有关注任何创作者'), findsOneWidget);
      expect(find.text('推荐关注的创作者'), findsOneWidget);
      expect(find.text('星野画师'), findsOneWidget);
      expect(find.text('12 作品 · 480 获赞'), findsOneWidget);
      expect(repo.suggestionsCalls, 1);

      // Tap Follow -> toggles to 已关注.
      await tester.tap(
        find.byKey(const ValueKey('suggested-creator-follow-301')),
      );
      await tester.pumpAndSettle();
      expect(profiles.followCalls, [(id: 301, active: true)]);
      expect(find.text('已关注'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('following-refresh-after-follow')),
        findsOneWidget,
      );

      // Tap again -> toggles back to 关注.
      await tester.tap(
        find.byKey(const ValueKey('suggested-creator-follow-301')),
      );
      await tester.pumpAndSettle();
      expect(profiles.followCalls.last, (id: 301, active: false));

      // Follow again and refresh to load newly followed creator's feed.
      await tester.tap(
        find.byKey(const ValueKey('suggested-creator-follow-301')),
      );
      await tester.pumpAndSettle();

      repo.followingAnyone = true;
      repo.items = [
        FollowingContentItem(content: newWork, publishedAt: newWork.date),
      ];
      await tester.tap(
        find.byKey(const ValueKey('following-refresh-after-follow')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(ValueKey('following-content-card-${newWork.id}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Following empty state shows secondary discovery prompt when followingAnyone is true but no recent items',
    (tester) async {
      _setPhoneSize(tester);
      final repo = _TrackingFollowingResourceRepository(
        items: const [],
        followingAnyone: true,
        creators: const [
          SuggestedCreator(
            id: 401,
            displayName: '电音制作人',
            bio: '合成器作品每周更新',
            level: 4,
            works: 7,
            likes: 190,
          ),
        ],
      );
      final profiles = _TrackingProfileRepository();
      final deps = testDependencies(resources: repo, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final model = DiscoverViewModel(
        repo,
        profiles: profiles,
        session: deps.session,
      );
      addTearDown(model.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverScreen(
              model: model,
              images: deps.images,
              openResource: (_) {},
              openTopic: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('关注'));
      await tester.pumpAndSettle();

      expect(find.text('关注的创作者最近还没有发布新动态'), findsOneWidget);
      expect(find.text('发现更多创作者'), findsOneWidget);
      expect(find.text('电音制作人'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
