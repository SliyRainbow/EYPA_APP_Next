import 'dart:async';

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/sliver_masonry_grid.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/profile/profile_header.dart';
import 'package:eypa/features/profile/profile_screen.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:eypa/features/profile/public_profile_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/ui_dependencies.dart';

class _StubProfileRepo extends DemoProfileRepository {
  bool initialFollowing = false;
  bool initialBlocked = false;
  bool failFollow = false;

  @override
  Future<UserProfile> get(int id) async => UserProfile(
    id,
    '星野',
    '',
    '',
    '公开创作者简介',
    posts: 4,
    videoCount: 2,
    forumTopics: 1,
    followers: 10,
    isFollowing: initialFollowing,
  );

  @override
  Future<UserProfile> getMyProfile() async =>
      const UserProfile(1, 'first', '', '', '自己的简介', points: '100');

  @override
  Future<bool> isBlocked(int targetUserId) async => initialBlocked;

  @override
  Future<void> setBlocked(int targetUserId, bool blocked) async {
    initialBlocked = blocked;
  }

  @override
  Future<bool> setFollowing(int targetUserId, bool following) async {
    if (failFollow) {
      throw Exception('follow failed');
    }
    initialFollowing = following;
    return following;
  }
}

class _StubResourceRepo extends DemoResourceRepository {
  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async => PageSlice<Resource>([
    Resource(
      id: 101,
      title: '作品-${type?.name ?? 'all'}',
      cover: '',
      author: '星野',
      authorId: authorId,
      avatar: '',
      kind: type ?? ResourceKind.video,
    ),
  ], false);

  @override
  Future<List<CollectionFolder>> userCollectionFolders(int userId) async =>
      const [
        CollectionFolder(id: 9, name: '默认收藏', isDefault: true, itemCount: 1),
      ];

  @override
  Future<PageSlice<Resource>> userFavorites(
    int userId,
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) async => PageSlice<Resource>(const [], false);
}

class _MasonryResourceRepo extends DemoResourceRepository {
  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    if (page == 1) {
      return PageSlice<Resource>([
        Resource(
          id: 101,
          title: '作品-p1-${type?.name ?? 'all'}',
          cover: '',
          author: '星野',
          authorId: authorId,
          avatar: '',
          kind: type ?? ResourceKind.video,
        ),
      ], true);
    }
    return PageSlice<Resource>([
      Resource(
        id: 102,
        title: '作品-p2-${type?.name ?? 'all'}',
        cover: '',
        author: '星野',
        authorId: authorId,
        avatar: '',
        kind: type ?? ResourceKind.video,
      ),
    ], false);
  }

  @override
  Future<List<CollectionFolder>> userCollectionFolders(int userId) async =>
      const [
        CollectionFolder(id: 9, name: '默认收藏', isDefault: true, itemCount: 1),
        CollectionFolder(id: 10, name: '空收藏夹', itemCount: 0),
      ];

  @override
  Future<PageSlice<Resource>> userFavorites(
    int userId,
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) async {
    if (collectionId == 10) {
      return PageSlice<Resource>(const [], false);
    }
    return PageSlice<Resource>([
      Resource(
        id: collectionId == 9 ? 502 : 501,
        title: '收藏-${collectionId ?? 'all'}',
        cover: '',
        author: '星野',
        authorId: userId,
        avatar: '',
        kind: ResourceKind.gallery,
      ),
    ], false);
  }
}

class _StubCommunityRepo extends DemoCommunityRepository {
  @override
  Future<PageSlice<CommunityPost>> userTopics(int userId, int page) async =>
      PageSlice<CommunityPost>(const [
        CommunityPost(
          id: 201,
          title: '创作者帖子',
          author: '星野',
          authorId: 2,
          avatar: '',
          body: '帖子内容',
          plate: '讨论',
          date: '2026-12-28',
          replies: 1,
          views: 10,
        ),
      ], false);
}

class _StubCommentRepo extends DemoCommentRepository {
  @override
  Future<PageSlice<UserProfileComment>> userComments(
    int userId,
    int page,
  ) async => PageSlice<UserProfileComment>(const [
    UserProfileComment(
      id: 301,
      content: '一条评论',
      createdAt: '2026-12-28',
      articleId: 101,
      articleTitle: '作品-all',
    ),
  ], false);
}

class _GatedGrowthUserCenterRepo extends DemoUserCenterRepository {
  Completer<UserGrowthSummary>? growthGate;

  @override
  Future<UserGrowthSummary> growthSummary() {
    final gate = growthGate;
    if (gate != null) return gate.future;
    return Future.value(_sampleGrowth(signedToday: false, continueDays: 2));
  }

  @override
  Future<SignInReward> signIn() async => const SignInReward(
    signInDate: '2026-12-28',
    cycleDay: 3,
    rewardPoints: 20,
    rewardExp: 10,
    continueDays: 3,
  );
}

UserGrowthSummary _sampleGrowth({
  required bool signedToday,
  required int continueDays,
}) => UserGrowthSummary(
  currentLevel: 3,
  currentExp: 60,
  nextLevelExp: 100,
  expToNextLevel: 40,
  calendar: SignInCalendar(
    year: 2026,
    month: 12,
    daysInMonth: 31,
    todayDay: 28,
    signedToday: signedToday,
    continueDays: continueDays,
    nextRewardPoints: 20,
    nextRewardExp: 10,
  ),
);

void main() {
  group('ProfileViewModel focused ValueNotifier slices', () {
    test(
      'follow, block, and works/collection filters only notify their affected slices',
      () async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first', 'password');
        final profiles = _StubProfileRepo();
        final model = ProfileViewModel(
          profiles,
          session,
          userId: 2,
          resources: _StubResourceRepo(),
        );
        addTearDown(() {
          model.dispose();
          session.dispose();
        });

        await model.load();
        await Future<void>.delayed(Duration.zero);

        var shellTicks = 0;
        var blockTicks = 0;
        var headerTicks = 0;
        var actionErrorTicks = 0;
        var growthTicks = 0;
        var modelTicks = 0;

        model.shellListenable.addListener(() => shellTicks++);
        model.blockStateListenable.addListener(() => blockTicks++);
        model.headerStateListenable.addListener(() => headerTicks++);
        model.actionErrorListenable.addListener(() => actionErrorTicks++);
        model.growthStateListenable.addListener(() => growthTicks++);
        model.addListener(() => modelTicks++);

        // toggleFollow updates header slice only.
        expect(await model.toggleFollow(), isTrue);
        expect(model.following, isTrue);
        expect(shellTicks, 0);
        expect(blockTicks, 0);
        expect(headerTicks, greaterThan(0));
        expect(actionErrorTicks, 0);
        expect(growthTicks, 0);
        expect(modelTicks, greaterThan(0));

        final headerAfterFollow = headerTicks;

        // toggleBlock while following updates block slice and header slice (unfollows), not shell/growth.
        expect(await model.toggleBlock(), isTrue);
        expect(model.blocked, isTrue);
        expect(model.following, isFalse);
        expect(shellTicks, 0);
        expect(blockTicks, greaterThan(0));
        expect(headerTicks, greaterThan(headerAfterFollow));
        expect(actionErrorTicks, 0);
        expect(growthTicks, 0);

        final blockAfterBlock = blockTicks;
        final headerAfterBlock = headerTicks;

        // Unblocking when already not following updates block slice only (header untouched).
        expect(await model.toggleBlock(), isTrue);
        expect(model.blocked, isFalse);
        expect(shellTicks, 0);
        expect(blockTicks, greaterThan(blockAfterBlock));
        expect(headerTicks, headerAfterBlock);
        expect(actionErrorTicks, 0);
        expect(growthTicks, 0);

        final blockBeforeFilters = blockTicks;
        final headerBeforeFilters = headerTicks;
        final modelBeforeFilters = modelTicks;

        // Works and collection filters notify ChangeNotifier listeners but none of the 5 slices.
        await model.selectWorksType(ResourceKind.video);
        await model.selectWorksSort(AuthorWorkSort.views);
        await model.applyWorksKeyword('test');
        await model.selectCollectionFolder(9);
        expect(shellTicks, 0);
        expect(blockTicks, blockBeforeFilters);
        expect(headerTicks, headerBeforeFilters);
        expect(actionErrorTicks, 0);
        expect(growthTicks, 0);
        expect(modelTicks, greaterThan(modelBeforeFilters));

        // Failed follow updates actionErrorListenable without touching shell or block slices.
        profiles.failFollow = true;
        expect(await model.toggleFollow(), isFalse);
        expect(shellTicks, 0);
        expect(blockTicks, blockBeforeFilters);
        expect(actionErrorTicks, 1);
        expect(model.actionErrorListenable.value, isNotNull);
      },
    );

    test(
      'own-account growth load notifies growthStateListenable without notifying shell or block slices',
      () async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first', 'password');
        final userCenter = _GatedGrowthUserCenterRepo()
          ..growthGate = Completer<UserGrowthSummary>();
        final model = ProfileViewModel(
          _StubProfileRepo(),
          session,
          userCenter: userCenter,
        );
        addTearDown(() {
          model.dispose();
          session.dispose();
        });

        await model.load();
        expect(model.shellListenable.value.mode, ProfileShellMode.account);

        var shellTicks = 0;
        var blockTicks = 0;
        var headerTicks = 0;
        var growthTicks = 0;

        model.shellListenable.addListener(() => shellTicks++);
        model.blockStateListenable.addListener(() => blockTicks++);
        model.headerStateListenable.addListener(() => headerTicks++);
        model.growthStateListenable.addListener(() => growthTicks++);

        userCenter.growthGate!.complete(
          _sampleGrowth(signedToday: false, continueDays: 2),
        );
        await Future<void>.delayed(Duration.zero);

        expect(growthTicks, 1);
        expect(model.growthStateListenable.value.hasGrowthCard, isTrue);
        expect(shellTicks, 0);
        expect(blockTicks, 0);
        expect(headerTicks, 0);
      },
    );

    test(
      'worksFilterListenable and collectionFoldersListenable only notify on their own slice changes and reset on identity change',
      () async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first', 'password');
        final model = ProfileViewModel(
          _StubProfileRepo(),
          session,
          userId: 2,
          resources: _MasonryResourceRepo(),
        );
        addTearDown(() {
          model.dispose();
          session.dispose();
        });

        await model.load();
        await Future<void>.delayed(Duration.zero);

        var worksFilterTicks = 0;
        var foldersTicks = 0;
        model.worksFilterListenable.addListener(() => worksFilterTicks++);
        model.collectionFoldersListenable.addListener(() => foldersTicks++);

        // Unrelated mutations must not notify either tab slice.
        expect(await model.toggleFollow(), isTrue);
        expect(await model.toggleBlock(), isTrue);
        expect(worksFilterTicks, 0);
        expect(foldersTicks, 0);

        // Works filter mutations notify worksFilterListenable only.
        await model.selectWorksType(ResourceKind.video);
        await model.selectWorksSort(AuthorWorkSort.views);
        await model.applyWorksKeyword('星野');
        expect(worksFilterTicks, 3);
        expect(foldersTicks, 0);
        expect(
          model.worksFilterListenable.value,
          const ProfileWorksFilterState(
            selectedWorksType: ResourceKind.video,
            selectedWorksSort: AuthorWorkSort.views,
            worksKeyword: '星野',
          ),
        );

        // Re-applying identical filter values does not notify.
        await model.selectWorksType(ResourceKind.video);
        await model.selectWorksSort(AuthorWorkSort.views);
        await model.applyWorksKeyword('  星野  ');
        expect(worksFilterTicks, 3);

        // Collection folder load & switch notify collectionFoldersListenable only.
        await model.loadCollectionFolders();
        final foldersAfterLoad = foldersTicks;
        expect(foldersAfterLoad, greaterThan(0));
        expect(worksFilterTicks, 3);
        expect(
          model.collectionFoldersListenable.value.collectionFolders,
          hasLength(2),
        );

        await model.selectCollectionFolder(9);
        expect(foldersTicks, foldersAfterLoad + 1);
        expect(worksFilterTicks, 3);
        expect(model.collectionFoldersListenable.value.selectedFolderId, 9);
        expect(
          model.collectionFoldersListenable.value.selectedCollectionFolder?.id,
          9,
        );

        // Identity change resets both slices cleanly.
        model.onIdentityChanged();
        expect(
          model.worksFilterListenable.value,
          const ProfileWorksFilterState(
            selectedWorksType: null,
            selectedWorksSort: AuthorWorkSort.latest,
            worksKeyword: '',
          ),
        );
        expect(
          model.collectionFoldersListenable.value.collectionFolders,
          isEmpty,
        );
        expect(
          model.collectionFoldersListenable.value.selectedFolderId,
          isNull,
        );
      },
    );
  });

  group('ProfileScreen scoped rebuilds', () {
    testWidgets(
      'toggleFollow, toggleBlock, and selectWorksType do not rebuild NestedScrollView or unrelated TabBarView children',
      (tester) async {
        final profiles = _StubProfileRepo();
        final resources = _StubResourceRepo();
        final community = _StubCommunityRepo();
        final comments = _StubCommentRepo();
        final deps = testDependencies(
          profiles: profiles,
          resources: resources,
          community: community,
          comments: comments,
        );
        await deps.session.login('first', 'fixture');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        final model = ProfileViewModel(
          profiles,
          deps.session,
          userId: 2,
          resources: resources,
          community: community,
          comments: comments,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ProfileScreen(
              model: model,
              images: deps.images,
              onLogin: () {},
              onPosts: (_, _) {},
              onRelation: (_, _) {},
              onChat: (_, _, _) {},
              onSettings: () {},
              onCollections: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Visit Posts and Comments tabs so they mount and stay alive in TabBarView,
        // then return to Works.
        await tester.tap(find.byKey(const ValueKey('profile-tab-posts')));
        await tester.pumpAndSettle();
        expect(find.byType(PublicProfileForumPostsTab), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('profile-tab-comments')));
        await tester.pumpAndSettle();
        expect(find.byType(PublicProfileCommentsTab), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('profile-tab-works')));
        await tester.pumpAndSettle();

        final nestedBefore = tester.widget<NestedScrollView>(
          find.byType(NestedScrollView),
        );
        final tabBarBefore = tester.widget<TabBar>(
          find.byKey(const ValueKey('profile-public-tab-bar')),
        );
        final tabBarViewBefore = tester.widget<TabBarView>(
          find.byType(TabBarView),
        );
        final postsTabBefore = tester.widget<PublicProfileForumPostsTab>(
          find.byType(PublicProfileForumPostsTab, skipOffstage: false),
        );
        final commentsTabBefore = tester.widget<PublicProfileCommentsTab>(
          find.byType(PublicProfileCommentsTab, skipOffstage: false),
        );

        // 1. toggleFollow() updates header follow button without rebuilding NestedScrollView or tabs.
        expect(find.text('关注'), findsOneWidget);
        await model.toggleFollow();
        await tester.pump();

        expect(find.text('已关注'), findsOneWidget);
        expect(
          identical(
            tester.widget<NestedScrollView>(find.byType(NestedScrollView)),
            nestedBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<TabBar>(
              find.byKey(const ValueKey('profile-public-tab-bar')),
            ),
            tabBarBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<TabBarView>(find.byType(TabBarView)),
            tabBarViewBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PublicProfileForumPostsTab>(
              find.byType(PublicProfileForumPostsTab, skipOffstage: false),
            ),
            postsTabBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PublicProfileCommentsTab>(
              find.byType(PublicProfileCommentsTab, skipOffstage: false),
            ),
            commentsTabBefore,
          ),
          isTrue,
        );

        // 2. toggleBlock() updates AppBar block icon and unfollows without rebuilding NestedScrollView or tabs.
        expect(find.byTooltip('拉黑用户'), findsOneWidget);
        await model.toggleBlock();
        await tester.pump();

        expect(find.byTooltip('解除拉黑'), findsOneWidget);
        expect(find.text('关注'), findsOneWidget);
        expect(
          identical(
            tester.widget<NestedScrollView>(find.byType(NestedScrollView)),
            nestedBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<TabBar>(
              find.byKey(const ValueKey('profile-public-tab-bar')),
            ),
            tabBarBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<TabBarView>(find.byType(TabBarView)),
            tabBarViewBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PublicProfileForumPostsTab>(
              find.byType(PublicProfileForumPostsTab, skipOffstage: false),
            ),
            postsTabBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PublicProfileCommentsTab>(
              find.byType(PublicProfileCommentsTab, skipOffstage: false),
            ),
            commentsTabBefore,
          ),
          isTrue,
        );

        // 3. selectWorksType() updates works filter without rebuilding NestedScrollView, ProfileHeader, or unrelated tabs.
        final headerBeforeFilter = tester.widget<ProfileHeader>(
          find.byType(ProfileHeader),
        );
        await model.selectWorksType(ResourceKind.video);
        await tester.pumpAndSettle();

        final videoChip = tester.widget<ChoiceChip>(
          find.byKey(const ValueKey('profile-works-type-video')),
        );
        expect(videoChip.selected, isTrue);
        expect(
          identical(
            tester.widget<NestedScrollView>(find.byType(NestedScrollView)),
            nestedBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<ProfileHeader>(find.byType(ProfileHeader)),
            headerBeforeFilter,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<TabBar>(
              find.byKey(const ValueKey('profile-public-tab-bar')),
            ),
            tabBarBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<TabBarView>(find.byType(TabBarView)),
            tabBarViewBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PublicProfileForumPostsTab>(
              find.byType(PublicProfileForumPostsTab, skipOffstage: false),
            ),
            postsTabBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PublicProfileCommentsTab>(
              find.byType(PublicProfileCommentsTab, skipOffstage: false),
            ),
            commentsTabBefore,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'own-account growth load updates growth card without rebuilding RefreshIndicator or ProfileHeader',
      (tester) async {
        final profiles = _StubProfileRepo();
        final userCenter = _GatedGrowthUserCenterRepo()
          ..growthGate = Completer<UserGrowthSummary>();
        final deps = testDependencies(
          profiles: profiles,
          userCenter: userCenter,
        );
        await deps.session.login('first', 'fixture');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        final model = ProfileViewModel(
          profiles,
          deps.session,
          userCenter: userCenter,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ProfileScreen(
              model: model,
              images: deps.images,
              onLogin: () {},
              onPosts: (_, _) {},
              onRelation: (_, _) {},
              onChat: (_, _, _) {},
              onSettings: () {},
              onCollections: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('立即签到'), findsNothing);
        final refreshBefore = tester.widget<RefreshIndicator>(
          find.byType(RefreshIndicator),
        );
        final headerBefore = tester.widget<ProfileHeader>(
          find.byType(ProfileHeader),
        );

        userCenter.growthGate!.complete(
          _sampleGrowth(signedToday: false, continueDays: 2),
        );
        await tester.pumpAndSettle();

        expect(find.text('立即签到'), findsOneWidget);
        expect(
          identical(
            tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)),
            refreshBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<ProfileHeader>(find.byType(ProfileHeader)),
            headerBefore,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'kept-alive PublicProfileWorksTab and PublicProfileCollectionsTab masonry grids do not rebuild on unrelated ProfileViewModel notifications',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final profiles = _StubProfileRepo();
        final resources = _MasonryResourceRepo();
        final deps = testDependencies(
          profiles: profiles,
          resources: resources,
          community: _StubCommunityRepo(),
          comments: _StubCommentRepo(),
        );
        await deps.session.login('first', 'fixture');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        final model = ProfileViewModel(
          profiles,
          deps.session,
          userId: 2,
          resources: resources,
          community: _StubCommunityRepo(),
          comments: _StubCommentRepo(),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ProfileScreen(
              model: model,
              images: deps.images,
              onLogin: () {},
              onPosts: (_, _) {},
              onRelation: (_, _) {},
              onChat: (_, _, _) {},
              onSettings: () {},
              onCollections: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Mount Collections tab so both masonry tabs stay alive, then return to Works.
        await tester.tap(find.byKey(const ValueKey('profile-tab-collections')));
        await tester.pumpAndSettle();
        expect(find.text('收藏-all'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('profile-tab-works')));
        await tester.pumpAndSettle();
        expect(find.text('作品-p1-all'), findsOneWidget);

        final worksScrollFinder = find.descendant(
          of: find.byType(PublicProfileWorksTab, skipOffstage: false),
          matching: find.byType(CustomScrollView, skipOffstage: false),
        );
        final worksGridFinder = find.descendant(
          of: find.byType(PublicProfileWorksTab, skipOffstage: false),
          matching: find.byType(SliverMasonryGrid, skipOffstage: false),
        );
        final collectionsScrollFinder = find.descendant(
          of: find.byType(PublicProfileCollectionsTab, skipOffstage: false),
          matching: find.byType(CustomScrollView, skipOffstage: false),
        );
        final collectionsGridFinder = find.descendant(
          of: find.byType(PublicProfileCollectionsTab, skipOffstage: false),
          matching: find.byType(SliverMasonryGrid, skipOffstage: false),
        );

        final worksScrollBefore = tester.widget<CustomScrollView>(
          worksScrollFinder,
        );
        final worksGridBefore = tester.widget<SliverMasonryGrid>(
          worksGridFinder,
        );
        final collectionsScrollBefore = tester.widget<CustomScrollView>(
          collectionsScrollFinder,
        );
        final collectionsGridBefore = tester.widget<SliverMasonryGrid>(
          collectionsGridFinder,
        );

        // 1. Follow toggle must NOT rebuild either tab's CustomScrollView or SliverMasonryGrid.
        await model.toggleFollow();
        await tester.pump();
        expect(find.text('已关注'), findsOneWidget);
        expect(
          identical(
            tester.widget<CustomScrollView>(worksScrollFinder),
            worksScrollBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SliverMasonryGrid>(worksGridFinder),
            worksGridBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<CustomScrollView>(collectionsScrollFinder),
            collectionsScrollBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SliverMasonryGrid>(collectionsGridFinder),
            collectionsGridBefore,
          ),
          isTrue,
        );

        // 2. Block toggle must NOT rebuild either tab's CustomScrollView or SliverMasonryGrid.
        await model.toggleBlock();
        await tester.pump();
        expect(find.byTooltip('解除拉黑'), findsOneWidget);
        expect(
          identical(
            tester.widget<CustomScrollView>(worksScrollFinder),
            worksScrollBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SliverMasonryGrid>(worksGridFinder),
            worksGridBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<CustomScrollView>(collectionsScrollFinder),
            collectionsScrollBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SliverMasonryGrid>(collectionsGridFinder),
            collectionsGridBefore,
          ),
          isTrue,
        );

        // 3. Works filter change updates works tab & pagination without rebuilding sibling Collections tab.
        await model.selectWorksType(ResourceKind.video);
        await tester.pumpAndSettle();
        expect(find.text('作品-p1-video'), findsOneWidget);
        expect(
          identical(
            tester.widget<CustomScrollView>(collectionsScrollFinder),
            collectionsScrollBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SliverMasonryGrid>(collectionsGridFinder),
            collectionsGridBefore,
          ),
          isTrue,
        );

        // Works masonry pagination still loads page 2 cleanly.
        await model.works.loadNext();
        await tester.pumpAndSettle();
        expect(model.works.items.map((r) => r.id).toList(), [101, 102]);
        expect(find.text('作品-p2-video'), findsOneWidget);

        // 4. Switching collection folder updates Collections tab without rebuilding sibling Works tab.
        final worksScrollAfterPagination = tester.widget<CustomScrollView>(
          worksScrollFinder,
        );
        final worksGridAfterPagination = tester.widget<SliverMasonryGrid>(
          worksGridFinder,
        );

        await tester.tap(find.byKey(const ValueKey('profile-tab-collections')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('profile-collection-folder-9')),
        );
        await tester.pumpAndSettle();
        expect(find.text('收藏-9'), findsOneWidget);
        expect(
          identical(
            tester.widget<CustomScrollView>(worksScrollFinder),
            worksScrollAfterPagination,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SliverMasonryGrid>(worksGridFinder),
            worksGridAfterPagination,
          ),
          isTrue,
        );

        // Switching to empty folder updates scoped empty-state message cleanly.
        await tester.tap(
          find.byKey(const ValueKey('profile-collection-folder-10')),
        );
        await tester.pumpAndSettle();
        expect(find.text('该收藏夹还没有作品'), findsOneWidget);
      },
    );
  });
}
