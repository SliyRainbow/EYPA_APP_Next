import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../core/media/media_access_coordinator.dart';
import '../../core/network/api_client.dart';
import '../../domain/models/collection_folder.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/content_section.dart';
import '../../domain/models/following_feed.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/recommendation_preferences.dart';
import '../../domain/models/resource.dart';
import '../../domain/repositories/resource_repository.dart';
import 'next_client.dart';
import 'next_enum_codec.dart';
import 'next_cursor_pager.dart';
import 'next_response.dart';
import 'resource_mapper.dart';

class NextResourceRepository
    implements ResourceRepository, ResourceReactionRepository {
  NextResourceRepository(this.client, {this.media});

  static final RegExp _danmakuColorPattern = RegExp(r'^#[0-9A-F]{6}$');

  final NextClient client;
  final MediaAccessCoordinator? media;
  final _cursor = NextCursorPager<Resource>();
  final _followingCursor = NextCursorPager<FollowingFeedItem>();
  final _followingMeta =
      <String, ({bool followingAnyone, String? nextCursor})>{};
  final _details = <String, Future<Resource>>{};
  final _reactions = <int, Resource>{};
  final _lyricsCache = <String, String>{};
  final _subtitleCache = <String, String>{};
  List<TaxonomyTerm>? _taxonomyCache;

  Resource _decode(JsonMap value, {String? reason}) =>
      decodeResource(value, client.api.baseUri, recommendationReason: reason);

  @override
  Future<PageSlice<Resource>> recommendations(
    int page, {
    required int seed,
  }) async {
    final reasonsById = <String, String>{};
    return _cursor.page(
      '${client.session.generation}:recommendations:$seed',
      page,
      (cursor) async {
        final raw = jsonObject(
          await client.request(
            'GET',
            '/api/v1/recommendations',
            query: {
              'size': cursor == null ? '12' : '20',
              'cursor': ?cursor,
              if (cursor == null) 'seed': '$seed',
            },
          ),
        );
        if (raw['reasons'] is List) {
          for (final entry in objects(raw['reasons'])) {
            final articleId = '${entry['articleId'] ?? ''}';
            final label = formatRecommendationReason(entry);
            if (articleId.isNotEmpty && label != null) {
              reasonsById[articleId] = label;
            }
          }
        }
        return raw;
      },
      (item) => _decode(item, reason: reasonsById['${item['id'] ?? ''}']),
    );
  }

  @override
  Future<PageSlice<Resource>> latestFeed(int page) => _cursor.page(
    '${client.session.generation}:feed:ALL:latest',
    page,
    (cursor) async => jsonObject(
      await client.request(
        'GET',
        '/api/v1/content/feed',
        query: {
          'type': 'all',
          'sort': 'latest',
          'size': '20',
          'cursor': ?cursor,
        },
      ),
    ),
    _decode,
  );

  static String? _followingSourceQuery(FollowingFeedSource source) =>
      switch (source) {
        FollowingFeedSource.all => null,
        FollowingFeedSource.content => 'CONTENT',
        FollowingFeedSource.forumTopic => 'FORUM_TOPIC',
      };

  FollowingFeedItem _decodeFollowingEntry(JsonMap entry) {
    final kind = '${entry['kind'] ?? ''}'.toUpperCase();
    final publishedAt = nextTimestamp(entry['publishedAt']);
    if (kind == 'FORUM_TOPIC' && entry['topic'] is Map) {
      final topic = jsonObject(entry['topic']);
      final author = objectOrEmpty(topic['author']);
      final tags = <String>[];
      var topicSubject = '';
      if (topic['labels'] is List) {
        for (final rawLabel in topic['labels'] as List) {
          if (rawLabel is Map) {
            final labelKind = '${rawLabel['kind'] ?? ''}'.toUpperCase();
            final name = plainText(rawLabel['name']).trim();
            if (name.isEmpty) continue;
            if (labelKind == 'TOPIC' && topicSubject.isEmpty) {
              topicSubject = name;
            } else if (!tags.contains(name)) {
              tags.add(name);
            }
          }
        }
      }
      final images = <String>[];
      if (topic['images'] is List) {
        for (final rawImage in topic['images'] as List) {
          final image = '${rawImage ?? ''}'.trim();
          if (image.isNotEmpty) images.add(image);
        }
      }
      final topicPublishedAt = nextTimestamp(
        topic['publishedAt'] ?? entry['publishedAt'],
      );
      final excerpt = plainText(topic['excerpt']).trim();
      final favorited = entry['favorited'] == true;
      final post = CommunityPost(
        id: identifier(topic['id']),
        title: plainText(topic['title']).trim(),
        author: plainText(author['displayName'] ?? '用户').trim(),
        authorId: number(author['id']),
        avatar: '${author['avatarUrl'] ?? ''}'.trim(),
        body: excerpt,
        plate: plainText(topic['boardName']).trim(),
        boardSlug: '${topic['boardSlug'] ?? ''}'.trim(),
        topicSubject: topicSubject,
        type: '${topic['type'] ?? 'DISCUSSION'}',
        solved: topic['solved'] == true,
        date: topicPublishedAt,
        cover: '${topic['coverImage'] ?? ''}'.trim(),
        replies: number(topic['replyCount']),
        views: number(topic['viewCount']),
        favorites: number(topic['favoriteCount']),
        isFavorited: favorited,
        tags: tags,
      );
      return FollowingForumTopicItem(
        topic: post,
        publishedAt: topicPublishedAt.isNotEmpty
            ? topicPublishedAt
            : publishedAt,
        excerpt: excerpt,
        images: images,
        previewWithheld: topic['previewWithheld'] == true,
        viewAccess: '${topic['viewAccess'] ?? 'PUBLIC'}'.toUpperCase(),
        favorited: favorited,
      );
    }
    final content = jsonObject(entry['content']);
    final decoded = _decode(content);
    final liked = entry['liked'] == true;
    final resource = liked
        ? decoded.copyWith(like: LikeState(true, decoded.likes))
        : decoded;
    return FollowingContentItem(
      content: resource,
      publishedAt: publishedAt.isNotEmpty ? publishedAt : resource.date,
      liked: liked,
    );
  }

  @override
  Future<FollowingFeedPage> followingFeed(
    int page, {
    FollowingFeedSource source = FollowingFeedSource.all,
    int? authorId,
  }) async {
    final normalizedAuthorId = authorId != null && authorId > 0
        ? authorId
        : null;
    final authorKey = normalizedAuthorId == null
        ? 'all'
        : '$normalizedAuthorId';
    final key =
        '${client.session.generation}:feed:following:${source.name}:$authorKey';
    final sourceParam = _followingSourceQuery(source);
    final slice = await _followingCursor.page(key, page, (cursor) async {
      final raw = jsonObject(
        await client.request(
          'GET',
          '/api/v1/feed/following',
          requireLogin: true,
          query: {
            'source': ?sourceParam,
            if (normalizedAuthorId != null) 'author': '$normalizedAuthorId',
            'size': '20',
            'cursor': ?cursor,
          },
        ),
      );
      final rawCursor = raw['nextCursor'];
      final nextCursor = rawCursor == null || '$rawCursor'.isEmpty
          ? null
          : '$rawCursor';
      final followingAnyone = raw['followingAnyone'] is bool
          ? raw['followingAnyone'] as bool
          : true;
      _followingMeta['$key:$page'] = (
        followingAnyone: followingAnyone,
        nextCursor: nextCursor,
      );
      final validItems = <JsonMap>[];
      for (final entry in objects(raw['items'] ?? const [])) {
        final kind = '${entry['kind'] ?? ''}'.toUpperCase();
        if ((kind == 'CONTENT' && entry['content'] is Map) ||
            (kind == 'FORUM_TOPIC' && entry['topic'] is Map)) {
          validItems.add(entry);
        }
      }
      return {
        'items': validItems,
        'nextCursor': raw['nextCursor'],
        'hasMore': raw['hasMore'] == true,
      };
    }, _decodeFollowingEntry);
    final meta = _followingMeta['$key:$page'];
    return FollowingFeedPage(
      slice.items,
      slice.hasMore,
      followingAnyone: meta?.followingAnyone ?? true,
      nextCursor: meta?.nextCursor,
    );
  }

  @override
  Future<List<SuggestedCreator>> suggestedCreators({int size = 8}) async {
    final clampedSize = size.clamp(1, 24);
    final raw = await client.request(
      'GET',
      '/api/v1/feed/following/suggestions',
      requireLogin: true,
      query: {'size': '$clampedSize'},
    );
    if (raw is! List) return const [];
    final creators = <SuggestedCreator>[];
    for (final item in objects(raw)) {
      final id = int.tryParse('${item['id']}') ?? 0;
      if (id <= 0) continue;
      final name = plainText(item['displayName']).trim();
      creators.add(
        SuggestedCreator(
          id: id,
          displayName: name.isEmpty ? '创作者' : name,
          avatarUrl: '${item['avatarUrl'] ?? ''}'.trim(),
          bio: plainText(item['bio']).trim(),
          level: number(item['level']),
          works: number(item['works']),
          likes: number(item['likes']),
        ),
      );
    }
    return List.unmodifiable(creators);
  }

  @override
  Future<PageSlice<Resource>> page(
    int page, {
    String? query,
    int? category,
  }) async {
    if (query != null && query.trim().isNotEmpty) {
      return searchAll(page, query: query, category: category);
    }
    if (category == null) return latestFeed(page);
    return categoryFeed(page, category: category);
  }

  static const _categoryFeedSorts = {'latest', 'trending', 'recommended'};

  @override
  Future<PageSlice<Resource>> categoryFeed(
    int page, {
    required int category,
    String? taxonomyKey,
    String sort = 'latest',
  }) {
    final type = nextContentTypes[category];
    final normalizedKey = taxonomyKey?.trim().toLowerCase();
    final hasKey = normalizedKey != null && normalizedKey.isNotEmpty;
    final candidateSort = sort.trim().toLowerCase();
    final normalizedSort = _categoryFeedSorts.contains(candidateSort)
        ? candidateSort
        : 'latest';
    final isRecommended = normalizedSort == 'recommended';
    return _cursor.page(
      '${client.session.generation}:feed:$type:$normalizedSort:${hasKey ? normalizedKey : ''}',
      page,
      (cursor) async => jsonObject(
        await client.request(
          'GET',
          isRecommended ? '/api/v1/recommendations' : '/api/v1/content/feed',
          query: {
            'type': type,
            if (!isRecommended) 'sort': normalizedSort,
            'size': '20',
            if (hasKey) 'category': normalizedKey,
            'cursor': ?cursor,
          },
        ),
      ),
      _decode,
    );
  }

  @override
  Future<List<TaxonomyTerm>> taxonomyTerms({ResourceKind? kind}) async {
    var all = _taxonomyCache;
    if (all == null) {
      final raw = jsonObject(
        await client.request(
          'GET',
          '/api/v1/content/taxonomy',
          query: {'activeOnly': 'true'},
        ),
      );
      final parsed = <TaxonomyTerm>[];
      for (final item in objects(raw['terms'] ?? const [])) {
        final rawType = '${item['articleType'] ?? ''}'.toUpperCase();
        final typeIndex = nextContentTypes.indexOf(rawType);
        if (typeIndex < 0) continue;
        final termId = int.tryParse('${item['id']}') ?? 0;
        final key = '${item['key'] ?? ''}'.trim();
        final nameZh = plainText(item['nameZh']).trim();
        if (termId <= 0 || key.isEmpty || nameZh.isEmpty) continue;
        final rawParent = item['parentId'];
        final parentId = rawParent == null ? null : int.tryParse('$rawParent');
        parsed.add(
          TaxonomyTerm(
            id: termId,
            kind: ResourceKind.values[typeIndex],
            key: key,
            nameZh: nameZh,
            nameEn: plainText(item['nameEn']).trim(),
            description: plainText(item['description']).trim(),
            icon: '${item['icon'] ?? ''}'.trim(),
            parentId: parentId != null && parentId > 0 ? parentId : null,
            position: number(item['position']),
          ),
        );
      }
      all = List.unmodifiable(parsed);
      _taxonomyCache = all;
    }
    if (kind == null) return all;
    return List.unmodifiable(all.where((item) => item.kind == kind));
  }

  @override
  Future<List<String>> searchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final raw = await client.request(
      'GET',
      '/api/v1/search/suggest',
      query: {'keyword': trimmed},
    );
    if (raw is! List) return const [];
    return List.unmodifiable([
      for (final item in raw)
        if (plainText(item).trim().isNotEmpty) plainText(item).trim(),
    ]);
  }

  @override
  Future<List<TrendingSearchTerm>> trendingSearchTerms({int limit = 10}) async {
    final clampedLimit = limit.clamp(1, 10);
    final raw = await client.request(
      'GET',
      '/api/v1/search/trending',
      query: {'limit': '$clampedLimit'},
    );
    if (raw is! List) return const [];
    final parsed = <TrendingSearchTerm>[];
    for (final item in objects(raw)) {
      final term = plainText(item['term']).trim();
      if (term.isEmpty) continue;
      final rawTagId = item['tagId'];
      final tagIdText = rawTagId == null ? null : '$rawTagId'.trim();
      final tagId = tagIdText == null || tagIdText.isEmpty ? null : tagIdText;
      final rawScore = item['score'];
      final score = rawScore is num && rawScore.isFinite
          ? rawScore.toDouble()
          : (double.tryParse('${rawScore ?? ''}') ?? 0.0);
      parsed.add(
        TrendingSearchTerm(
          term: term,
          tagId: tagId,
          count: number(item['count']),
          score: score.isFinite ? score : 0.0,
        ),
      );
      if (parsed.length >= clampedLimit) break;
    }
    return List.unmodifiable(parsed);
  }

  @override
  Future<SearchOverview?> searchOverview(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;
    final raw = await client.request(
      'GET',
      '/api/v1/search/overview',
      query: {'keyword': trimmed},
    );
    if (raw is! Map) return null;
    final map = jsonObject(raw);
    return SearchOverview(
      videoCount: number(map['videoCount']),
      musicCount: number(map['musicCount']),
      galleryCount: number(map['galleryCount']),
      literatureCount: number(map['literatureCount']),
      gameCount: number(map['gameCount']),
      topicCount: number(map['topicCount']),
      userCount: number(map['userCount']),
    );
  }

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
    final type = category == null ? 'ALL' : nextContentTypes[category];
    final trimmedTag = tag?.trim() ?? '';
    final normalizedTags = SearchFilter.normalizeTags(tags);
    final normalizedExcludeTags = SearchFilter.normalizeTags(excludeTags);
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/search/result',
        query: {
          'keyword': query.trim(),
          'type': type,
          'page': '$page',
          'size': '20',
          if (trimmedTag.isNotEmpty) 'tag': trimmedTag,
          if (sort != null) 'sort': sort.wireValue,
          if (publishedWithin != null)
            'publishedWithin': publishedWithin.wireValue,
          if (normalizedTags.isNotEmpty) 'tags': normalizedTags.join(','),
          if (normalizedExcludeTags.isNotEmpty)
            'excludeTags': normalizedExcludeTags.join(','),
        },
      ),
      _decode,
    );
  }

  @override
  Future<Resource> detail(int id) {
    final key = '${client.session.generation}:$id';
    final cached = _details.remove(key);
    if (cached != null) {
      _details[key] = cached;
      return cached;
    }
    late final Future<Resource> pending;
    pending = _detail(id).catchError((Object error, StackTrace stack) {
      if (identical(_details[key], pending)) _details.remove(key);
      Error.throwWithStackTrace(error, stack);
    });
    _details[key] = pending;
    while (_details.length > 30) {
      _details.remove(_details.keys.first);
    }
    return pending;
  }

  Future<Resource> _detail(int id) async {
    final owner = client.session.generation;
    final resource = _decode(
      jsonObject(await client.request('GET', '/api/v1/content/articles/$id')),
    );
    _checkOwner(owner);
    _reactions[id] = resource;
    while (_reactions.length > 30) {
      _reactions.remove(_reactions.keys.first);
    }
    return resource;
  }

  @override
  Future<({bool liked, bool collected})> reactionStatus(int id) async {
    final owner = client.session.generation;
    final states = await Future.wait([
      client.request(
        'GET',
        '/api/v1/interaction/articles/$id/status',
        requireLogin: true,
      ),
      client.request(
        'GET',
        '/api/v1/collections/articles/$id/status',
        requireLogin: true,
      ),
    ]);
    _checkOwner(owner);
    final liked = jsonObject(states[0])['liked'];
    final collected = jsonObject(states[1])['collected'];
    if (liked is! bool || collected is! bool) {
      throw const ApiException('互动状态暂不可用');
    }
    final old = _reactions[id];
    if (old != null) {
      _reactions[id] = old.copyWith(
        like: LikeState(liked, old.likes),
        isFavorited: collected,
      );
    }
    return (liked: liked, collected: collected);
  }

  @override
  Future<List<ContentSection>> sections() async => List.unmodifiable([
    const ContentSection(null, '推荐'),
    for (final kind in ResourceKind.values)
      ContentSection(kind.index, kind.label),
  ]);

  CollectionFolder _decodeCollectionFolder(JsonMap map) {
    final rawDesc = map['description'] == null
        ? null
        : plainText(map['description']).trim();
    return CollectionFolder(
      id: identifier(map['id']),
      name: plainText(map['name']).trim(),
      description: rawDesc == null || rawDesc.isEmpty ? null : rawDesc,
      visibility: decodeCollectionVisibility(
        '${map['visibility'] ?? 'PUBLIC'}',
      ),
      isDefault: map['isDefault'] == true,
      itemCount: number(map['itemCount']),
      createdAt: nextTimestamp(map['createdAt']),
      updatedAt: nextTimestamp(map['updatedAt']),
    );
  }

  @override
  Future<PageSlice<Resource>> favorites(
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  }) async {
    final id = client.session.profile?.id;
    if (id == null) throw const ApiException('请先登录');
    return userFavorites(
      id,
      page,
      collectionId: collectionId,
      type: type,
      keyword: keyword,
      requireLogin: true,
    );
  }

  @override
  Future<PageSlice<Resource>> userFavorites(
    int userId,
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
    bool requireLogin = false,
  }) async {
    final wireType = type == null ? null : nextContentTypes[type.index];
    final trimmedKeyword = keyword?.trim() ?? '';
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/collections/users/$userId/articles',
        query: {
          'page': '$page',
          'size': '20',
          if (collectionId != null) 'collectionId': '$collectionId',
          'type': ?wireType,
          if (trimmedKeyword.isNotEmpty) 'keyword': trimmedKeyword,
        },
        requireLogin: requireLogin,
      ),
      _decode,
    );
  }

  @override
  Future<List<CollectionFolder>> collectionFolders() async => List.unmodifiable(
    objects(
      await client.request('GET', '/api/v1/collections', requireLogin: true),
    ).map(_decodeCollectionFolder),
  );

  @override
  Future<List<CollectionFolder>> userCollectionFolders(int userId) async =>
      List.unmodifiable(
        objects(
          await client.request('GET', '/api/v1/users/$userId/collections'),
        ).map(_decodeCollectionFolder),
      );

  @override
  Future<CollectionFolder> createCollectionFolder({
    required String name,
    String? description,
    CollectionVisibility visibility = CollectionVisibility.publicCollection,
  }) async {
    final trimmedDesc = description?.trim();
    final res = jsonObject(
      await client.request(
        'POST',
        '/api/v1/collections',
        requireLogin: true,
        body: {
          'name': name.trim(),
          if (trimmedDesc != null && trimmedDesc.isNotEmpty)
            'description': trimmedDesc,
          'visibility': visibility.wireValue,
        },
      ),
    );
    return _decodeCollectionFolder(res);
  }

  @override
  Future<CollectionFolder> updateCollectionFolder(
    int collectionId, {
    String? name,
    String? description,
    CollectionVisibility? visibility,
  }) async {
    final res = jsonObject(
      await client.request(
        'PATCH',
        '/api/v1/collections/$collectionId',
        requireLogin: true,
        body: {
          if (name != null) 'name': name.trim(),
          if (description != null) 'description': description.trim(),
          if (visibility != null) 'visibility': visibility.wireValue,
        },
      ),
    );
    return _decodeCollectionFolder(res);
  }

  @override
  Future<bool> deleteCollectionFolder(int collectionId) async {
    final res = await client.request(
      'DELETE',
      '/api/v1/collections/$collectionId',
      requireLogin: true,
    );
    return res == true;
  }

  @override
  Future<bool> addArticleToCollection(int collectionId, int articleId) async {
    final owner = client.session.generation;
    final res = await client.request(
      'PUT',
      '/api/v1/collections/$collectionId/articles/$articleId',
      requireLogin: true,
    );
    _checkOwner(owner);
    _details.remove('${client.session.generation}:$articleId');
    return res == true;
  }

  @override
  Future<bool> removeArticleFromCollection(
    int collectionId,
    int articleId,
  ) async {
    final owner = client.session.generation;
    final res = await client.request(
      'DELETE',
      '/api/v1/collections/$collectionId/articles/$articleId',
      requireLogin: true,
    );
    _checkOwner(owner);
    _details.remove('${client.session.generation}:$articleId');
    return res == true;
  }

  @override
  Future<ArticleCollectionMembership> articleCollectionMembership(
    int articleId,
  ) async {
    final owner = client.session.generation;
    final res = jsonObject(
      await client.request(
        'GET',
        '/api/v1/collections/articles/$articleId',
        requireLogin: true,
      ),
    );
    _checkOwner(owner);
    final rawIds = res['collectionIds'];
    final ids = rawIds is List
        ? rawIds
              .map((item) => int.tryParse('$item'))
              .whereType<int>()
              .where((id) => id > 0)
              .toList(growable: false)
        : const <int>[];
    final collected = res['collected'] == true || ids.isNotEmpty;
    return ArticleCollectionMembership(
      collected: collected,
      collectionIds: List.unmodifiable(ids),
    );
  }

  @override
  Future<CollectionVisibility> defaultCollectionVisibility() async {
    final res = jsonObject(
      await client.request(
        'GET',
        '/api/v1/collections/default/settings',
        requireLogin: true,
      ),
    );
    return decodeCollectionVisibility('${res['visibility'] ?? 'PUBLIC'}');
  }

  @override
  Future<CollectionVisibility> setDefaultCollectionVisibility(
    CollectionVisibility visibility,
  ) async {
    final res = jsonObject(
      await client.request(
        'PUT',
        '/api/v1/collections/default/settings',
        requireLogin: true,
        body: {'visibility': visibility.wireValue},
      ),
    );
    return decodeCollectionVisibility('${res['visibility'] ?? 'PUBLIC'}');
  }

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    final wireType = type == null ? null : nextContentTypes[type.index];
    final wireSort = switch (sort) {
      AuthorWorkSort.latest => null,
      AuthorWorkSort.views => 'VIEWS',
      AuthorWorkSort.likes => 'LIKES',
    };
    final trimmed = keyword?.trim();
    final normalizedKeyword = trimmed != null && trimmed.isNotEmpty
        ? (trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed)
        : null;
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/content/authors/$authorId/articles',
        query: {
          'page': '$page',
          'size': '20',
          'type': ?wireType,
          'sort': ?wireSort,
          'keyword': ?normalizedKeyword,
        },
      ),
      _decode,
    );
  }

  @override
  Future<List<Resource>> related(Resource resource) async => List.unmodifiable(
    objects(
      await client.request(
        'GET',
        '/api/v1/recommendations/related/${resource.id}',
        query: {'size': '6'},
      ),
    ).map(_decode).where((item) => item.id != resource.id).take(6),
  );

  @override
  Future<bool> setFavorite(int id, bool active) async {
    final owner = client.session.generation;
    await client.request(
      active ? 'PUT' : 'DELETE',
      '/api/v1/collections/default/articles/$id',
      requireLogin: true,
    );
    _checkOwner(owner);
    final status = jsonObject(
      await client.request(
        'GET',
        '/api/v1/collections/articles/$id/status',
        requireLogin: true,
      ),
    );
    _checkOwner(owner);
    _details.remove('${client.session.generation}:$id');
    return status['collected'] == true;
  }

  @override
  Future<LikeState> setLike(int id, bool active) async {
    final owner = client.session.generation;
    await client.request(
      active ? 'PUT' : 'DELETE',
      '/api/v1/interaction/articles/$id/reactions/like',
      requireLogin: true,
    );
    _checkOwner(owner);
    final status = jsonObject(
      await client.request(
        'GET',
        '/api/v1/interaction/articles/$id/status',
        requireLogin: true,
      ),
    );
    _checkOwner(owner);
    final old = _reactions[id], liked = status['liked'] == true;
    final count =
        ((old?.likes ?? 0) +
                (liked == (old?.isLiked ?? false)
                    ? 0
                    : liked
                    ? 1
                    : -1))
            .clamp(0, 0x7fffffff);
    _details.remove('${client.session.generation}:$id');
    final state = LikeState(liked, count);
    if (old != null) _reactions[id] = old.copyWith(like: state);
    return state;
  }

  @override
  Future<RevealedGameLink> revealGameLink(int linkId) async {
    final result = jsonObject(
      await client.request(
        'GET',
        '/api/v1/content/games/links/$linkId',
        requireLogin: true,
      ),
    );
    final url = '${result['url'] ?? ''}'.trim();
    if (url.isEmpty) throw const ApiException('暂未获取到外链下载地址');
    final code = '${result['extractionCode'] ?? ''}'.trim();
    return RevealedGameLink(
      url: url,
      extractionCode: code.isEmpty ? null : code,
    );
  }

  @override
  Future<String> fetchLyricsText(String source) async {
    final key = '${client.session.generation}:$source';
    final cached = _lyricsCache[key];
    if (cached != null) return cached;
    final coordinator = media;
    if (coordinator == null || source.isEmpty) return '';
    final owner = client.session.generation;
    final authorized = await coordinator.authorize(source);
    _checkOwner(owner);
    final request = http.Request('GET', authorized.uri)
      ..followRedirects = false
      ..headers.addAll(authorized.headers);
    final response = await sendHttpRequest(
      coordinator.transport,
      request,
    ).timeout(const Duration(seconds: 20));
    final bytes = await readBounded(
      response.stream,
      512 * 1024,
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw ApiException('歌词暂时无法加载', statusCode: response.statusCode);
    }
    _checkOwner(owner);
    final decoded = await runJsonDecode(bytes, _decodeSubtitleUtf8);
    _checkOwner(owner);
    _lyricsCache[key] = decoded;
    while (_lyricsCache.length > 24) {
      _lyricsCache.remove(_lyricsCache.keys.first);
    }
    return decoded;
  }

  @override
  Future<String> fetchSubtitleText(String source) async {
    final key = '${client.session.generation}:$source';
    final cached = _subtitleCache[key];
    if (cached != null) return cached;
    final coordinator = media;
    if (coordinator == null || source.isEmpty) return '';
    final owner = client.session.generation;
    final authorized = await coordinator.authorize(source);
    _checkOwner(owner);
    final request = http.Request('GET', authorized.uri)
      ..followRedirects = false
      ..headers.addAll(authorized.headers);
    final response = await sendHttpRequest(
      coordinator.transport,
      request,
    ).timeout(const Duration(seconds: 20));
    final bytes = await readBounded(
      response.stream,
      2 * 1024 * 1024,
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw ApiException('字幕暂时无法加载', statusCode: response.statusCode);
    }
    _checkOwner(owner);
    final decoded = await runJsonDecode(bytes, _decodeSubtitleUtf8);
    _checkOwner(owner);
    _subtitleCache[key] = decoded;
    while (_subtitleCache.length > 24) {
      _subtitleCache.remove(_subtitleCache.keys.first);
    }
    return decoded;
  }

  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async {
    if ((fromMs == null) != (toMs == null) ||
        (fromMs != null &&
            (fromMs < 0 ||
                toMs! <= fromMs ||
                toMs - fromMs > 300000 ||
                toMs > 0x7fffffff))) {
      throw ArgumentError('弹幕时间范围无效');
    }
    final owner = client.session.generation;
    var pages = 0;
    if (episodeId <= 0) return const [];
    final items = <VideoDanmakuItem>[];
    String? cursor;
    final seenCursors = <String>{};
    while (items.length < 2000 && pages++ < 4) {
      _checkOwner(owner);
      final raw = jsonObject(
        await client.request(
          'GET',
          '/api/v1/content/videos/episodes/$episodeId/danmaku',
          query: {
            'limit': '500',
            'cursor': ?cursor,
            if (fromMs != null) 'fromMs': '$fromMs',
            if (toMs != null) 'toMs': '$toMs',
          },
        ),
      );
      for (final entry in objects(
        raw['items'] ?? const [],
      ).take(2000 - items.length)) {
        final text = plainText(entry['text']).trim();
        if (text.isEmpty) continue;
        final rawTime = entry['time'];
        final timeSec = rawTime is num
            ? rawTime.toDouble()
            : (double.tryParse('$rawTime') ?? 0.0);
        if (!timeSec.isFinite) continue;
        final rawColor = '${entry['color'] ?? ''}'.trim().toUpperCase();
        final color = _danmakuColorPattern.hasMatch(rawColor)
            ? rawColor
            : '#FFFFFF';
        final rawMode = number(entry['mode']);
        final mode = rawMode == 1 ? 1 : (rawMode == 2 ? 2 : 0);
        items.add(
          VideoDanmakuItem(
            messageId: entry['messageId']?.toString(),
            text: text,
            timeSeconds: timeSec < 0 ? 0 : timeSec,
            colorHex: color,
            mode: mode,
          ),
        );
      }
      final nextCursor = '${raw['nextCursor'] ?? ''}'.trim();
      if (raw['hasMore'] != true ||
          nextCursor.isEmpty ||
          !seenCursors.add(nextCursor)) {
        break;
      }
      cursor = nextCursor;
    }
    items.sort((a, b) => a.timeSeconds.compareTo(b.timeSeconds));
    return List.unmodifiable(items);
  }

  @override
  Future<int> fetchEpisodeWatching(int episodeId) async {
    if (episodeId <= 0) return 0;
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/content/videos/episodes/$episodeId/watching',
      ),
    );
    return number(raw['watching']).clamp(0, 0x7fffffff);
  }

  InterestOverview _decodeInterestOverview(dynamic value) {
    final map = jsonObject(value);
    final options = objects(map['options'] ?? const [])
        .map(
          (entry) => InterestOption(
            tagId: identifier(entry['tagId']),
            name: plainText(entry['name']).trim(),
            selected: entry['selected'] == true,
          ),
        )
        .toList(growable: false);
    final declared = objects(map['declared'] ?? const [])
        .map(
          (entry) => RecommendationTagRef(
            id: identifier(entry['id']),
            name: plainText(entry['name']).trim(),
          ),
        )
        .toList(growable: false);
    return InterestOverview(
      options: options,
      declared: declared,
      onboardingPending: map['onboardingPending'] == true,
    );
  }

  RecommendationPrivacySettings _decodeRecommendationPrivacy(dynamic value) {
    final map = jsonObject(value);
    return RecommendationPrivacySettings(
      historyEnabled: map['historyEnabled'] != false,
      personalizedEnabled: map['personalizedEnabled'] != false,
    );
  }

  @override
  Future<InterestOverview> interestOverview() async {
    final owner = client.session.generation;
    final raw = await client.request(
      'GET',
      '/api/v1/recommendations/interests',
      requireLogin: true,
    );
    _checkOwner(owner);
    return _decodeInterestOverview(raw);
  }

  @override
  Future<InterestOverview> declareInterests(List<int> tagIds) async {
    final owner = client.session.generation;
    final cleaned = tagIds.where((id) => id > 0).toSet().toList();
    final raw = await client.request(
      'PUT',
      '/api/v1/recommendations/interests',
      requireLogin: true,
      body: {'tagIds': cleaned},
    );
    _checkOwner(owner);
    return _decodeInterestOverview(raw);
  }

  @override
  Future<void> skipInterestOnboarding() async {
    final owner = client.session.generation;
    await client.request(
      'PUT',
      '/api/v1/recommendations/interests/onboarding',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<void> removeDeclaredInterest(int tagId) async {
    final owner = client.session.generation;
    await client.request(
      'DELETE',
      '/api/v1/recommendations/interests/$tagId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<RecommendationPrivacySettings> recommendationPrivacy() async {
    final owner = client.session.generation;
    final raw = await client.request(
      'GET',
      '/api/v1/recommendations/privacy',
      requireLogin: true,
    );
    _checkOwner(owner);
    return _decodeRecommendationPrivacy(raw);
  }

  @override
  Future<RecommendationPrivacySettings> updateRecommendationPrivacy(
    RecommendationPrivacySettings settings,
  ) async {
    final owner = client.session.generation;
    final raw = await client.request(
      'PUT',
      '/api/v1/recommendations/privacy',
      requireLogin: true,
      body: {
        'historyEnabled': settings.historyEnabled,
        'personalizedEnabled': settings.personalizedEnabled,
      },
    );
    _checkOwner(owner);
    return _decodeRecommendationPrivacy(raw);
  }

  @override
  Future<RecommendationFeedbackTargets> recommendationFeedbackTargets(
    int articleId,
  ) async {
    final owner = client.session.generation;
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/recommendations/targets/$articleId',
        requireLogin: true,
      ),
    );
    _checkOwner(owner);
    final rawAuthor = raw['author'];
    final author = rawAuthor is Map
        ? RecommendationFeedbackAuthor(
            id: identifier(rawAuthor['id']),
            displayName: plainText(rawAuthor['displayName']).trim(),
          )
        : null;
    final tags = objects(raw['tags'] ?? const [])
        .map(
          (entry) => RecommendationTagRef(
            id: identifier(entry['id']),
            name: plainText(entry['name']).trim(),
          ),
        )
        .toList(growable: false);
    return RecommendationFeedbackTargets(
      articleId: identifier(raw['articleId']),
      author: author,
      tags: tags,
    );
  }

  @override
  Future<void> dismissRecommendationArticle(int articleId) async {
    final owner = client.session.generation;
    await client.request(
      'PUT',
      '/api/v1/recommendations/feedback/articles/$articleId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<void> restoreRecommendationArticle(int articleId) async {
    final owner = client.session.generation;
    await client.request(
      'DELETE',
      '/api/v1/recommendations/feedback/articles/$articleId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<int> restoreAllRecommendationArticles() async {
    final owner = client.session.generation;
    final raw = jsonObject(
      await client.request(
        'DELETE',
        '/api/v1/recommendations/feedback/articles',
        requireLogin: true,
      ),
    );
    _checkOwner(owner);
    return number(raw['restored']).clamp(0, 0x7fffffff);
  }

  @override
  Future<PageSlice<DismissedRecommendationArticle>>
  dismissedRecommendationArticles(int page, {int size = 20}) async {
    final owner = client.session.generation;
    final clampedSize = size.clamp(1, 50);
    final raw = await client.request(
      'GET',
      '/api/v1/recommendations/feedback/articles',
      requireLogin: true,
      query: {'page': '${page < 1 ? 1 : page}', 'size': '$clampedSize'},
    );
    _checkOwner(owner);
    return numberedPage(
      raw,
      (entry) => DismissedRecommendationArticle(
        dismissedAt: nextTimestamp(entry['dismissedAt']),
        content: _decode(jsonObject(entry['content'])),
      ),
    );
  }

  @override
  Future<void> muteRecommendationAuthor(int authorId) async {
    final owner = client.session.generation;
    await client.request(
      'PUT',
      '/api/v1/recommendations/feedback/authors/$authorId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<void> unmuteRecommendationAuthor(int authorId) async {
    final owner = client.session.generation;
    await client.request(
      'DELETE',
      '/api/v1/recommendations/feedback/authors/$authorId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<List<MutedRecommendationAuthor>> mutedRecommendationAuthors() async {
    final owner = client.session.generation;
    final raw = await client.request(
      'GET',
      '/api/v1/recommendations/feedback/authors',
      requireLogin: true,
    );
    _checkOwner(owner);
    return List.unmodifiable(
      objects(raw).map(
        (entry) => MutedRecommendationAuthor(
          id: identifier(entry['id']),
          displayName: plainText(entry['displayName']).trim(),
          avatarUrl: '${entry['avatarUrl'] ?? ''}'.trim(),
          mutedAt: nextTimestamp(entry['mutedAt']),
        ),
      ),
    );
  }

  @override
  Future<void> muteRecommendationTag(int tagId) async {
    final owner = client.session.generation;
    await client.request(
      'PUT',
      '/api/v1/recommendations/feedback/tags/$tagId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<void> unmuteRecommendationTag(int tagId) async {
    final owner = client.session.generation;
    await client.request(
      'DELETE',
      '/api/v1/recommendations/feedback/tags/$tagId',
      requireLogin: true,
    );
    _checkOwner(owner);
  }

  @override
  Future<List<MutedRecommendationTag>> mutedRecommendationTags() async {
    final owner = client.session.generation;
    final raw = await client.request(
      'GET',
      '/api/v1/recommendations/feedback/tags',
      requireLogin: true,
    );
    _checkOwner(owner);
    return List.unmodifiable(
      objects(raw).map(
        (entry) => MutedRecommendationTag(
          id: identifier(entry['id']),
          name: plainText(entry['name']).trim(),
          mutedAt: nextTimestamp(entry['mutedAt']),
        ),
      ),
    );
  }

  void _checkOwner(int owner) {
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
  }

  @override
  void clear() {
    _details.clear();
    _reactions.clear();
    _lyricsCache.clear();
    _subtitleCache.clear();
    _taxonomyCache = null;
    _cursor.clear();
    _followingCursor.clear();
    _followingMeta.clear();
  }
}

String _decodeSubtitleUtf8(Uint8List bytes) =>
    utf8.decode(bytes, allowMalformed: true);
