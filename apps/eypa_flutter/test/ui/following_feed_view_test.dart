import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/following_feed.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/repositories/profile_repository.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/features/discover/following_feed_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _ScopedFollowingResourceRepository extends DemoResourceRepository {
  _ScopedFollowingResourceRepository({this.items = const []});

  List<FollowingFeedItem> items;
  bool followingAnyone = true;
  List<SuggestedCreator> creators = const [];

  @override
  Future<FollowingFeedPage> followingFeed(
    int page, {
    FollowingFeedSource source = FollowingFeedSource.all,
    int? authorId,
  }) async {
    if (page > 1) {
      return FollowingFeedPage(
        const [],
        false,
        followingAnyone: followingAnyone,
      );
    }
    final normalizedAuthorId = authorId != null && authorId > 0
        ? authorId
        : null;
    final filtered = items.where((item) {
      if (normalizedAuthorId != null && item.authorId != normalizedAuthorId) {
        return false;
      }
      return switch (source) {
        FollowingFeedSource.all => true,
        FollowingFeedSource.content => item is FollowingContentItem,
        FollowingFeedSource.forumTopic => item is FollowingForumTopicItem,
      };
    });
    return FollowingFeedPage(filtered, false, followingAnyone: followingAnyone);
  }

  @override
  Future<List<SuggestedCreator>> suggestedCreators({int size = 8}) async =>
      creators.take(size.clamp(1, 24)).toList(growable: false);
}

class _ScopedFollowingProfileRepository extends DemoProfileRepository {
  List<UserProfile> followingUsers = const [];

  @override
  Future<PageSlice<UserProfile>> relations(
    int id,
    int page,
    UserRelation relation,
  ) async {
    if (relation == UserRelation.following) {
      return PageSlice(page == 1 ? followingUsers : const [], false);
    }
    return super.relations(id, page, relation);
  }

  @override
  Future<bool> setFollowing(int id, bool active) async => active;
}

void _setPhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

ListenableBuilder _findFollowingListenableBuilder(WidgetTester tester) =>
    tester.widget<ListenableBuilder>(
      find
          .descendant(
            of: find.byType(FollowingFeedView),
            matching: find.byType(ListenableBuilder),
          )
          .first,
    );

void main() {
  testWidgets(
    'FollowingFeedView ignores unrelated DiscoverViewModel updates and rebuilds on following metadata and feed updates',
    (tester) async {
      _setPhoneSize(tester);
      final sampleResource = DemoResourceRepository.resources.first;
      final secondResource = DemoResourceRepository.resources[1];
      final sampleTopic = FollowingForumTopicItem(
        topic: const CommunityPost(
          id: 701,
          title: '关注流局部更新测试帖子',
          author: '测试作者',
          authorId: 202,
          avatar: '',
          body: '用于验证关注流局部刷新的帖子内容。',
          plate: '综合讨论',
          boardSlug: 'general',
          date: '2026-04-05 10:00',
          replies: 3,
          views: 42,
          favorites: 2,
        ),
        publishedAt: '2026-04-05 10:00',
        excerpt: '用于验证关注流局部刷新的帖子内容。',
      );
      const authorProfile = UserProfile(
        202,
        '测试作者',
        '',
        '',
        '活跃创作者',
        level: 4,
        followers: 10,
        following: 2,
      );

      final repo = _ScopedFollowingResourceRepository(
        items: [
          FollowingContentItem(
            content: sampleResource,
            publishedAt: sampleResource.date,
          ),
          sampleTopic,
        ],
      );
      final profiles = _ScopedFollowingProfileRepository();
      final deps = testDependencies(resources: repo, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final model = DiscoverViewModel(
        repo,
        profiles: profiles,
        session: deps.session,
      );
      addTearDown(model.dispose);
      await model.refreshFollowing(discard: true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FollowingFeedView(
              model: model,
              images: deps.images,
              onOpenResource: (_) {},
              onOpenTopic: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(ValueKey('following-content-card-${sampleResource.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-topic-card-701')),
        findsOneWidget,
      );

      final initialScrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      final initialListenable = _findFollowingListenableBuilder(
        tester,
      ).listenable;

      // Unrelated DiscoverViewModel notifications must not rebuild FollowingFeedView.
      await model.loadSections();
      await model.loadTrendingTerms(force: true);
      await model.updateSearchMeta('demo');
      model.setSearchQuery('flutter');
      await model.refresh(category: ResourceKind.video.index);
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.widget<CustomScrollView>(find.byType(CustomScrollView)),
          initialScrollView,
        ),
        isTrue,
      );
      expect(
        identical(
          _findFollowingListenableBuilder(tester).listenable,
          initialListenable,
        ),
        isTrue,
      );

      // Following metadata change: loading following authors rebuilds and shows author strip.
      profiles.followingUsers = [authorProfile];
      await model.loadFollowingAuthors(force: true);
      await tester.pumpAndSettle();

      final afterAuthorsScrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(identical(afterAuthorsScrollView, initialScrollView), isFalse);
      expect(
        find.byKey(const ValueKey('following-author-strip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-author-202')),
        findsOneWidget,
      );

      // Following metadata change: switching source filter rebuilds and filters items.
      await model.setFollowingSource(FollowingFeedSource.content);
      await tester.pumpAndSettle();

      final afterSourceScrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(identical(afterSourceScrollView, afterAuthorsScrollView), isFalse);
      expect(
        find.byKey(ValueKey('following-content-card-${sampleResource.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('following-topic-card-701')),
        findsNothing,
      );

      // Following feed item update rebuilds and renders new items.
      repo.items = [
        FollowingContentItem(
          content: secondResource,
          publishedAt: secondResource.date,
        ),
      ];
      await model.followingItems.refresh(discard: true);
      await tester.pumpAndSettle();

      expect(
        find.byKey(ValueKey('following-content-card-${secondResource.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('following-content-card-${sampleResource.id}')),
        findsNothing,
      );

      // Following metadata change: empty state + suggested creators + follow toggle.
      repo.items = const [];
      repo.followingAnyone = false;
      repo.creators = const [
        SuggestedCreator(
          id: 801,
          displayName: '新锐画师',
          bio: '插画创作者',
          level: 3,
          works: 5,
          likes: 88,
        ),
      ];
      await model.refreshFollowing(discard: true);
      await tester.pumpAndSettle();

      expect(find.text('还没有关注任何创作者'), findsOneWidget);
      expect(find.text('新锐画师'), findsOneWidget);

      await model.toggleFollowSuggestedCreator(801);
      await tester.pumpAndSettle();
      expect(find.text('已关注'), findsOneWidget);

      // Session logout notifies followingMetaListenable and clears following metadata.
      await deps.session.logout();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('following-author-strip')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FollowingFeedView memoizes merged listenable across rebuilds and swaps it when model changes',
    (tester) async {
      _setPhoneSize(tester);
      final firstResource = DemoResourceRepository.resources.first;
      final secondResource = DemoResourceRepository.resources[1];

      final repoA = _ScopedFollowingResourceRepository(
        items: [
          FollowingContentItem(
            content: firstResource,
            publishedAt: firstResource.date,
          ),
        ],
      );
      final repoB = _ScopedFollowingResourceRepository(
        items: [
          FollowingContentItem(
            content: secondResource,
            publishedAt: secondResource.date,
          ),
        ],
      );
      final depsA = testDependencies(resources: repoA);
      final depsB = testDependencies(resources: repoB);
      addTearDown(depsA.dispose);
      addTearDown(depsB.dispose);
      await depsA.session.authorize();
      await depsB.session.authorize();

      final modelA = DiscoverViewModel(
        repoA,
        profiles: depsA.profiles,
        session: depsA.session,
      );
      final modelB = DiscoverViewModel(
        repoB,
        profiles: depsB.profiles,
        session: depsB.session,
      );
      addTearDown(modelA.dispose);
      addTearDown(modelB.dispose);
      await modelA.refreshFollowing(discard: true);
      await modelB.refreshFollowing(discard: true);

      final activeModel = ValueNotifier<DiscoverViewModel>(modelA);
      final headerLabel = ValueNotifier<String>('header-1');
      addTearDown(activeModel.dispose);
      addTearDown(headerLabel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<DiscoverViewModel>(
              valueListenable: activeModel,
              builder: (context, model, _) => ValueListenableBuilder<String>(
                valueListenable: headerLabel,
                builder: (context, label, _) => FollowingFeedView(
                  model: model,
                  images: depsA.images,
                  header: Text(label),
                  onOpenResource: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialListenable = _findFollowingListenableBuilder(
        tester,
      ).listenable;

      // Rebuilding FollowingFeedView with the same model preserves the memoized listenable.
      headerLabel.value = 'header-2';
      await tester.pumpAndSettle();
      expect(find.text('header-2'), findsOneWidget);
      expect(
        identical(
          _findFollowingListenableBuilder(tester).listenable,
          initialListenable,
        ),
        isTrue,
      );

      // Swapping to a new model creates a new merged listenable and detaches from the old model.
      activeModel.value = modelB;
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('following-content-card-${secondResource.id}')),
        findsOneWidget,
      );

      final swappedListenable = _findFollowingListenableBuilder(
        tester,
      ).listenable;
      expect(identical(swappedListenable, initialListenable), isFalse);

      final scrollViewAfterSwap = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );

      // Updating the old model does not rebuild FollowingFeedView.
      await modelA.setFollowingSource(FollowingFeedSource.forumTopic);
      await tester.pumpAndSettle();
      expect(
        identical(
          tester.widget<CustomScrollView>(find.byType(CustomScrollView)),
          scrollViewAfterSwap,
        ),
        isTrue,
      );

      // Updating the new model rebuilds FollowingFeedView.
      await modelB.setFollowingSource(FollowingFeedSource.forumTopic);
      await tester.pumpAndSettle();
      expect(
        identical(
          tester.widget<CustomScrollView>(find.byType(CustomScrollView)),
          scrollViewAfterSwap,
        ),
        isFalse,
      );
      expect(
        find.byKey(ValueKey('following-content-card-${secondResource.id}')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
