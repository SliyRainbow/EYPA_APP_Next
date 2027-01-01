import 'package:eypa/app/app_router.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/components/sliver_masonry_grid.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/mall/shopfront_screen.dart';
import 'package:eypa/features/profile/profile_screen.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:eypa/features/resources/resource_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _StubProfileRepo extends DemoProfileRepository {
  _StubProfileRepo(this.profiles);

  final Map<int, UserProfile> profiles;

  @override
  Future<UserProfile> get(int id) async =>
      profiles[id] ?? UserProfile(id, '用户$id', '', '', '简介');

  @override
  Future<UserProfile> getMyProfile() => get(1);
}

class _StubResourceRepo extends DemoResourceRepository {
  int authorPostsCalls = 0;
  int userFavoritesCalls = 0;
  int userFoldersCalls = 0;
  int? lastFavoriteFolderId;
  final List<ResourceKind?> authorPostsTypes = [];
  final List<AuthorWorkSort> authorPostsSorts = [];
  final List<String?> authorPostsKeywords = [];
  bool failAuthorPosts = false;
  List<Resource> works = const [];
  List<CollectionFolder> folders = const [];
  Map<int?, List<Resource>> favoritesByFolder = const {};

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    authorPostsCalls++;
    authorPostsTypes.add(type);
    authorPostsSorts.add(sort);
    authorPostsKeywords.add(keyword);
    if (failAuthorPosts) throw Exception('作品加载失败');
    final normalized = keyword?.trim().toLowerCase() ?? '';
    final filtered = works
        .where(
          (item) =>
              (type == null || item.kind == type) &&
              (normalized.isEmpty ||
                  item.title.toLowerCase().contains(normalized) ||
                  item.tags.any((t) => t.toLowerCase().contains(normalized))),
        )
        .toList();
    switch (sort) {
      case AuthorWorkSort.latest:
        break;
      case AuthorWorkSort.views:
        filtered.sort((a, b) => b.views.compareTo(a.views));
      case AuthorWorkSort.likes:
        filtered.sort((a, b) => b.likes.compareTo(a.likes));
    }
    return PageSlice(page == 1 ? filtered : const [], false);
  }

  @override
  Future<List<CollectionFolder>> userCollectionFolders(int userId) async {
    userFoldersCalls++;
    return folders;
  }

  @override
  Future<PageSlice<Resource>> userFavorites(
    int userId,
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) async {
    userFavoritesCalls++;
    lastFavoriteFolderId = collectionId;
    final list = favoritesByFolder[collectionId] ?? const [];
    return PageSlice(page == 1 ? list : const [], false);
  }
}

class _StubCommunityRepo extends DemoCommunityRepository {
  int userTopicsCalls = 0;
  bool failUserTopics = false;
  List<CommunityPost> topics = const [];

  @override
  Future<PageSlice<CommunityPost>> userTopics(int userId, int page) async {
    userTopicsCalls++;
    if (failUserTopics) throw Exception('帖子加载失败');
    return PageSlice(page == 1 ? topics : const [], false);
  }
}

class _StubCommentRepo extends DemoCommentRepository {
  int userCommentsCalls = 0;
  bool failUserComments = false;
  List<UserProfileComment> items = const [];

  @override
  Future<PageSlice<UserProfileComment>> userComments(
    int userId,
    int page,
  ) async {
    userCommentsCalls++;
    if (failUserComments) throw Exception('评论加载失败');
    return PageSlice(page == 1 ? items : const [], false);
  }
}

Resource _resource(
  int id,
  String title, {
  ResourceKind kind = ResourceKind.video,
}) => Resource(
  id: id,
  title: title,
  cover: '',
  author: '创作者A',
  authorId: 2,
  avatar: '',
  kind: kind,
);

CommunityPost _topic(int id, String title) => CommunityPost(
  id: id,
  title: title,
  author: '创作者A',
  authorId: 2,
  avatar: '',
  body: '帖子正文内容',
  plate: '交流讨论',
  date: '2026-12-20 10:00',
  replies: 4,
  views: 66,
);

UserProfileComment _comment(int id, String content, String articleTitle) =>
    UserProfileComment(
      id: id,
      content: content,
      createdAt: '2026-12-20 18:00',
      articleId: 500 + id,
      articleTitle: articleTitle,
      articleKind: ResourceKind.music,
      articleAuthorName: '作者甲',
      likeCount: 7,
    );

void main() {
  testWidgets(
    'public profile renders 4 sticky tabs, lazily loads each tab, supports folder filter, header forum tap, and item taps',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final session = deps.session;
      final images = deps.images;

      final profiles = _StubProfileRepo({
        2: const UserProfile(
          2,
          '创作者A',
          '',
          '',
          '这是创作者简介',
          posts: 1,
          forumTopics: 3,
          followers: 10,
          following: 5,
        ),
      });
      final resources = _StubResourceRepo()
        ..works = [_resource(10, '作者原创动画')]
        ..folders = const [
          CollectionFolder(
            id: 77,
            name: '精选音乐',
            visibility: CollectionVisibility.publicCollection,
            itemCount: 1,
          ),
        ]
        ..favoritesByFolder = {
          null: [_resource(20, '全部公开收藏作品')],
          77: [_resource(21, '精选音乐收藏作品')],
        };
      final community = _StubCommunityRepo()..topics = [_topic(30, '创作者论坛帖子')];
      final comments = _StubCommentRepo()
        ..items = [_comment(40, '这首曲子太好听了', '星光协奏曲')];

      Resource? openedResource;
      CommunityPost? openedTopic;

      final model = ProfileViewModel(
        profiles,
        session,
        userId: 2,
        resources: resources,
        community: community,
        comments: comments,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            model: model,
            images: images,
            onLogin: () {},
            onPosts: (_, _) {},
            onRelation: (_, _) {},
            onChat: (_, _, _) {},
            onSettings: () {},
            onCollections: () {},
            onOpenResource: (item) => openedResource = item,
            onOpenTopic: (post) => openedTopic = post,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // All 4 tabs visible, Works loaded lazily first; other tabs not fetched yet.
      expect(
        find.byKey(const ValueKey('profile-public-tab-bar')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('profile-tab-works')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-tab-posts')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('profile-tab-collections')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('profile-tab-comments')),
        findsOneWidget,
      );

      expect(resources.authorPostsCalls, 1);
      expect(community.userTopicsCalls, 0);
      expect(resources.userFavoritesCalls, 0);
      expect(comments.userCommentsCalls, 0);
      expect(find.text('作者原创动画'), findsOneWidget);

      await tester.tap(find.text('作者原创动画'));
      await tester.pumpAndSettle();
      expect(openedResource?.id, 10);

      // Tapping forum topic count in ProfileHeader switches to Forum Posts tab.
      await tester.tap(
        find.byKey(const ValueKey('profile-header-forum-topics')),
      );
      await tester.pumpAndSettle();
      expect(community.userTopicsCalls, 1);
      expect(find.text('创作者论坛帖子'), findsOneWidget);

      await tester.tap(find.text('创作者论坛帖子'));
      await tester.pumpAndSettle();
      expect(openedTopic?.id, 30);

      // Switch to Public Collections tab and filter by folder.
      await tester.tap(find.byKey(const ValueKey('profile-tab-collections')));
      await tester.pumpAndSettle();
      expect(resources.userFoldersCalls, 1);
      expect(resources.userFavoritesCalls, 1);
      expect(find.text('全部公开收藏作品'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('profile-collection-folder-77')),
      );
      await tester.pumpAndSettle();
      expect(resources.lastFavoriteFolderId, 77);
      expect(find.text('精选音乐收藏作品'), findsOneWidget);

      // Switch to Comments tab and tap comment to open target article.
      await tester.tap(find.byKey(const ValueKey('profile-tab-comments')));
      await tester.pumpAndSettle();
      expect(comments.userCommentsCalls, 1);
      expect(find.text('这首曲子太好听了'), findsOneWidget);
      expect(find.text('星光协奏曲'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('2026-12-20 18:00'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-comment-40')));
      await tester.pumpAndSettle();
      expect(openedResource?.id, 540);
      expect(openedResource?.title, '星光协奏曲');
    },
  );

  testWidgets(
    'restricted account hides all public content tabs and shows restricted notice',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final session = deps.session;
      final images = deps.images;

      final profiles = _StubProfileRepo({
        9: const UserProfile(
          9,
          '受限用户',
          '',
          '',
          '',
          standing: 'BANNED',
          forumTopics: 4,
        ),
      });
      final resources = _StubResourceRepo();
      final community = _StubCommunityRepo();
      final comments = _StubCommentRepo();

      final model = ProfileViewModel(
        profiles,
        session,
        userId: 9,
        resources: resources,
        community: community,
        comments: comments,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            model: model,
            images: images,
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

      expect(
        find.byKey(const ValueKey('profile-public-tab-bar')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('profile-restricted-notice')),
        findsOneWidget,
      );
      expect(model.works.items, isEmpty);
      expect(model.works.started, isFalse);
      expect(community.userTopicsCalls, 0);
      expect(comments.userCommentsCalls, 0);
    },
  );

  testWidgets(
    'signed-in account hub keeps wallet and quick-grid layout without public tab bar',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final session = deps.session;
      final images = deps.images;
      await session.login('first', 'password');

      final profiles = _StubProfileRepo({
        1: const UserProfile(
          1,
          'first',
          '',
          '',
          '我的简介',
          points: '100',
          balance: '20.00',
          isCurrentUser: true,
        ),
      });
      final model = ProfileViewModel(profiles, session);

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            model: model,
            images: images,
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

      expect(
        find.byKey(const ValueKey('profile-public-tab-bar')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('profile-wallet-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-quick-grid')), findsOneWidget);
    },
  );

  testWidgets(
    'empty state and error retry work on public profile tabs, and session change resets tab caches',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final session = deps.session;
      final images = deps.images;

      final profiles = _StubProfileRepo({
        2: const UserProfile(2, '创作者B', '', '', '简介'),
      });
      final resources = _StubResourceRepo()..works = const [];
      final community = _StubCommunityRepo()
        ..failUserTopics = true
        ..topics = [_topic(31, '重试后加载出的帖子')];
      final comments = _StubCommentRepo();

      final model = ProfileViewModel(
        profiles,
        session,
        userId: 2,
        resources: resources,
        community: community,
        comments: comments,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            model: model,
            images: images,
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

      // Empty state on Works tab
      expect(find.text('暂无公开作品'), findsOneWidget);

      // Error state and retry on Forum Posts tab
      await tester.tap(find.byKey(const ValueKey('profile-tab-posts')));
      await tester.pumpAndSettle();
      expect(find.text('重试'), findsOneWidget);

      community.failUserTopics = false;
      await tester.ensureVisible(find.text('重试'));
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('重试后加载出的帖子'), findsOneWidget);

      // Session generation change resets per-tab caches and reloads fresh data.
      community.topics = [_topic(32, '切换账号后的新帖子')];
      await session.login('first', 'password');
      await tester.pumpAndSettle();

      expect(find.text('重试后加载出的帖子'), findsNothing);
      expect(find.text('切换账号后的新帖子'), findsOneWidget);
    },
  );

  testWidgets(
    'public profile displays Shopfront CTA chip when storefront is present and navigates to ShopfrontScreen with merchantId',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final profiles = _StubProfileRepo({
        10: const UserProfile(
          10,
          '开店创作者',
          '',
          '',
          '欢迎逛逛我的小店',
          storefront: UserProfileStorefront(
            merchantId: 8801,
            shopName: '暮光周边工坊',
            activeProductCount: 12,
          ),
        ),
        11: const UserProfile(
          11,
          '零商品创作者',
          '',
          '',
          '新品筹备中',
          storefront: UserProfileStorefront(
            merchantId: 8802,
            shopName: '新开概念店',
            activeProductCount: 0,
          ),
        ),
        12: const UserProfile(12, '普通创作者', '', '', '暂无店铺'),
      });
      final deps = testDependencies(profiles: profiles);
      addTearDown(deps.dispose);
      final router = AppRouter(deps);

      // 1. Creator with storefront and activeProductCount > 0: renders name + count and navigates to ShopfrontScreen.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('storefront-case-1'),
          home: Builder(
            builder: (context) => router.profileView(context, userId: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctaFinder = find.byKey(const ValueKey('profile-storefront-cta'));
      expect(ctaFinder, findsOneWidget);
      expect(find.text('暮光周边工坊'), findsOneWidget);
      expect(find.text('12 件商品'), findsOneWidget);

      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();

      final shopfrontFinder = find.byType(ShopfrontScreen);
      expect(shopfrontFinder, findsOneWidget);
      final shopfrontWidget = tester.widget<ShopfrontScreen>(shopfrontFinder);
      expect(shopfrontWidget.model.merchantId, 8801);

      // 2. Creator with storefront and activeProductCount == 0: renders shop name without product count.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('storefront-case-2'),
          home: Builder(
            builder: (context) => router.profileView(context, userId: 11),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('profile-storefront-cta')),
        findsOneWidget,
      );
      expect(find.text('新开概念店'), findsOneWidget);
      expect(find.text('0 件商品'), findsNothing);

      // 3. Creator without storefront: CTA chip is hidden.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('storefront-case-3'),
          home: Builder(
            builder: (context) => router.profileView(context, userId: 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('profile-storefront-cta')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'works tab renders media-type filter chips with counts and reloads filtered works on chip switch',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final profiles = _StubProfileRepo({
        2: const UserProfile(
          2,
          '创作者A',
          '',
          '',
          '多类型创作者',
          posts: 3,
          videoCount: 2,
          musicCount: 1,
          galleryCount: 0,
          gameCount: 0,
          literatureCount: 0,
        ),
      });
      final resources = _StubResourceRepo()
        ..works = [
          _resource(101, '视频作品甲', kind: ResourceKind.video),
          _resource(102, '视频作品乙', kind: ResourceKind.video),
          _resource(103, '音乐作品丙', kind: ResourceKind.music),
        ];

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

      // Chip bar renders with optional counts (>0 shows count, 0 omits count).
      expect(find.text('全部 (3)'), findsOneWidget);
      expect(find.text('视频 (2)'), findsOneWidget);
      expect(find.text('音乐 (1)'), findsOneWidget);
      expect(find.text('图集'), findsOneWidget);

      // Initial load requests all works (type: null).
      expect(resources.authorPostsTypes, [null]);
      expect(find.text('视频作品甲'), findsOneWidget);
      expect(find.text('音乐作品丙'), findsOneWidget);

      // Switch to Video chip.
      await tester.tap(find.byKey(const ValueKey('profile-works-type-video')));
      await tester.pumpAndSettle();
      expect(resources.authorPostsTypes, [null, ResourceKind.video]);
      expect(find.text('视频作品甲'), findsOneWidget);
      expect(find.text('视频作品乙'), findsOneWidget);
      expect(find.text('音乐作品丙'), findsNothing);

      // Switch to Music chip.
      await tester.tap(find.byKey(const ValueKey('profile-works-type-music')));
      await tester.pumpAndSettle();
      expect(resources.authorPostsTypes, [
        null,
        ResourceKind.video,
        ResourceKind.music,
      ]);
      expect(find.text('音乐作品丙'), findsOneWidget);
      expect(find.text('视频作品甲'), findsNothing);

      // Switch to empty Gallery chip (scroll horizontal bar into view first).
      final galleryChip = find.byKey(
        const ValueKey('profile-works-type-gallery'),
      );
      await tester.ensureVisible(galleryChip);
      await tester.pumpAndSettle();
      await tester.tap(galleryChip);
      await tester.pumpAndSettle();
      expect(resources.authorPostsTypes, [
        null,
        ResourceKind.video,
        ResourceKind.music,
        ResourceKind.gallery,
      ]);
      expect(find.text('暂无公开图集作品'), findsOneWidget);

      // Switch back to All chip.
      final allChip = find.byKey(const ValueKey('profile-works-type-all'));
      await tester.ensureVisible(allChip);
      await tester.pumpAndSettle();
      await tester.tap(allChip);
      await tester.pumpAndSettle();
      expect(resources.authorPostsTypes, [
        null,
        ResourceKind.video,
        ResourceKind.music,
        ResourceKind.gallery,
        null,
      ]);
      expect(find.text('视频作品甲'), findsOneWidget);
      expect(find.text('音乐作品丙'), findsOneWidget);
    },
  );

  testWidgets(
    'works search input toggles clear button without rebuilding masonry grid per keystroke and clears cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final profiles = _StubProfileRepo({
        2: const UserProfile(
          2,
          '创作者A',
          '',
          '',
          '多类型创作者',
          posts: 2,
          videoCount: 1,
          musicCount: 1,
        ),
      });
      final resources = _StubResourceRepo()
        ..works = [
          _resource(101, '视频作品甲', kind: ResourceKind.video),
          _resource(102, '音乐作品丙', kind: ResourceKind.music),
        ];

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

      final searchInput = find.byKey(
        const ValueKey('profile-works-search-input'),
      );
      final clearButton = find.byKey(
        const ValueKey('profile-works-search-clear'),
      );
      final firstCardFinder = find.byKey(
        const ValueKey('profile-resource-101'),
      );

      expect(searchInput, findsOneWidget);
      expect(clearButton, findsNothing);
      expect(resources.authorPostsCalls, 1);

      final initialGrid = tester.widget<SliverMasonryGrid>(
        find.byType(SliverMasonryGrid),
      );
      final initialCard = tester.widget<ResourceCard>(firstCardFinder);

      // Typing characters toggles clear button without rebuilding the works masonry grid.
      await tester.enterText(searchInput, '音');
      await tester.pump();

      expect(clearButton, findsOneWidget);
      expect(resources.authorPostsCalls, 1);
      expect(
        identical(
          tester.widget<SliverMasonryGrid>(find.byType(SliverMasonryGrid)),
          initialGrid,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<ResourceCard>(firstCardFinder), initialCard),
        isTrue,
      );

      await tester.enterText(searchInput, '音乐');
      await tester.pump(const Duration(milliseconds: 100));

      expect(clearButton, findsOneWidget);
      expect(resources.authorPostsCalls, 1);
      expect(
        identical(
          tester.widget<SliverMasonryGrid>(find.byType(SliverMasonryGrid)),
          initialGrid,
        ),
        isTrue,
      );
      expect(
        identical(tester.widget<ResourceCard>(firstCardFinder), initialCard),
        isTrue,
      );

      // Clearing before debounce hides clear button, cancels pending search, and avoids grid rebuild.
      await tester.tap(clearButton);
      await tester.pump();

      expect(clearButton, findsNothing);
      expect(tester.widget<TextField>(searchInput).controller?.text, isEmpty);
      expect(
        identical(
          tester.widget<SliverMasonryGrid>(find.byType(SliverMasonryGrid)),
          initialGrid,
        ),
        isTrue,
      );

      await tester.pump(const Duration(milliseconds: 400));
      expect(resources.authorPostsCalls, 1);

      // Typing and letting debounce complete filters works cleanly.
      await tester.enterText(searchInput, '音乐');
      await tester.pump();
      expect(clearButton, findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(resources.authorPostsCalls, 2);
      expect(resources.authorPostsKeywords.last, '音乐');
      expect(find.text('音乐作品丙'), findsOneWidget);
      expect(find.text('视频作品甲'), findsNothing);

      // Tapping clear resets input, hides clear button, and restores full works list.
      await tester.tap(clearButton);
      await tester.pumpAndSettle();

      expect(clearButton, findsNothing);
      expect(tester.widget<TextField>(searchInput).controller?.text, isEmpty);
      expect(resources.authorPostsKeywords.last, isNull);
      expect(find.text('视频作品甲'), findsOneWidget);
      expect(find.text('音乐作品丙'), findsOneWidget);

      // External keyword reset (e.g. programmatic clearWorksKeyword) syncs cleanly without build errors.
      await tester.enterText(searchInput, '视频');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(clearButton, findsOneWidget);

      await model.clearWorksKeyword();
      await tester.pumpAndSettle();
      expect(clearButton, findsNothing);
      expect(tester.widget<TextField>(searchInput).controller?.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
