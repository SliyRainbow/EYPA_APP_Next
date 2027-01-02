import 'dart:async';

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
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
  });
}
