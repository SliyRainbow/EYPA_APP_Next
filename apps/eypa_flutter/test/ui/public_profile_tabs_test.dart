import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/profile/profile_screen.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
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
  bool failAuthorPosts = false;
  List<Resource> works = const [];
  List<CollectionFolder> folders = const [];
  Map<int?, List<Resource>> favoritesByFolder = const {};

  @override
  Future<PageSlice<Resource>> authorPosts(int authorId, int page) async {
    authorPostsCalls++;
    if (failAuthorPosts) throw Exception('作品加载失败');
    return PageSlice(page == 1 ? works : const [], false);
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

Resource _resource(int id, String title) => Resource(
  id: id,
  title: title,
  cover: '',
  author: '创作者A',
  authorId: 2,
  avatar: '',
  kind: ResourceKind.video,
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
      expect(resources.authorPostsCalls, 0);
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
}
