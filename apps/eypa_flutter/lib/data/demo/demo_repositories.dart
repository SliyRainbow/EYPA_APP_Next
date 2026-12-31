import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/domain/models/active_session.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/following_feed.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/download_request.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/moderation.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/recommendation_preferences.dart';
import 'package:eypa/domain/repositories/resource_repository.dart';
import 'package:eypa/domain/repositories/community_repository.dart';
import 'package:eypa/domain/repositories/comment_repository.dart';
import 'package:eypa/domain/repositories/literature_repository.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/domain/repositories/profile_repository.dart';
import 'package:eypa/domain/repositories/account_repository.dart';
import 'package:eypa/domain/repositories/commerce_repository.dart';
import 'package:eypa/domain/repositories/user_center_repository.dart';

/// Explicit offline fixtures. Mutations never pretend to succeed.
Never _offline() => throw const ApiException('离线演示不执行账号操作');

class DemoApiClient extends ApiClient {
  @override
  Future<dynamic> get(String path, [Map<String, String>? query]) async =>
      _offline();
  @override
  Future<dynamic> post(String path, JsonMap body) async => _offline();
}

class DemoAccountRepository implements AccountRepository {
  @override
  Future<AuthenticatedUser> authorize({
    AuthMode authMode = AuthMode.login,
  }) async => _offline();
  @override
  Future<UserProfile> restore(String credential) async => _offline();
  @override
  Future<void> openWebPage(AccountWebPage page) async => _offline();
  @override
  void cancelAuthorization() {}
  @override
  Future<List<ActiveSession>> listActiveSessions() async => _offline();
  @override
  Future<void> revokeSession(String sessionId) async => _offline();
  @override
  Future<void> revokeOtherSessions() async => _offline();
}

class DemoResourceRepository implements ResourceRepository {
  DemoResourceRepository({
    bool seedDemoCollections = false,
    bool initialOnboardingPending = false,
    RecommendationPrivacySettings initialRecommendationPrivacy =
        const RecommendationPrivacySettings(),
  }) : _onboardingPending = initialOnboardingPending,
       _recommendationPrivacy = initialRecommendationPrivacy {
    _resetCollections(seeded: seedDemoCollections);
  }

  late List<CollectionFolder> _folders;
  late Map<int, Set<int>> _folderItems;
  int _nextFolderId = 100;
  bool _onboardingPending;
  RecommendationPrivacySettings _recommendationPrivacy;
  final List<RecommendationTagRef> _demoInterestCatalog = const [
    RecommendationTagRef(id: 101, name: '动画'),
    RecommendationTagRef(id: 102, name: '插画'),
    RecommendationTagRef(id: 103, name: '音乐'),
    RecommendationTagRef(id: 104, name: '游戏'),
    RecommendationTagRef(id: 105, name: '文学'),
    RecommendationTagRef(id: 106, name: '同人短片'),
  ];
  final Set<int> _declaredInterestIds = {101};
  final List<DismissedRecommendationArticle> _dismissedArticles = [];
  final List<MutedRecommendationAuthor> _mutedAuthors = [];
  final List<MutedRecommendationTag> _mutedTags = [];

  void _resetCollections({required bool seeded}) {
    if (seeded) {
      _folders = [
        const CollectionFolder(
          id: 1,
          name: '默认收藏夹',
          description: '常用默认收藏',
          visibility: CollectionVisibility.publicCollection,
          isDefault: true,
          itemCount: 2,
          createdAt: '2026-06-01 10:00',
          updatedAt: '2026-06-01 10:00',
        ),
        const CollectionFolder(
          id: 2,
          name: '精选动画与音乐',
          description: '公开分享给同好的精选作品',
          visibility: CollectionVisibility.publicCollection,
          isDefault: false,
          itemCount: 2,
          createdAt: '2026-06-02 12:00',
          updatedAt: '2026-06-02 12:00',
        ),
        const CollectionFolder(
          id: 3,
          name: '私人参考图集',
          description: '仅自己可见的构图参考',
          visibility: CollectionVisibility.privateCollection,
          isDefault: false,
          itemCount: 2,
          createdAt: '2026-06-03 18:30',
          updatedAt: '2026-06-03 18:30',
        ),
      ];
      _folderItems = {
        1: {1, 2},
        2: {1, 3},
        3: {4, 5},
      };
      _nextFolderId = 4;
    } else {
      _folders = [
        const CollectionFolder(
          id: 1,
          name: '默认收藏夹',
          visibility: CollectionVisibility.publicCollection,
          isDefault: true,
          itemCount: 0,
        ),
      ];
      _folderItems = {1: <int>{}};
      _nextFolderId = 2;
    }
  }

  List<CollectionFolder> _snapshotFolders({bool publicOnly = false}) =>
      List.unmodifiable(
        _folders
            .where((folder) => !publicOnly || folder.isPublic)
            .map(
              (folder) => folder.copyWith(
                itemCount: _folderItems[folder.id]?.length ?? 0,
              ),
            ),
      );

  bool _isCollected(int articleId) =>
      _folderItems.values.any((items) => items.contains(articleId));

  Resource _withFavoriteState(Resource item) =>
      item.copyWith(isFavorited: _isCollected(item.id));
  static final resources = <Resource>[
    Resource(
      id: 1,
      title: '小马驹和朋友：梦游之行',
      cover: 'asset:assets/demo/journey.webp',
      author: 'EYPA 社区',
      authorId: 1,
      avatar: 'asset:assets/demo/avatar.webp',
      kind: ResourceKind.video,
      views: 2840,
      likes: 128,
      durationMs: 245000,
      tags: const ['动画', '同人短片'],
      recommendReason: '近期热门精选',
      episodes: [
        Episode('第一集', 'demo:journey-1', id: 101, durationMs: 125000),
        Episode('第二集', 'demo:journey-2', id: 102, durationMs: 120000),
      ],
      attachments: const [
        DownloadRequest(
          source: 'demo:journey-1',
          name: '第一集.mp4',
          byteSize: 28 * 1024 * 1024,
          groupLabel: '视频分集',
        ),
        DownloadRequest(
          source: 'demo:journey-2',
          name: '第二集.mp4',
          byteSize: 26 * 1024 * 1024,
          groupLabel: '视频分集',
        ),
      ],
      body: '<p>在 EYPA 浏览和收藏你喜欢的作品。视频与分集位于页面上方，向下查看资源介绍和评论。</p>',
    ),
    Resource(
      id: 2,
      title: 'Snowdrop · 雪花莲',
      cover: 'asset:assets/demo/snowdrop.webp',
      author: 'EYPA 社区',
      authorId: 1,
      avatar: 'asset:assets/demo/avatar.webp',
      kind: ResourceKind.video,
      views: 1860,
      likes: 215,
      durationMs: 882000,
      tags: const ['经典', '催泪'],
      episodes: [Episode('正片', 'demo:snowdrop', durationMs: 882000)],
      body: '<p>这是离线界面演示，安装客户端后可以浏览网站的真实资源。</p>',
    ),
    Resource(
      id: 3,
      title: 'Winter Wrap Up',
      cover: 'asset:assets/demo/winter.webp',
      author: 'EYPA 社区',
      authorId: 1,
      avatar: 'asset:assets/demo/avatar.webp',
      kind: ResourceKind.music,
      views: 982,
      likes: 64,
      durationMs: 198000,
      tags: const ['清扫冬日', '合唱'],
      music: const MusicInfo(
        albumTitle: '小马谷季节精选',
        albumArtist: 'Ponyville Choir',
        durationMs: 198000,
      ),
      episodes: [
        Episode(
          'Winter Wrap Up',
          'demo:winter',
          durationMs: 198000,
          artist: 'Ponyville Choir',
          trackNumber: 1,
        ),
      ],
    ),
    Resource(
      id: 4,
      title: '社区画集',
      cover: 'asset:assets/demo/gallery.webp',
      author: 'EYPA 社区',
      authorId: 1,
      avatar: 'asset:assets/demo/avatar.webp',
      kind: ResourceKind.gallery,
      views: 746,
      likes: 53,
      imageCount: 2,
      tags: const ['插画', '风景'],
      gallery: [
        'asset:assets/demo/gallery.webp',
        'asset:assets/demo/wonderbolt.webp',
      ],
      attachments: const [
        DownloadRequest(
          source: 'asset:assets/demo/gallery.webp',
          name: '社区画集-P1.webp',
          byteSize: 2 * 1024 * 1024,
          groupLabel: '图集原图',
        ),
        DownloadRequest(
          source: 'asset:assets/demo/wonderbolt.webp',
          name: '社区画集-P2.webp',
          byteSize: 3 * 1024 * 1024,
          groupLabel: '图集原图',
        ),
      ],
    ),
    Resource(
      id: 5,
      title: '漫画阅读',
      cover: 'asset:assets/demo/comic.webp',
      author: 'EYPA 社区',
      authorId: 1,
      avatar: 'asset:assets/demo/avatar.webp',
      kind: ResourceKind.gallery,
      views: 531,
      likes: 37,
      imageCount: 1,
      tags: const ['条漫'],
    ),
    Resource(
      id: 6,
      title: 'Portals',
      cover: 'asset:assets/demo/portals.webp',
      author: 'EYPA 社区',
      authorId: 1,
      avatar: 'asset:assets/demo/avatar.webp',
      kind: ResourceKind.game,
      views: 1248,
      likes: 89,
      tags: const ['解谜', '独立游戏'],
      game: GameInfo(
        developer: 'EYPA Game Lab',
        engine: 'Godot',
        platforms: const [GamePlatform.windows, GamePlatform.android],
      ),
    ),
  ];

  @override
  // Offline previews retain their authored order for reproducible UI checks.
  Future<PageSlice<Resource>> recommendations(int page, {required int seed}) =>
      this.page(page);

  @override
  Future<PageSlice<Resource>> latestFeed(int page) => this.page(page);

  static final List<FollowingFeedItem> _demoFollowingItems = [
    FollowingContentItem(
      content: resources[0],
      publishedAt: resources[0].date,
      liked: true,
    ),
    FollowingForumTopicItem(
      topic: const CommunityPost(
        id: 201,
        title: '秋季新番分镜与声音设计交流贴',
        author: 'EYPA 演示编辑部',
        authorId: 1001,
        avatar: '',
        body: '欢迎大家一起分享本季印象最深的画面调度和配乐片段。',
        plate: '创作交流',
        boardSlug: 'creative',
        date: '2026-04-02 18:30',
        replies: 18,
        views: 420,
        favorites: 12,
        tags: ['分镜', '交流'],
      ),
      publishedAt: '2026-04-02 18:30',
      excerpt: '欢迎大家一起分享本季印象最深的画面调度和配乐片段。',
    ),
    FollowingContentItem(content: resources[1], publishedAt: resources[1].date),
  ];

  static const List<SuggestedCreator> _demoSuggestedCreators = [
    SuggestedCreator(
      id: 1001,
      displayName: 'EYPA 演示编辑部',
      bio: '持续分享动画、音乐与独立游戏创作笔记',
      level: 5,
      works: 18,
      likes: 640,
    ),
    SuggestedCreator(
      id: 1002,
      displayName: '声景工坊',
      bio: '合成器原声与环境音效制作',
      level: 4,
      works: 9,
      likes: 310,
    ),
  ];

  @override
  Future<FollowingFeedPage> followingFeed(
    int page, {
    FollowingFeedSource source = FollowingFeedSource.all,
    int? authorId,
  }) async {
    if (page > 1) {
      return FollowingFeedPage(const [], false, followingAnyone: true);
    }
    final normalizedAuthorId = authorId != null && authorId > 0
        ? authorId
        : null;
    final filtered = _demoFollowingItems.where((item) {
      if (normalizedAuthorId != null && item.authorId != normalizedAuthorId) {
        return false;
      }
      return switch (source) {
        FollowingFeedSource.all => true,
        FollowingFeedSource.content => item is FollowingContentItem,
        FollowingFeedSource.forumTopic => item is FollowingForumTopicItem,
      };
    });
    return FollowingFeedPage(filtered, false, followingAnyone: true);
  }

  @override
  Future<List<SuggestedCreator>> suggestedCreators({int size = 8}) async =>
      _demoSuggestedCreators.take(size.clamp(1, 24)).toList(growable: false);

  @override
  Future<PageSlice<Resource>> page(
    int page, {
    String? query,
    int? category,
  }) async => PageSlice(
    page > 1
        ? const []
        : resources.where(
            (v) =>
                (query == null ||
                    v.title.toLowerCase().contains(query.toLowerCase())) &&
                (category == null || v.kind.index == category),
          ),
    false,
  );

  @override
  Future<PageSlice<Resource>> categoryFeed(
    int page, {
    required int category,
    String? taxonomyKey,
    String sort = 'latest',
  }) => this.page(page, category: category);

  @override
  Future<List<TaxonomyTerm>> taxonomyTerms({ResourceKind? kind}) async =>
      const [];

  @override
  Future<List<String>> searchSuggestions(String query) async => const [];

  @override
  Future<List<TrendingSearchTerm>> trendingSearchTerms({int limit = 10}) async {
    final clampedLimit = limit.clamp(1, 10);
    final counts = <String, ({int count, double score})>{};
    for (final resource in resources) {
      for (final rawTag in resource.tags) {
        final tag = rawTag.trim();
        if (tag.isEmpty) continue;
        final existing = counts[tag];
        final addition = 1.0 + resource.views / 1000.0 + resource.likes / 100.0;
        counts[tag] = (
          count: (existing?.count ?? 0) + 1,
          score: (existing?.score ?? 0.0) + addition,
        );
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final byScore = b.value.score.compareTo(a.value.score);
        if (byScore != 0) return byScore;
        return b.value.count.compareTo(a.value.count);
      });
    return List.unmodifiable([
      for (var i = 0; i < sorted.length && i < clampedLimit; i++)
        TrendingSearchTerm(
          term: sorted[i].key,
          tagId: '${i + 1}',
          count: sorted[i].value.count,
          score: double.parse(sorted[i].value.score.toStringAsFixed(2)),
        ),
    ]);
  }

  @override
  Future<SearchOverview?> searchOverview(String query) async => null;

  @override
  Future<PageSlice<Resource>> searchAll(
    int page, {
    required String query,
    int? category,
    String? tag,
    SearchSort? sort,
    SearchPublishedWithin? publishedWithin,
    List<String> tags = const [],
    List<String> excludeTags = const [],
  }) async {
    if (page > 1) return PageSlice(const [], false);
    final trimmedQuery = query.trim().toLowerCase();
    final included = SearchFilter.normalizeTags([
      if (tag != null && tag.trim().isNotEmpty) tag,
      ...tags,
    ]).map((item) => item.toLowerCase()).toList(growable: false);
    final excluded = SearchFilter.normalizeTags(
      excludeTags,
    ).map((item) => item.toLowerCase()).toSet();
    final filtered = resources
        .where((v) {
          if (category != null && v.kind.index != category) return false;
          if (trimmedQuery.isNotEmpty &&
              !v.title.toLowerCase().contains(trimmedQuery)) {
            return false;
          }
          final resourceTags = v.tags.map((t) => t.toLowerCase()).toSet();
          if (included.any((t) => !resourceTags.contains(t))) return false;
          if (excluded.any(resourceTags.contains)) return false;
          return true;
        })
        .toList(growable: true);
    if (sort == SearchSort.popular) {
      filtered.sort((a, b) => b.likes.compareTo(a.likes));
    } else if (sort == SearchSort.newest) {
      filtered.sort((a, b) => b.id.compareTo(a.id));
    }
    return PageSlice(filtered, false);
  }

  @override
  Future<Resource> detail(int id) async =>
      _withFavoriteState(resources.firstWhere((v) => v.id == id));
  @override
  Future<List<Resource>> related(Resource resource) async => List.unmodifiable(
    resources
        .where((item) => item.id != resource.id && item.kind == resource.kind)
        .take(6),
  );
  @override
  Future<List<ContentSection>> sections() async => [
    const ContentSection(null, '推荐'),
    for (final kind in ResourceKind.values)
      ContentSection(kind.index, kind.label),
  ];
  bool _matchesCollectionFilter(
    Resource item, {
    ResourceKind? type,
    String? keyword,
  }) {
    if (type != null && item.kind != type) return false;
    final normalized = keyword?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty) return true;
    if (item.title.toLowerCase().contains(normalized)) return true;
    return item.tags.any((tag) => tag.toLowerCase().contains(normalized));
  }

  @override
  Future<PageSlice<Resource>> favorites(
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) async {
    if (page > 1) return PageSlice(const [], false);
    final ids = <int>{};
    if (collectionId != null) {
      ids.addAll(_folderItems[collectionId] ?? const <int>{});
    } else {
      for (final folder in _folders) {
        ids.addAll(_folderItems[folder.id] ?? const <int>{});
      }
    }
    return PageSlice(
      resources
          .where(
            (v) =>
                ids.contains(v.id) &&
                _matchesCollectionFilter(v, type: type, keyword: keyword),
          )
          .map(_withFavoriteState),
      false,
    );
  }

  @override
  Future<PageSlice<Resource>> userFavorites(
    int userId,
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) async {
    if (page > 1) return PageSlice(const [], false);
    final visibleFolders = _folders.where((folder) => folder.isPublic);
    final ids = <int>{};
    if (collectionId != null) {
      final target = visibleFolders.where((f) => f.id == collectionId);
      if (target.isNotEmpty) {
        ids.addAll(_folderItems[collectionId] ?? const <int>{});
      }
    } else {
      for (final folder in visibleFolders) {
        ids.addAll(_folderItems[folder.id] ?? const <int>{});
      }
    }
    return PageSlice(
      resources
          .where(
            (v) =>
                ids.contains(v.id) &&
                _matchesCollectionFilter(v, type: type, keyword: keyword),
          )
          .map(_withFavoriteState),
      false,
    );
  }

  @override
  Future<List<CollectionFolder>> collectionFolders() async =>
      _snapshotFolders();

  @override
  Future<List<CollectionFolder>> userCollectionFolders(int userId) async =>
      _snapshotFolders(publicOnly: true);

  @override
  Future<CollectionFolder> createCollectionFolder({
    required String name,
    String? description,
    CollectionVisibility visibility = CollectionVisibility.publicCollection,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ApiException('收藏夹名称不能为空');
    }
    final duplicate = _folders.any(
      (folder) => folder.name.toLowerCase() == trimmed.toLowerCase(),
    );
    if (duplicate) {
      throw const ApiException('已存在同名收藏夹');
    }
    final trimmedDesc = description?.trim();
    final created = CollectionFolder(
      id: _nextFolderId++,
      name: trimmed,
      description: trimmedDesc == null || trimmedDesc.isEmpty
          ? null
          : trimmedDesc,
      visibility: visibility,
      isDefault: false,
      itemCount: 0,
      createdAt: '刚刚',
      updatedAt: '刚刚',
    );
    _folders.add(created);
    _folderItems[created.id] = <int>{};
    return created;
  }

  @override
  Future<CollectionFolder> updateCollectionFolder(
    int collectionId, {
    String? name,
    String? description,
    CollectionVisibility? visibility,
  }) async {
    final index = _folders.indexWhere((folder) => folder.id == collectionId);
    if (index < 0) {
      throw const ApiException('收藏夹不存在');
    }
    final current = _folders[index];
    final nextName = name?.trim();
    if (nextName != null) {
      if (nextName.isEmpty) {
        throw const ApiException('收藏夹名称不能为空');
      }
      final duplicate = _folders.any(
        (folder) =>
            folder.id != collectionId &&
            folder.name.toLowerCase() == nextName.toLowerCase(),
      );
      if (duplicate) {
        throw const ApiException('已存在同名收藏夹');
      }
    }
    final trimmedDesc = description?.trim();
    final updated = current.copyWith(
      name: nextName,
      description: trimmedDesc != null && trimmedDesc.isNotEmpty
          ? trimmedDesc
          : null,
      clearDescription: trimmedDesc != null && trimmedDesc.isEmpty,
      visibility: visibility,
      itemCount: _folderItems[collectionId]?.length ?? 0,
      updatedAt: '刚刚',
    );
    _folders[index] = updated;
    return updated;
  }

  @override
  Future<bool> deleteCollectionFolder(int collectionId) async {
    final index = _folders.indexWhere((folder) => folder.id == collectionId);
    if (index < 0) {
      throw const ApiException('收藏夹不存在');
    }
    if (_folders[index].isDefault) {
      throw const ApiException('默认收藏夹不可删除');
    }
    _folders.removeAt(index);
    _folderItems.remove(collectionId);
    return true;
  }

  @override
  Future<bool> addArticleToCollection(int collectionId, int articleId) async {
    final items = _folderItems[collectionId];
    if (items == null) {
      throw const ApiException('收藏夹不存在');
    }
    items.add(articleId);
    return true;
  }

  @override
  Future<bool> removeArticleFromCollection(
    int collectionId,
    int articleId,
  ) async {
    final items = _folderItems[collectionId];
    if (items == null) {
      throw const ApiException('收藏夹不存在');
    }
    items.remove(articleId);
    return true;
  }

  @override
  Future<ArticleCollectionMembership> articleCollectionMembership(
    int articleId,
  ) async {
    final ids = <int>[
      for (final folder in _folders)
        if (_folderItems[folder.id]?.contains(articleId) ?? false) folder.id,
    ];
    return ArticleCollectionMembership(
      collected: ids.isNotEmpty,
      collectionIds: List.unmodifiable(ids),
    );
  }

  @override
  Future<CollectionVisibility> defaultCollectionVisibility() async =>
      _folders.firstWhere((folder) => folder.isDefault).visibility;

  @override
  Future<CollectionVisibility> setDefaultCollectionVisibility(
    CollectionVisibility visibility,
  ) async {
    final def = _folders.firstWhere((folder) => folder.isDefault);
    final updated = await updateCollectionFolder(
      def.id,
      visibility: visibility,
    );
    return updated.visibility;
  }

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    if (page != 1) return PageSlice(const [], false);
    final normalized = keyword?.trim().toLowerCase() ?? '';
    final list = resources
        .where(
          (v) =>
              v.authorId == authorId &&
              (type == null || v.kind == type) &&
              (normalized.isEmpty ||
                  v.title.toLowerCase().contains(normalized) ||
                  v.tags.any((t) => t.toLowerCase().contains(normalized))),
        )
        .toList();
    switch (sort) {
      case AuthorWorkSort.latest:
        break;
      case AuthorWorkSort.views:
        list.sort((a, b) {
          final cmp = b.views.compareTo(a.views);
          return cmp != 0 ? cmp : b.id.compareTo(a.id);
        });
      case AuthorWorkSort.likes:
        list.sort((a, b) {
          final cmp = b.likes.compareTo(a.likes);
          return cmp != 0 ? cmp : b.id.compareTo(a.id);
        });
    }
    return PageSlice(list, false);
  }

  @override
  Future<bool> setFavorite(int id, bool active) async => _offline();
  @override
  Future<LikeState> setLike(int id, bool active) async => _offline();
  @override
  Future<RevealedGameLink> revealGameLink(int linkId) async => _offline();
  @override
  Future<String> fetchLyricsText(String source) async => '';
  @override
  Future<String> fetchSubtitleText(String source) async => '';
  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async => const [
    VideoDanmakuItem(text: '友谊就是魔法！', timeSeconds: 3.0),
    VideoDanmakuItem(
      text: '前排围观经典同人短片',
      timeSeconds: 10.5,
      colorHex: '#FFD54F',
    ),
  ];
  @override
  Future<int> fetchEpisodeWatching(int episodeId) async => 1;

  InterestOverview _buildDemoOverview() {
    final mutedIds = _mutedTags.map((item) => item.id).toSet();
    final activeDeclaredIds = _declaredInterestIds
        .where((id) => !mutedIds.contains(id))
        .toSet();
    final options = _demoInterestCatalog
        .map(
          (tag) => InterestOption(
            tagId: tag.id,
            name: tag.name,
            selected: activeDeclaredIds.contains(tag.id),
          ),
        )
        .toList(growable: false);
    final declared = _demoInterestCatalog
        .where((tag) => activeDeclaredIds.contains(tag.id))
        .toList(growable: false);
    return InterestOverview(
      options: options,
      declared: declared,
      onboardingPending:
          _onboardingPending &&
          options.isNotEmpty &&
          _recommendationPrivacy.personalizedEnabled,
    );
  }

  @override
  Future<InterestOverview> interestOverview() async => _buildDemoOverview();

  @override
  Future<InterestOverview> declareInterests(List<int> tagIds) async {
    _declaredInterestIds
      ..clear()
      ..addAll(tagIds);
    _mutedTags.removeWhere((tag) => tagIds.contains(tag.id));
    _onboardingPending = false;
    return _buildDemoOverview();
  }

  @override
  Future<void> skipInterestOnboarding() async {
    _onboardingPending = false;
  }

  @override
  Future<void> removeDeclaredInterest(int tagId) async {
    _declaredInterestIds.remove(tagId);
  }

  @override
  Future<RecommendationPrivacySettings> recommendationPrivacy() async =>
      _recommendationPrivacy;

  @override
  Future<RecommendationPrivacySettings> updateRecommendationPrivacy(
    RecommendationPrivacySettings settings,
  ) async {
    _recommendationPrivacy = settings;
    return _recommendationPrivacy;
  }

  @override
  Future<RecommendationFeedbackTargets> recommendationFeedbackTargets(
    int articleId,
  ) async {
    final match = resources.where((item) => item.id == articleId).firstOrNull;
    final tags = <RecommendationTagRef>[];
    if (match != null) {
      for (var i = 0; i < match.tags.length && tags.length < 3; i++) {
        final name = match.tags[i];
        final catalogMatch = _demoInterestCatalog
            .where((tag) => tag.name == name)
            .firstOrNull;
        tags.add(catalogMatch ?? RecommendationTagRef(id: 500 + i, name: name));
      }
    }
    return RecommendationFeedbackTargets(
      articleId: articleId,
      author: match == null
          ? null
          : RecommendationFeedbackAuthor(
              id: match.authorId,
              displayName: match.author,
            ),
      tags: tags,
    );
  }

  @override
  Future<void> dismissRecommendationArticle(int articleId) async {
    if (_dismissedArticles.any((item) => item.content.id == articleId)) return;
    final match = resources.where((item) => item.id == articleId).firstOrNull;
    if (match != null) {
      _dismissedArticles.insert(
        0,
        DismissedRecommendationArticle(
          dismissedAt: '2026-12-29 12:00',
          content: match,
        ),
      );
    }
  }

  @override
  Future<void> restoreRecommendationArticle(int articleId) async {
    _dismissedArticles.removeWhere((item) => item.content.id == articleId);
  }

  @override
  Future<int> restoreAllRecommendationArticles() async {
    final count = _dismissedArticles.length;
    _dismissedArticles.clear();
    return count;
  }

  @override
  Future<PageSlice<DismissedRecommendationArticle>>
  dismissedRecommendationArticles(int page, {int size = 20}) async {
    if (page > 1) return PageSlice(const [], false);
    return PageSlice(List.unmodifiable(_dismissedArticles), false);
  }

  @override
  Future<void> muteRecommendationAuthor(int authorId) async {
    if (_mutedAuthors.any((item) => item.id == authorId)) return;
    final match = resources
        .where((item) => item.authorId == authorId)
        .firstOrNull;
    _mutedAuthors.insert(
      0,
      MutedRecommendationAuthor(
        id: authorId,
        displayName: match?.author ?? '创作者 #$authorId',
        avatarUrl: match?.avatar ?? '',
        mutedAt: '2026-12-29 12:00',
      ),
    );
  }

  @override
  Future<void> unmuteRecommendationAuthor(int authorId) async {
    _mutedAuthors.removeWhere((item) => item.id == authorId);
  }

  @override
  Future<List<MutedRecommendationAuthor>> mutedRecommendationAuthors() async =>
      List.unmodifiable(_mutedAuthors);

  @override
  Future<void> muteRecommendationTag(int tagId) async {
    if (_mutedTags.any((item) => item.id == tagId)) return;
    final match = _demoInterestCatalog
        .where((tag) => tag.id == tagId)
        .firstOrNull;
    _declaredInterestIds.remove(tagId);
    _mutedTags.insert(
      0,
      MutedRecommendationTag(
        id: tagId,
        name: match?.name ?? '标签 #$tagId',
        mutedAt: '2026-12-29 12:00',
      ),
    );
  }

  @override
  Future<void> unmuteRecommendationTag(int tagId) async {
    _mutedTags.removeWhere((item) => item.id == tagId);
  }

  @override
  Future<List<MutedRecommendationTag>> mutedRecommendationTags() async =>
      List.unmodifiable(_mutedTags);

  @override
  void clear() {}
}

class DemoCommunityRepository implements CommunityRepository {
  static const demoBoards = [
    ForumBoard(
      id: 1,
      slug: 'chat',
      name: '交流讨论',
      description: '日常作品交流与感想分享',
      topicCount: 24,
      replyCount: 168,
    ),
    ForumBoard(
      id: 2,
      slug: 'resources',
      name: '资源交流',
      description: '同人资源整理与互助',
      topicCount: 15,
      replyCount: 92,
    ),
  ];

  static const posts = [
    CommunityPost(
      id: 1,
      title: '最近看了哪些喜欢的作品？',
      author: 'EYPA 社区',
      avatar: 'asset:assets/demo/avatar.webp',
      body: '<p>分享作品，也分享你的观看感受。</p>',
      plate: '交流讨论',
      boardSlug: 'chat',
      date: '演示内容',
      replies: 12,
      views: 156,
    ),
    CommunityPost(
      id: 2,
      title: '资源整理与分享',
      author: 'EYPA 社区',
      avatar: 'asset:assets/demo/avatar.webp',
      body: '<p>一起让好作品更容易被找到。</p>',
      plate: '资源交流',
      boardSlug: 'resources',
      date: '演示内容',
      replies: 8,
      views: 98,
    ),
  ];

  @override
  Future<List<ForumBoard>> boards() async => demoBoards;

  @override
  Future<List<ForumHighlight>> highlights() async => const [
    ForumHighlight(
      topicId: 1,
      title: '马国记忆社区同人创作征集开启',
      coverImage: 'asset:assets/demo/wonderbolt.webp',
      boardName: '交流讨论',
      recommendation: '欢迎在社区分享近期印象最深的同人动画与音乐',
    ),
  ];

  @override
  Future<List<ForumSubject>> subjects({String query = ''}) async => const [
    ForumSubject(id: 1, name: '作品安利', postCount: 18, pinned: true),
    ForumSubject(id: 2, name: '同人创作', postCount: 12),
  ];

  @override
  Future<ForumBoardFollowState> setBoardFollowing(
    String slug,
    bool follow,
  ) async => _offline();

  @override
  Future<PageSlice<CommunityPost>> page(
    int page, {
    CommunityFeed feed = CommunityFeed.latest,
    CommunitySort? sort,
    String? boardSlug,
    int? subjectId,
  }) async => PageSlice(
    page == 1
        ? posts.where(
            (item) =>
                boardSlug == null ||
                boardSlug.isEmpty ||
                item.boardSlug == boardSlug,
          )
        : const [],
    false,
  );

  @override
  Future<PageSlice<CommunityPost>> searchTopics(int page, String query) async =>
      PageSlice(
        page == 1
            ? posts.where(
                (item) =>
                    item.title.toLowerCase().contains(query.toLowerCase()),
              )
            : const [],
        false,
      );

  @override
  Future<PageSlice<CommunityPost>> userTopics(int userId, int page) async =>
      PageSlice(page == 1 ? posts : const [], false);

  @override
  Future<PageSlice<CommunityPost>> favoriteTopics(int page) async =>
      PageSlice(const [], false);

  @override
  Future<CommunityPost> detail(int id) async =>
      posts.firstWhere((v) => v.id == id, orElse: () => posts.first);
  @override
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId) async =>
      const [];
  @override
  Future<List<CommunityPost>> relatedTopics(int topicId) async =>
      posts.where((p) => p.id != topicId).toList(growable: false);
  @override
  Future<CommunityScore> vote(int id, {required bool positive}) async =>
      _offline();
  @override
  Future<CommunityFavoriteState> setTopicFavorite(int id, bool active) async =>
      _offline();
  @override
  Future<String> uploadTopicImage(UploadableImage image) async => _offline();
  @override
  Future<CommunityPost> createTopic(CreateForumTopic draft) async => _offline();
  @override
  Future<CommunityPost> updateTopic(int id, UpdateForumTopic patch) async =>
      _offline();
  @override
  Future<void> deleteTopic(int id) async => _offline();
  @override
  Future<ForumPoll> votePoll(int topicId, List<int> optionIds) async =>
      _offline();
  @override
  Future<void> acceptReply(int topicId, int replyId) async => _offline();
}

class DemoMessageRepository implements MessageRepository {
  NotificationPreferences _preferences = const NotificationPreferences();

  @override
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.all,
  }) async => PageSlice([], false);
  @override
  Future<PageSlice<ChatMessage>> conversation(int userId, int page) async =>
      PageSlice([], false);
  @override
  Future<ChatMessage> send(int userId, String content) async => _offline();
  @override
  Future<void> markRead({
    String? id,
    MessageFolder folder = MessageFolder.all,
  }) async => _offline();
  @override
  Future<NotificationPreferences> fetchNotificationPreferences() async =>
      _preferences;
  @override
  Future<NotificationPreferences> updateNotificationPreferences(
    NotificationPreferences preferences,
  ) async {
    _preferences = preferences;
    return _preferences;
  }
}

class DemoCommentRepository implements CommentRepository, CommentCapabilities {
  @override
  bool get canEdit => true;
  @override
  bool get canDelete => true;
  @override
  bool get canPin => false;
  @override
  bool get canFilterByAuthor => false;
  @override
  List<SmileyCategory> get smileyCategories => const [];

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice([], false);

  @override
  Future<PageSlice<Comment>> childReplies(
    int postId,
    int parentId,
    int page,
  ) async => PageSlice([], false);

  @override
  Future<Comment?> commentThread(int postId, int commentId) async => null;

  @override
  Future<PageSlice<UserProfileComment>> userComments(
    int userId,
    int page,
  ) async => PageSlice(const [], false);

  @override
  Future<Comment> submit(
    int postId,
    String content, {
    int parentId = 0,
    List<String> images = const [],
    List<int> mentionUserIds = const [],
    List<CommentMention> mentions = const [],
  }) async => _offline();
  @override
  Future<String> uploadCommentImage(UploadableImage image) async => _offline();
  @override
  Future<Comment> edit(int commentId, String content) async => _offline();
  @override
  Future<void> delete(int commentId) async => _offline();
  @override
  Future<LikeState> toggleLike(int commentId) async => _offline();
  @override
  Future<bool> toggleSticky(int commentId) async => _offline();
}

class DemoProfileRepository implements ProfileRepository {
  @override
  Future<UserProfile> get(int id) async => const UserProfile(
    1,
    'EYPA 社区',
    'asset:assets/demo/avatar.webp',
    'asset:assets/demo/profile.webp',
    '发现、收藏与分享喜欢的内容。',
    posts: 6,
    level: 3,
    points: '120',
  );

  @override
  Future<UserProfile> getMyProfile() => get(1);

  @override
  Future<UserProfile> updateMyProfile(UserProfilePatch patch) async =>
      _offline();

  @override
  Future<String> uploadProfileImage(UploadableImage image) async => _offline();

  @override
  Future<PageSlice<UserProfile>> searchUsers(int page, String query) async =>
      PageSlice(const [], false);

  @override
  Future<bool> setFollowing(int id, bool active) async => _offline();
  @override
  Future<PageSlice<UserProfile>> relations(
    int id,
    int page,
    UserRelation relation,
  ) async => PageSlice([], false);
  @override
  Future<void> reportTarget(
    ReportTargetKind kind,
    int targetId, {
    required String reason,
    required String description,
  }) async => _offline();
  @override
  Future<PageSlice<MyModerationReport>> myReports(
    int page, {
    ModerationReportStatus? status,
    int size = 20,
  }) async {
    const sample = [
      MyModerationReport(
        id: '9001',
        targetType: 'COMMENT',
        targetId: '4021',
        targetExcerpt: '演示评论内容：涉嫌发布垃圾广告链接',
        targetLink: '/articles/101#comment-4021',
        reason: 'SPAM',
        detail: '重复刷屏推广',
        status: ModerationReportStatus.resolved,
        handleNote: '经核实属于广告引流，已清理相关评论并警告账号。',
        createdAt: '2026-12-28 14:20',
        handledAt: '2026-12-28 15:05',
      ),
      MyModerationReport(
        id: '9002',
        targetType: 'TOPIC',
        targetId: '518',
        targetExcerpt: '演示帖子标题：社区活动讨论贴',
        targetLink: '/community/518',
        reason: 'OTHER',
        status: ModerationReportStatus.open,
        createdAt: '2026-12-29 09:10',
      ),
    ];
    final filtered = page == 1
        ? sample.where((item) => status == null || item.status == status)
        : const <MyModerationReport>[];
    return PageSlice(filtered, false);
  }

  @override
  Future<List<MySanction>> mySanctions({int limit = 50}) async => const [
    MySanction(
      id: '7001',
      type: 'MUTE',
      reason: '在评论区发布引战言论',
      startsAt: '2026-12-27 10:00',
      expiresAt: '2026-12-30 10:00',
      active: true,
      latestAppealStatus: SanctionAppealStatus.rejected,
      latestAppeal: SanctionAppealSummary(
        id: '8001',
        status: SanctionAppealStatus.rejected,
        reason: '当时沟通存在误会，已删除相关发言。',
        reviewNote: '核实记录确有不当措辞，维持原处罚。',
        createdAt: '2026-12-27 12:00',
        reviewedAt: '2026-12-27 18:30',
      ),
    ),
  ];

  @override
  Future<SanctionAppealSummary> submitSanctionAppeal({
    required String sanctionId,
    required String reason,
  }) async => _offline();
  @override
  Future<UserPrivacySettings> getPrivacySettings() async =>
      const UserPrivacySettings();
  @override
  Future<UserPrivacySettings> updatePrivacySettings(
    UserPrivacySettings settings,
  ) async => _offline();
  @override
  Future<List<BlockedUser>> blockedUsers() async => const [];
  @override
  Future<bool> isBlocked(int targetUserId) async => false;
  @override
  Future<void> setBlocked(int targetUserId, bool blocked) async => _offline();
}

class DemoUserCenterRepository implements UserCenterRepository {
  @override
  Future<UserGrowthSummary> growthSummary() async => UserGrowthSummary(
    currentLevel: 3,
    currentExp: 360,
    nextLevelExp: 600,
    expToNextLevel: 240,
    calendar: SignInCalendar(
      year: 2026,
      month: 12,
      daysInMonth: 31,
      todayDay: 13,
      signedToday: false,
      continueDays: 4,
      nextRewardPoints: 10,
      nextRewardExp: 15,
      signedDays: const [9, 10, 11, 12],
    ),
    dailyTasks: const [
      GrowthTask(
        name: '每日签到',
        description: '完成一次签到获得积分与经验',
        rewardExp: 15,
        rewardPoints: 10,
        doneCount: 0,
        totalCount: 1,
        finished: false,
      ),
    ],
  );

  @override
  Future<SignInReward> signIn() async => _offline();

  @override
  Future<PageSlice<WalletRecord>> walletRecords(
    int page, {
    required WalletRecordType type,
  }) async => PageSlice(
    page == 1 && type == WalletRecordType.points
        ? const [
            WalletRecord(
              id: 'ENTRY:1',
              type: WalletRecordType.points,
              amountText: '+10',
              isPositive: true,
              description: '每日签到奖励',
              subtitle: '结余 120 积分',
              createdAt: '2026-12-13 08:30',
            ),
          ]
        : const [],
    false,
  );

  @override
  Future<PageSlice<ViewHistoryItem>> history(
    int page, {
    ResourceKind? type,
    String? keyword,
  }) async => PageSlice(const [], false);

  @override
  Future<void> recordHistory(int articleId) async {}

  @override
  Future<void> removeHistoryItem(int articleId) async => _offline();

  @override
  Future<void> clearHistory() async => _offline();

  @override
  Future<List<DocCategory>> documentCategories() async => const [
    DocCategory(
      id: 1,
      slug: 'guide',
      title: '使用指南',
      description: '马国记忆社区说明与开放接口文档。',
    ),
  ];

  @override
  Future<PageSlice<DocSummary>> documents(
    int page, {
    int? categoryId,
    String? keyword,
  }) async => PageSlice(
    page == 1
        ? const [
            DocSummary(
              id: 1,
              categoryId: 1,
              categoryTitle: '使用指南',
              slug: 'welcome',
              title: '欢迎来到马国记忆',
              summary: '离线演示文档概览。',
              updatedAt: '2026-12-13',
            ),
          ]
        : const [],
    false,
  );

  @override
  Future<DocDetail> documentDetail(String slug) async => const DocDetail(
    id: 1,
    categoryTitle: '使用指南',
    slug: 'welcome',
    title: '欢迎来到马国记忆',
    summary: '离线演示文档概览。',
    bodyHtml: '<p>安装连接线上环境后可查阅全部站点指南与开放接口文档。</p>',
    updatedAt: '2026-12-13',
  );

  @override
  Future<AccessPassOverview> passOverview() async => AccessPassOverview(
    plans: const [
      AccessPassPlan(
        id: 1,
        name: '小马谷全年龄会员月卡',
        description: '畅享高清媒体加速与会员专属内容',
        rating: PassRating.teen,
        durationDays: 30,
        pricePoints: 300,
        priceAmount: '6.00',
        change: PassChangeKind.grant,
      ),
    ],
  );

  @override
  Future<WalletPurchaseReceipt> purchasePass({
    required int planId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
    required bool acceptShorterPass,
    required bool ageAttested,
  }) async => _offline();

  @override
  Future<PageSlice<DecorationItem>> decorationShop(
    int page, {
    DecorationKind? kind,
  }) async => PageSlice(
    page == 1
        ? const [
            DecorationItem(
              id: 1,
              kind: DecorationKind.userTitle,
              name: '友谊学者',
              description: '暮光图书馆纪念头衔',
              titleText: '友谊学者',
              colorHex: '#6750a4',
              pricePoints: 200,
            ),
          ].where((item) => kind == null || item.kind == kind)
        : const [],
    false,
  );

  @override
  Future<List<WardrobeItem>> myWardrobe() async => const [];

  @override
  Future<WalletPurchaseReceipt> purchaseDecoration({
    required int itemId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
  }) async => _offline();

  @override
  Future<EquippedAppearance> equipDecoration(int itemId) async => _offline();

  @override
  Future<EquippedAppearance> unequipDecoration(DecorationKind kind) async =>
      _offline();

  @override
  void clear() {}
}

class DemoCommerceRepository implements CommerceRepository {
  static final demoProducts = <StorefrontProduct>[
    StorefrontProduct(
      id: 1,
      categoryId: 1,
      title: '小马谷纪念徽章套装',
      subtitle: '马聚限定金属珐琅徽章',
      descriptionHtml: '<p>精选锌合金烤漆工艺，背面配蝴蝶扣收纳背卡。</p>',
      coverUrl: 'asset:assets/demo/wonderbolt.webp',
      imageUrls: const ['asset:assets/demo/wonderbolt.webp'],
      attributes: const [
        ProductAttribute(name: '材质', value: '锌合金珐琅'),
        ProductAttribute(name: '尺寸', value: '45mm'),
      ],
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      minPriceAmount: '28.00',
      minPricePoints: 280,
      skuCount: 2,
      skus: const [
        ProductSku(
          id: 11,
          displayName: '暮光闪闪款',
          priceAmount: '28.00',
          pricePoints: 280,
          stockQuantity: 20,
          acceptsMoney: true,
          acceptsPoints: true,
        ),
        ProductSku(
          id: 12,
          displayName: '云宝黛茜款',
          priceAmount: '28.00',
          pricePoints: 280,
          stockQuantity: 15,
          acceptsMoney: true,
          acceptsPoints: true,
        ),
      ],
    ),
    StorefrontProduct(
      id: 2,
      categoryId: 2,
      title: '坎特洛特同人画册精选',
      subtitle: '全彩铜版纸精装纪念册',
      descriptionHtml: '<p>收录社区历年精选插画作品与创作者访谈。</p>',
      coverUrl: 'asset:assets/demo/gallery.webp',
      imageUrls: const ['asset:assets/demo/gallery.webp'],
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      minPriceAmount: '68.00',
      skuCount: 1,
      skus: const [
        ProductSku(
          id: 21,
          displayName: '精装典藏版',
          priceAmount: '68.00',
          stockQuantity: 10,
          acceptsMoney: true,
        ),
      ],
    ),
  ];

  static const demoCategories = <ProductCategory>[
    ProductCategory(id: 1, slug: 'badges', displayName: '徽章谷子'),
    ProductCategory(id: 2, slug: 'artbooks', displayName: '同人画册'),
  ];

  @override
  Future<List<ProductCategory>> categories() async => demoCategories;

  @override
  Future<StorefrontDiscovery> discovery() async =>
      StorefrontDiscovery(arrivals: demoProducts.take(2));

  @override
  Future<PageSlice<StorefrontProduct>> products(
    int page, {
    int? categoryId,
    String? merchantId,
    String? keyword,
    StorefrontSort sort = StorefrontSort.latest,
    StorefrontCurrencyType? currencyType,
    String? minPrice,
    String? maxPrice,
    bool inStockOnly = false,
  }) async {
    if (page > 1) return PageSlice(const [], false);
    final parsedMerchantId = merchantId == null
        ? null
        : int.tryParse(merchantId.trim());
    final q = keyword?.trim().toLowerCase() ?? '';
    final minVal = minPrice == null ? null : double.tryParse(minPrice.trim());
    final maxVal = maxPrice == null ? null : double.tryParse(maxPrice.trim());
    final usePointsPrice = currencyType == StorefrontCurrencyType.points;
    final filtered = demoProducts.where((p) {
      if (parsedMerchantId != null &&
          parsedMerchantId > 0 &&
          p.merchantId != parsedMerchantId) {
        return false;
      }
      if (categoryId != null && p.categoryId != categoryId) return false;
      if (q.isNotEmpty &&
          !p.title.toLowerCase().contains(q) &&
          !p.subtitle.toLowerCase().contains(q)) {
        return false;
      }
      if (inStockOnly && p.soldOut) return false;
      final activeSkus = p.skus.where((s) => s.active).toList();
      if (activeSkus.isNotEmpty) {
        final hasMatch = activeSkus.any((sku) {
          if (inStockOnly && !sku.inStock) return false;
          if (currencyType == StorefrontCurrencyType.cash &&
              !sku.acceptsMoney &&
              sku.priceAmount == null) {
            return false;
          }
          if (currencyType == StorefrontCurrencyType.points &&
              !sku.acceptsPoints &&
              sku.pricePoints == null) {
            return false;
          }
          if (minVal != null || maxVal != null) {
            final price = usePointsPrice
                ? sku.pricePoints?.toDouble()
                : double.tryParse(sku.priceAmount ?? '');
            if (price == null) return false;
            if (minVal != null && price < minVal) return false;
            if (maxVal != null && price > maxVal) return false;
          }
          return true;
        });
        if (!hasMatch) return false;
      } else {
        if (currencyType == StorefrontCurrencyType.cash &&
            p.minPriceAmount == null) {
          return false;
        }
        if (currencyType == StorefrontCurrencyType.points &&
            p.minPricePoints == null) {
          return false;
        }
        if (minVal != null || maxVal != null) {
          final price = usePointsPrice
              ? p.minPricePoints?.toDouble()
              : double.tryParse(p.minPriceAmount ?? '');
          if (price == null) return false;
          if (minVal != null && price < minVal) return false;
          if (maxVal != null && price > maxVal) return false;
        }
      }
      return true;
    }).toList();
    if (sort == StorefrontSort.priceAsc || sort == StorefrontSort.priceDesc) {
      filtered.sort((a, b) {
        final pa = usePointsPrice
            ? a.minPricePoints?.toDouble()
            : double.tryParse(a.minPriceAmount ?? '');
        final pb = usePointsPrice
            ? b.minPricePoints?.toDouble()
            : double.tryParse(b.minPriceAmount ?? '');
        if (pa == null && pb == null) return 0;
        if (pa == null) return 1;
        if (pb == null) return -1;
        return sort == StorefrontSort.priceAsc
            ? pa.compareTo(pb)
            : pb.compareTo(pa);
      });
    }
    return PageSlice(filtered, false);
  }

  @override
  Future<List<String>> searchSuggestions(String keyword) async => const [];

  @override
  Future<StorefrontProduct> productDetail(int productId) async => demoProducts
      .firstWhere((p) => p.id == productId, orElse: () => demoProducts.first);

  @override
  Future<StorefrontShop?> getShop(String merchantId) async {
    final id = int.tryParse(merchantId.trim());
    if (id == null || id <= 0) return null;
    return shopProfile(id);
  }

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) async =>
      const StorefrontShop(
        id: 1,
        displayName: 'EYPA 周边工坊',
        summary: '收录马聚纪念徽章、同人画册与定制周边',
      );

  @override
  Future<ShopOffers?> shopOffers(int merchantId) async =>
      ShopOffers(feeAmount: '8.00', freeOverAmount: '68.00');

  @override
  Future<ProductEvaluationSummary> evaluationSummary(int productId) async =>
      const ProductEvaluationSummary(
        total: 12,
        averageScore: 4.9,
        positive: 12,
      );

  @override
  Future<List<ProductEvaluationItem>> topEvaluations(int productId) async => [
    ProductEvaluationItem(
      id: 1,
      score: 5,
      authorName: '云宝黛茜',
      content: '做工非常精致，烤漆光泽度拉满！',
      skuName: '暮光闪闪款',
      createdAt: '2026-12-18',
      replyContent: '感谢支持小马谷周边工坊！',
    ),
  ];

  @override
  Future<PageSlice<ProductEvaluationItem>> evaluations(
    int productId,
    int page, {
    ProductEvaluationFilter filter = ProductEvaluationFilter.all,
  }) async {
    if (page != 1) return PageSlice(const [], false);
    final items = await topEvaluations(productId);
    final filtered = items.where(
      (item) => switch (filter) {
        ProductEvaluationFilter.all => true,
        ProductEvaluationFilter.withImages => item.imageUrls.isNotEmpty,
        ProductEvaluationFilter.positive => item.score >= 4,
        ProductEvaluationFilter.neutral => item.score == 3,
        ProductEvaluationFilter.negative => item.score <= 2,
      },
    );
    return PageSlice(filtered.toList(), false);
  }

  @override
  Future<ShopContactTarget?> shopContact(
    int merchantId, {
    int? productId,
    int? orderId,
  }) async => _offline();

  @override
  Future<PageSlice<StorefrontProduct>> favoriteProducts(int page) async =>
      PageSlice(const [], false);

  @override
  Future<Set<int>> favoritedProductIds(List<int> productIds) async => const {};

  @override
  Future<bool> setProductFavorite(int productId, bool active) async =>
      _offline();

  @override
  Future<List<CartItem>> cart() async => const [];

  @override
  Future<CartItem> addToCart({
    required int skuId,
    required int quantity,
  }) async => _offline();

  @override
  Future<CartItem> updateCartQuantity(int itemId, int quantity) async =>
      _offline();

  @override
  Future<void> removeCartItems(List<int> itemIds) async => _offline();

  @override
  Future<List<ShippingAddress>> addresses() async => const [];

  @override
  Future<ShippingAddress> saveAddress(
    ShippingAddressDraft draft, {
    int? addressId,
  }) async => _offline();

  @override
  Future<ShippingAddress> markAddressDefault(int addressId) async => _offline();

  @override
  Future<void> deleteAddress(int addressId) async => _offline();

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async => _offline();

  @override
  Future<List<CheckoutReceipt>> checkout({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    int? addressId,
    required List<OrderQuote> quotes,
  }) async => _offline();

  late List<ShopOrder> _demoOrders = _buildInitialDemoOrders();
  late Map<int, AfterSaleDetail> _demoClaims = _buildInitialDemoClaims();
  int _nextClaimId = 9003;
  int _nextEvidenceId = 8003;
  final Map<int, AfterSaleEvidence> _uploadedDemoEvidence = {};

  static List<ShopOrder> _buildInitialDemoOrders() => [
    ShopOrder(
      id: 1001,
      orderNo: 'EYPA202612280001',
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      status: OrderStatus.shipped,
      paymentMethod: 'BALANCE',
      totalAmount: '68.00',
      createdAt: '2026-12-26 14:20',
      paidAt: '2026-12-26 14:21',
      shipment: const ShopOrderShipment(
        receiverName: '暮光闪闪',
        receiverPhone: '13800001234',
        province: '上海市',
        city: '徐汇区',
        detail: '小马谷大道 101 号',
        carrier: '顺丰速运',
        trackingNo: 'SF1234567890',
        shippedAt: '2026-12-27 09:00',
      ),
      lines: const [
        ShopOrderLine(
          id: 1,
          productId: 2,
          skuId: 21,
          productTitle: '坎特洛特同人画册精选',
          skuName: '精装典藏版',
          imageUrl: 'asset:assets/demo/gallery.webp',
          unitPriceAmount: '68.00',
          quantity: 1,
          lineTotalAmount: '68.00',
        ),
      ],
    ),
    ShopOrder(
      id: 1002,
      orderNo: 'EYPA202612270002',
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      status: OrderStatus.fulfilled,
      paymentMethod: 'BALANCE',
      totalAmount: '28.00',
      createdAt: '2026-12-24 18:10',
      paidAt: '2026-12-24 18:11',
      shipment: const ShopOrderShipment(
        receiverName: '暮光闪闪',
        receiverPhone: '13800001234',
        province: '上海市',
        city: '徐汇区',
        detail: '小马谷大道 101 号',
        carrier: '中通快递',
        trackingNo: 'ZTO9876543210',
        shippedAt: '2026-12-25 10:30',
      ),
      lines: const [
        ShopOrderLine(
          id: 2,
          productId: 1,
          skuId: 11,
          productTitle: '小马谷纪念徽章套装',
          skuName: '暮光闪闪款',
          imageUrl: 'asset:assets/demo/wonderbolt.webp',
          unitPriceAmount: '28.00',
          quantity: 1,
          lineTotalAmount: '28.00',
        ),
      ],
    ),
    ShopOrder(
      id: 1003,
      orderNo: 'EYPA202612290003',
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      status: OrderStatus.paid,
      paymentMethod: 'POINTS',
      totalAmount: '0.00',
      totalPoints: 280,
      createdAt: '2026-12-29 09:05',
      paidAt: '2026-12-29 09:06',
      lines: const [
        ShopOrderLine(
          id: 3,
          productId: 1,
          skuId: 12,
          productTitle: '小马谷纪念徽章套装',
          skuName: '云宝黛茜款',
          imageUrl: 'asset:assets/demo/wonderbolt.webp',
          unitPricePoints: 280,
          quantity: 1,
          lineTotalPoints: 280,
        ),
      ],
    ),
  ];

  static Map<int, AfterSaleDetail> _buildInitialDemoClaims() {
    const rejectedClaim = AfterSaleClaim(
      id: 9001,
      orderId: 1001,
      orderNo: 'EYPA202612280001',
      buyerUserId: 1,
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      type: AfterSaleType.returnAndRefund,
      status: AfterSaleStatus.rejected,
      reason: '收到的典藏画册封面边角有明显折损，希望能退货退款。',
      resolutionNote: '外箱打包完好，疑似运输轻微挤压，暂不支持全额退货。',
      dueAt: '2027-01-04 12:00',
      paymentMethod: 'BALANCE',
      refundAmount: '68.00',
      createdAt: '2026-12-28 11:00',
    );
    const awaitingReturnClaim = AfterSaleClaim(
      id: 9002,
      orderId: 1002,
      orderNo: 'EYPA202612270002',
      buyerUserId: 1,
      merchantId: 1,
      merchantName: 'EYPA 周边工坊',
      type: AfterSaleType.returnAndRefund,
      status: AfterSaleStatus.awaitingReturn,
      reason: '徽章背面蝴蝶扣松动，申请退货退款。',
      dueAt: '2027-01-05 18:00',
      returnReceiverName: 'EYPA 售后仓',
      returnReceiverPhone: '13900005678',
      returnReceiverAddress: '上海市徐汇区坎特洛特园区 2 号楼售后部',
      paymentMethod: 'BALANCE',
      refundAmount: '28.00',
      createdAt: '2026-12-27 15:30',
    );
    return {
      9001: AfterSaleDetail(
        claim: rejectedClaim,
        events: [
          AfterSaleEvent(
            toStatus: AfterSaleStatus.requested,
            actor: AfterSaleActor.buyer,
            actorId: 1,
            note: '收到的典藏画册封面边角有明显折损，希望能退货退款。',
            createdAt: '2026-12-28 11:00',
            evidences: const [
              AfterSaleEvidence(
                assetId: 8001,
                url: 'asset:assets/demo/gallery.webp',
                mimeType: 'image/webp',
                byteSize: 245760,
                width: 1200,
                height: 900,
              ),
            ],
          ),
          AfterSaleEvent(
            fromStatus: AfterSaleStatus.requested,
            toStatus: AfterSaleStatus.rejected,
            actor: AfterSaleActor.merchant,
            actorId: 2,
            note: '外箱打包完好，疑似运输轻微挤压，暂不支持全额退货。',
            createdAt: '2026-12-28 16:45',
            evidences: const [
              AfterSaleEvidence(
                assetId: 8002,
                url: 'asset:assets/demo/wonderbolt.webp',
                mimeType: 'image/webp',
                byteSize: 198400,
                width: 1080,
                height: 810,
              ),
            ],
          ),
        ],
      ),
      9002: AfterSaleDetail(
        claim: awaitingReturnClaim,
        events: [
          AfterSaleEvent(
            toStatus: AfterSaleStatus.requested,
            actor: AfterSaleActor.buyer,
            actorId: 1,
            note: '徽章背面蝴蝶扣松动，申请退货退款。',
            createdAt: '2026-12-27 15:30',
          ),
          AfterSaleEvent(
            fromStatus: AfterSaleStatus.requested,
            toStatus: AfterSaleStatus.awaitingReturn,
            actor: AfterSaleActor.merchant,
            actorId: 2,
            note: '已同意退货退款，请按退货地址寄回并填写运单号。',
            createdAt: '2026-12-27 17:10',
          ),
        ],
      ),
    };
  }

  @override
  Future<PageSlice<ShopOrder>> orders(
    int page, {
    OrderStatus? status,
    String? keyword,
  }) async {
    if (page > 1) return PageSlice(const [], false);
    final query = (keyword?.trim() ?? '').toLowerCase();
    final items = _demoOrders
        .where((o) {
          if (status != null && o.status != status) return false;
          if (query.isEmpty) return true;
          return o.orderNo.toLowerCase().contains(query) ||
              o.merchantName.toLowerCase().contains(query) ||
              o.lines.any(
                (line) =>
                    line.productTitle.toLowerCase().contains(query) ||
                    line.skuName.toLowerCase().contains(query),
              );
        })
        .toList(growable: false);
    return PageSlice(items, false);
  }

  @override
  Future<ShopOrder> orderDetail(int orderId) async =>
      _demoOrders.firstWhere((o) => o.id == orderId, orElse: () => _offline());

  @override
  Future<ShopOrder> payOrderWithWallet(
    int orderId, {
    required bool usePoints,
  }) async => _offline();

  @override
  Future<List<OnlinePaymentChannel>> paymentChannels() async => const [];

  @override
  Future<CashOrderPayment> payOrderOnline(
    int orderId, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async => _offline();

  @override
  Future<ShopOrder> syncOrderPayment(int orderId) async => _offline();

  @override
  Future<PaymentGroupLaunchResult> payOrdersBatch(
    List<int> orderIds, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async => _offline();

  @override
  Future<PaymentGroupSyncResult> syncPaymentGroup(int groupId) async =>
      _offline();

  @override
  Future<WalletRechargeInitiation> initiateWalletRecharge({
    required String amount,
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async => _offline();

  @override
  Future<WalletRechargeResult> syncWalletRecharge(String payNo) async =>
      _offline();

  @override
  Future<ShopOrder> cancelOrder(int orderId) async => _offline();

  @override
  Future<ShopOrder> confirmReceipt(int orderId) async => _offline();

  final Map<int, Map<int, MyOrderEvaluation>> _demoEvaluations = {};
  int _nextEvaluationId = 7001;

  @override
  Future<List<MyOrderEvaluation>> orderEvaluations(int orderId) async {
    final map = _demoEvaluations[orderId];
    if (map == null || map.isEmpty) return const [];
    return List.unmodifiable(map.values);
  }

  @override
  Future<MyOrderEvaluation> submitOrderLineEvaluation(
    int orderId,
    int lineId, {
    required int score,
    required String content,
    List<String> imageUrls = const [],
    bool anonymous = false,
  }) async {
    if (score < 1 || score > 5) {
      throw const ApiException('请选择 1 到 5 星评分');
    }
    final trimmed = content.trim();
    if (trimmed.length > MyOrderEvaluation.maxContentLength) {
      throw const ApiException(
        '评价内容不能超过 ${MyOrderEvaluation.maxContentLength} 字',
      );
    }
    final uniqueImages = <String>[];
    for (final raw in imageUrls) {
      final url = raw.trim();
      if (url.isEmpty || uniqueImages.contains(url)) continue;
      uniqueImages.add(url);
    }
    if (uniqueImages.length > MyOrderEvaluation.maxImages) {
      throw const ApiException('评价图片最多上传 ${MyOrderEvaluation.maxImages} 张');
    }
    final orderMap = _demoEvaluations.putIfAbsent(orderId, () => {});
    if (orderMap.containsKey(lineId)) {
      throw const ApiException('该商品已评价', statusCode: 409);
    }
    final created = MyOrderEvaluation(
      id: _nextEvaluationId++,
      orderLineId: lineId,
      score: score,
      content: trimmed,
      imageUrls: uniqueImages,
      anonymous: anonymous,
      createdAt: '2026-12-29',
    );
    orderMap[lineId] = created;
    return created;
  }

  @override
  Future<String> uploadEvaluationImage(UploadableImage image) async {
    if (image.bytes.isEmpty) {
      throw const ApiException('所选图片为空，请重新选择');
    }
    if (image.bytes.length > 15 * 1024 * 1024) {
      throw const ApiException('图片超过 15 MB 大小限制', statusCode: 413);
    }
    final id = _nextEvidenceId++;
    return id.isEven
        ? 'asset:assets/demo/gallery.webp'
        : 'asset:assets/demo/wonderbolt.webp';
  }

  @override
  Future<PageSlice<AfterSaleClaim>> afterSales(int page) async {
    if (page > 1) return PageSlice(const [], false);
    final items = _demoClaims.values.map((d) => d.claim).toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return PageSlice(items, false);
  }

  @override
  Future<List<AfterSaleClaim>> orderAfterSales(int orderId) async {
    final items =
        _demoClaims.values
            .map((d) => d.claim)
            .where((c) => c.orderId == orderId)
            .toList()
          ..sort((a, b) => b.id.compareTo(a.id));
    return List.unmodifiable(items);
  }

  @override
  Future<AfterSaleDetail> afterSaleDetail(int afterSaleId) async {
    final detail = _demoClaims[afterSaleId];
    if (detail == null) {
      throw const ApiException('售后单不存在', statusCode: 404);
    }
    return detail;
  }

  @override
  Future<AfterSaleEvidence> uploadAfterSaleEvidence(
    UploadableImage image,
  ) async {
    if (image.bytes.isEmpty) {
      throw const ApiException('所选图片为空，请重新选择');
    }
    if (image.bytes.length > 15 * 1024 * 1024) {
      throw const ApiException('图片超过 15 MB 大小限制', statusCode: 413);
    }
    final mime = image.mimeType.trim().toLowerCase();
    if (mime != 'image/jpeg' && mime != 'image/png' && mime != 'image/webp') {
      throw const ApiException('仅支持 JPEG、PNG 或 WebP 格式的凭证图片');
    }
    final assetId = _nextEvidenceId++;
    final evidence = AfterSaleEvidence(
      assetId: assetId,
      url: assetId.isEven
          ? 'asset:assets/demo/gallery.webp'
          : 'asset:assets/demo/wonderbolt.webp',
      mimeType: mime,
      byteSize: image.bytes.length,
    );
    _uploadedDemoEvidence[assetId] = evidence;
    return evidence;
  }

  @override
  Future<AfterSaleClaim> applyAfterSale({
    required int orderId,
    required AfterSaleType type,
    required String reason,
    List<int> evidenceAssetIds = const [],
  }) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) throw const ApiException('请写明申请售后的原因');
    if (evidenceAssetIds.length > 6) {
      throw const ApiException('单次最多上传 6 张凭证图片');
    }
    final order = _demoOrders.firstWhere(
      (o) => o.id == orderId,
      orElse: () => ShopOrder(
        id: orderId,
        orderNo: 'DEMO-$orderId',
        merchantId: 1,
        merchantName: 'EYPA 周边工坊',
        status: OrderStatus.shipped,
        totalAmount: '68.00',
      ),
    );
    final id = _nextClaimId++;
    final claim = AfterSaleClaim(
      id: id,
      orderId: order.id,
      orderNo: order.orderNo,
      buyerUserId: 1,
      merchantId: order.merchantId,
      merchantName: order.merchantName,
      type: type,
      status: AfterSaleStatus.requested,
      reason: trimmed,
      dueAt: '2026-12-31 12:00',
      paymentMethod: order.paymentMethod,
      refundAmount: order.totalPoints > 0 && order.totalAmount == '0.00'
          ? null
          : order.totalAmount,
      refundPoints: order.totalPoints,
      createdAt: '2026-12-29 10:00',
    );
    final evidences = [
      for (final assetId in evidenceAssetIds)
        _uploadedDemoEvidence[assetId] ??
            AfterSaleEvidence(
              assetId: assetId,
              url: 'asset:assets/demo/gallery.webp',
              mimeType: 'image/jpeg',
              byteSize: 102400,
            ),
    ];
    _demoClaims[id] = AfterSaleDetail(
      claim: claim,
      events: [
        AfterSaleEvent(
          toStatus: AfterSaleStatus.requested,
          actor: AfterSaleActor.buyer,
          actorId: 1,
          note: trimmed,
          createdAt: '2026-12-29 10:00',
          evidences: evidences,
        ),
      ],
    );
    return claim;
  }

  @override
  Future<AfterSaleClaim> withdrawAfterSale(int afterSaleId) async {
    final current = await afterSaleDetail(afterSaleId);
    if (!current.claim.status.canWithdraw) {
      throw const ApiException('当前状态不可撤回售后');
    }
    final updated = AfterSaleClaim(
      id: current.claim.id,
      orderId: current.claim.orderId,
      orderNo: current.claim.orderNo,
      buyerUserId: current.claim.buyerUserId,
      merchantId: current.claim.merchantId,
      merchantName: current.claim.merchantName,
      type: current.claim.type,
      status: AfterSaleStatus.withdrawn,
      reason: current.claim.reason,
      resolutionNote: current.claim.resolutionNote,
      returnReceiverName: current.claim.returnReceiverName,
      returnReceiverPhone: current.claim.returnReceiverPhone,
      returnReceiverAddress: current.claim.returnReceiverAddress,
      returnCarrier: current.claim.returnCarrier,
      returnTrackingNo: current.claim.returnTrackingNo,
      returnShippedAt: current.claim.returnShippedAt,
      paymentMethod: current.claim.paymentMethod,
      refundAmount: current.claim.refundAmount,
      refundPoints: current.claim.refundPoints,
      createdAt: current.claim.createdAt,
      closedAt: '2026-12-29 10:10',
    );
    _demoClaims[afterSaleId] = AfterSaleDetail(
      claim: updated,
      events: [
        ...current.events,
        AfterSaleEvent(
          fromStatus: current.claim.status,
          toStatus: AfterSaleStatus.withdrawn,
          actor: AfterSaleActor.buyer,
          actorId: 1,
          note: '买家主动撤回售后申请',
          createdAt: '2026-12-29 10:10',
        ),
      ],
      refunds: current.refunds,
    );
    return updated;
  }

  @override
  Future<AfterSaleClaim> shipAfterSaleReturn(
    int afterSaleId, {
    required String carrier,
    required String trackingNo,
  }) async {
    final current = await afterSaleDetail(afterSaleId);
    if (!current.claim.status.canShipReturn) {
      throw const ApiException('当前状态无需填写退货物流');
    }
    final trimmedCarrier = carrier.trim();
    final trimmedTracking = trackingNo.trim();
    if (trimmedCarrier.isEmpty || trimmedTracking.isEmpty) {
      throw const ApiException('请完整填写物流公司与运单号');
    }
    final updated = AfterSaleClaim(
      id: current.claim.id,
      orderId: current.claim.orderId,
      orderNo: current.claim.orderNo,
      buyerUserId: current.claim.buyerUserId,
      merchantId: current.claim.merchantId,
      merchantName: current.claim.merchantName,
      type: current.claim.type,
      status: AfterSaleStatus.returnShipped,
      reason: current.claim.reason,
      resolutionNote: current.claim.resolutionNote,
      dueAt: '2027-01-08 18:00',
      returnReceiverName: current.claim.returnReceiverName,
      returnReceiverPhone: current.claim.returnReceiverPhone,
      returnReceiverAddress: current.claim.returnReceiverAddress,
      returnCarrier: trimmedCarrier,
      returnTrackingNo: trimmedTracking,
      returnShippedAt: '2026-12-29 10:15',
      paymentMethod: current.claim.paymentMethod,
      refundAmount: current.claim.refundAmount,
      refundPoints: current.claim.refundPoints,
      createdAt: current.claim.createdAt,
    );
    _demoClaims[afterSaleId] = AfterSaleDetail(
      claim: updated,
      events: [
        ...current.events,
        AfterSaleEvent(
          fromStatus: current.claim.status,
          toStatus: AfterSaleStatus.returnShipped,
          actor: AfterSaleActor.buyer,
          actorId: 1,
          note: '已寄回：$trimmedCarrier $trimmedTracking',
          createdAt: '2026-12-29 10:15',
        ),
      ],
      refunds: current.refunds,
    );
    return updated;
  }

  @override
  Future<AfterSaleClaim> escalateAfterSale(
    int afterSaleId, {
    String? rebuttalNote,
    List<int> evidenceAssetIds = const [],
  }) async {
    final current = await afterSaleDetail(afterSaleId);
    if (!current.claim.status.canEscalate) {
      throw const ApiException('当前状态不可申请平台介入');
    }
    if (evidenceAssetIds.length > 6) {
      throw const ApiException('单次最多上传 6 张凭证图片');
    }
    final trimmedNote = rebuttalNote?.trim() ?? '';
    final evidences = [
      for (final assetId in evidenceAssetIds)
        _uploadedDemoEvidence[assetId] ??
            AfterSaleEvidence(
              assetId: assetId,
              url: 'asset:assets/demo/gallery.webp',
              mimeType: 'image/jpeg',
              byteSize: 102400,
            ),
    ];
    final updated = AfterSaleClaim(
      id: current.claim.id,
      orderId: current.claim.orderId,
      orderNo: current.claim.orderNo,
      buyerUserId: current.claim.buyerUserId,
      merchantId: current.claim.merchantId,
      merchantName: current.claim.merchantName,
      type: current.claim.type,
      status: AfterSaleStatus.escalated,
      reason: current.claim.reason,
      resolutionNote: current.claim.resolutionNote,
      returnReceiverName: current.claim.returnReceiverName,
      returnReceiverPhone: current.claim.returnReceiverPhone,
      returnReceiverAddress: current.claim.returnReceiverAddress,
      returnCarrier: current.claim.returnCarrier,
      returnTrackingNo: current.claim.returnTrackingNo,
      returnShippedAt: current.claim.returnShippedAt,
      paymentMethod: current.claim.paymentMethod,
      refundAmount: current.claim.refundAmount,
      refundPoints: current.claim.refundPoints,
      createdAt: current.claim.createdAt,
    );
    _demoClaims[afterSaleId] = AfterSaleDetail(
      claim: updated,
      events: [
        ...current.events,
        AfterSaleEvent(
          fromStatus: current.claim.status,
          toStatus: AfterSaleStatus.escalated,
          actor: AfterSaleActor.buyer,
          actorId: 1,
          note: trimmedNote,
          createdAt: '2026-12-29 10:20',
          evidences: evidences,
        ),
      ],
      refunds: current.refunds,
    );
    return updated;
  }

  @override
  void clear() {
    _demoOrders = _buildInitialDemoOrders();
    _demoClaims = _buildInitialDemoClaims();
    _uploadedDemoEvidence.clear();
  }
}

class DemoLiteratureRepository implements LiteratureRepository {
  @override
  Future<LiteratureChapter> readChapter(int articleId, int chapterId) async =>
      _offline();

  @override
  Future<LiteratureReadingProgress?> fetchReadingProgress(
    int articleId,
  ) async => null;

  @override
  Future<LiteratureReadingProgress> saveReadingProgress(
    LiteratureReadingProgress progress,
  ) async => _offline();

  @override
  void clear() {}
}
