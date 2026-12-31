import '../models/collection_folder.dart';
import '../models/content_section.dart';
import '../models/following_feed.dart';
import '../models/page_slice.dart';
import '../models/recommendation_preferences.dart';
import '../models/resource.dart';

abstract interface class ResourceRepository {
  /// A discovery session keeps the same seed while paging and retrying.
  /// A new seed starts a fresh recommendation order.
  Future<PageSlice<Resource>> recommendations(int page, {required int seed});
  Future<PageSlice<Resource>> latestFeed(int page);
  Future<FollowingFeedPage> followingFeed(
    int page, {
    FollowingFeedSource source = FollowingFeedSource.all,
    int? authorId,
  });
  Future<List<SuggestedCreator>> suggestedCreators({int size = 8});
  Future<PageSlice<Resource>> page(int page, {String? query, int? category});
  Future<PageSlice<Resource>> categoryFeed(
    int page, {
    required int category,
    String? taxonomyKey,
    String sort = 'latest',
  });
  Future<PageSlice<Resource>> searchAll(
    int page, {
    required String query,
    int? category,
    String? tag,
    SearchSort? sort,
    SearchPublishedWithin? publishedWithin,
    List<String> tags = const [],
    List<String> excludeTags = const [],
  });
  Future<List<TaxonomyTerm>> taxonomyTerms({ResourceKind? kind});
  Future<List<String>> searchSuggestions(String query);
  Future<List<TrendingSearchTerm>> trendingSearchTerms({int limit = 10});
  Future<SearchOverview?> searchOverview(String query);
  Future<Resource> detail(int id);
  Future<List<ContentSection>> sections();
  Future<PageSlice<Resource>> favorites(
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  });
  Future<PageSlice<Resource>> userFavorites(
    int userId,
    int page, {
    int? collectionId,
    ResourceKind? type,
    String? keyword,
  });
  Future<List<CollectionFolder>> collectionFolders();
  Future<List<CollectionFolder>> userCollectionFolders(int userId);
  Future<CollectionFolder> createCollectionFolder({
    required String name,
    String? description,
    CollectionVisibility visibility = CollectionVisibility.publicCollection,
  });
  Future<CollectionFolder> updateCollectionFolder(
    int collectionId, {
    String? name,
    String? description,
    CollectionVisibility? visibility,
  });
  Future<bool> deleteCollectionFolder(int collectionId);
  Future<bool> addArticleToCollection(int collectionId, int articleId);
  Future<bool> removeArticleFromCollection(int collectionId, int articleId);
  Future<ArticleCollectionMembership> articleCollectionMembership(
    int articleId,
  );
  Future<CollectionVisibility> defaultCollectionVisibility();
  Future<CollectionVisibility> setDefaultCollectionVisibility(
    CollectionVisibility visibility,
  );
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  });
  Future<List<Resource>> related(Resource resource);
  Future<bool> setFavorite(int id, bool active);
  Future<LikeState> setLike(int id, bool active);
  Future<RevealedGameLink> revealGameLink(int linkId);
  Future<String> fetchLyricsText(String source);
  Future<String> fetchSubtitleText(String source);
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  });
  Future<int> fetchEpisodeWatching(int episodeId);
  Future<InterestOverview> interestOverview();
  Future<InterestOverview> declareInterests(List<int> tagIds);
  Future<void> skipInterestOnboarding();
  Future<void> removeDeclaredInterest(int tagId);
  Future<RecommendationPrivacySettings> recommendationPrivacy();
  Future<RecommendationPrivacySettings> updateRecommendationPrivacy(
    RecommendationPrivacySettings settings,
  );
  Future<RecommendationFeedbackTargets> recommendationFeedbackTargets(
    int articleId,
  );
  Future<void> dismissRecommendationArticle(int articleId);
  Future<void> restoreRecommendationArticle(int articleId);
  Future<int> restoreAllRecommendationArticles();
  Future<PageSlice<DismissedRecommendationArticle>>
  dismissedRecommendationArticles(int page, {int size = 20});
  Future<void> muteRecommendationAuthor(int authorId);
  Future<void> unmuteRecommendationAuthor(int authorId);
  Future<List<MutedRecommendationAuthor>> mutedRecommendationAuthors();
  Future<void> muteRecommendationTag(int tagId);
  Future<void> unmuteRecommendationTag(int tagId);
  Future<List<MutedRecommendationTag>> mutedRecommendationTags();
  void clear();
}

abstract interface class ResourceReactionRepository {
  Future<({bool liked, bool collected})> reactionStatus(int id);
}

abstract interface class VideoEpisodeRoomSession {
  Stream<VideoDanmakuItem> get danmakuStream;
  Stream<int> get watchingStream;
  Future<void> sendDanmaku(VideoDanmakuItem item);
  void dispose();
}

abstract interface class VideoEpisodeRoomGateway {
  VideoEpisodeRoomSession connectEpisodeRoom(int episodeId);
}
