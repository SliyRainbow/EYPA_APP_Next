import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../app/app_settings.dart';
import '../../core/auth/session.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/content_section.dart';
import '../../domain/models/following_feed.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/recommendation_preferences.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/search_history.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/community_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/resource_repository.dart';

enum HomeFeedMode {
  recommended('推荐'),
  latest('最新'),
  following('关注');

  const HomeFeedMode(this.label);
  final String label;
}

enum CategoryFeedSort {
  latest('latest', '最新'),
  trending('trending', '热门'),
  recommended('recommended', '推荐');

  const CategoryFeedSort(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

class DiscoverViewModel extends PagedListViewModel<Resource> {
  DiscoverViewModel(
    ResourceRepository repository, {
    CommunityRepository? community,
    ProfileRepository? profiles,
    Session? session,
    AppSettings? settings,
  }) : this._(
         _DiscoverQuery(repository),
         settings,
         community: community,
         profiles: profiles,
         session: session,
       );

  DiscoverViewModel._(
    this._request,
    this._settings, {
    this.community,
    this.profiles,
    this.session,
  }) : super(_request.fetch, (item) => item.id) {
    session?.addListener(_onSessionChanged);
    if (_settings != null) {
      _lastSettingsHistory = _settings.recentSearches;
      _settings.addListener(_onSettingsChanged);
    }
  }

  final _DiscoverQuery _request;
  final CommunityRepository? community;
  final ProfileRepository? profiles;
  final Session? session;
  final AppSettings? _settings;
  final SearchHistory _fallbackHistory = SearchHistory();
  List<String> _lastSettingsHistory = const [];

  late final PagedListViewModel<CommunityPost> topicResults =
      PagedListViewModel<CommunityPost>((page) async {
        final q = query;
        final repo = community;
        if (q == null || q.isEmpty || repo == null) {
          return PageSlice(const [], false);
        }
        return repo.searchTopics(page, q);
      }, (item) => item.id);

  late final PagedListViewModel<UserProfile> userResults =
      PagedListViewModel<UserProfile>((page) async {
        final q = query;
        final repo = profiles;
        if (q == null || q.isEmpty || repo == null) {
          return PageSlice(const [], false);
        }
        return repo.searchUsers(page, q);
      }, (item) => item.id);

  late final PagedListViewModel<FollowingFeedItem> followingItems =
      PagedListViewModel<FollowingFeedItem>(
        _fetchFollowingPage,
        (item) => item.key,
      );

  final ValueNotifier<int> _followingMeta = ValueNotifier<int>(0);
  Listenable get followingMetaListenable => _followingMeta;

  final ValueNotifier<int> _sectionsNotifier = ValueNotifier<int>(0);
  Listenable get sectionsListenable => _sectionsNotifier;

  final ValueNotifier<int> _taxonomyNotifier = ValueNotifier<int>(0);
  Listenable get taxonomyListenable => _taxonomyNotifier;

  final ValueNotifier<int> _searchHistoryTrendingNotifier = ValueNotifier<int>(
    0,
  );
  Listenable get searchHistoryTrendingListenable =>
      _searchHistoryTrendingNotifier;

  final ValueNotifier<int> _searchMetaNotifier = ValueNotifier<int>(0);
  Listenable get searchMetaListenable => _searchMetaNotifier;

  final ValueNotifier<int> _searchFiltersNotifier = ValueNotifier<int>(0);
  Listenable get searchFiltersListenable => _searchFiltersNotifier;

  final ValueNotifier<int> _contentSwitchNotifier = ValueNotifier<int>(0);
  Listenable get contentSwitchListenable => _contentSwitchNotifier;

  void _notifyFollowingMeta() {
    if (!_closed) {
      _followingMeta.value++;
    }
  }

  void _notifySections() {
    if (!_closed) {
      _sectionsNotifier.value++;
    }
  }

  void _notifyTaxonomy() {
    if (!_closed) {
      _taxonomyNotifier.value++;
    }
  }

  void _notifySearchHistoryTrending() {
    if (!_closed) {
      _searchHistoryTrendingNotifier.value++;
    }
  }

  void _notifySearchMeta() {
    if (!_closed) {
      _searchMetaNotifier.value++;
    }
  }

  void _notifySearchFilters() {
    if (!_closed) {
      _searchFiltersNotifier.value++;
    }
  }

  void _notifyContentSwitch() {
    if (!_closed) {
      _contentSwitchNotifier.value++;
    }
  }

  FollowingFeedSource _followingSource = FollowingFeedSource.all;
  int? _followingAuthorId;
  List<UserProfile> _followingAuthors = const [];
  bool _followingAuthorsLoaded = false;
  int _followingAuthorsRevision = 0;
  int _followingAuthorsLoadedGeneration = -1;
  bool _followingAnyone = true;
  List<SuggestedCreator> _suggestedCreators = const [];
  bool _suggestedCreatorsLoading = false;
  String? _suggestedCreatorsError;
  final Set<int> _followPendingIds = {};
  int _suggestionsRevision = 0;
  int _suggestionsLoadedGeneration = -1;
  bool _suggestionsLoaded = false;

  FollowingFeedSource get followingSource => _followingSource;
  int? get followingAuthorId => _followingAuthorId;
  List<UserProfile> get followingAuthors => _followingAuthors;
  UserProfile? get selectedFollowingAuthor {
    final id = _followingAuthorId;
    if (id == null) return null;
    for (final author in _followingAuthors) {
      if (author.id == id) return author;
    }
    return null;
  }

  bool get followingAnyone => _followingAnyone;
  List<SuggestedCreator> get suggestedCreators => _suggestedCreators;
  bool get suggestedCreatorsLoading => _suggestedCreatorsLoading;
  String? get suggestedCreatorsError => _suggestedCreatorsError;
  bool isFollowPending(int creatorId) => _followPendingIds.contains(creatorId);

  Future<FollowingFeedPage> _fetchFollowingPage(int page) async {
    final owner = session?.generation ?? -1;
    final requestedSource = _followingSource;
    final requestedAuthorId = _followingAuthorId;
    final result = await _request.repository.followingFeed(
      page,
      source: requestedSource,
      authorId: requestedAuthorId,
    );
    if (_closed ||
        owner != (session?.generation ?? -1) ||
        requestedSource != _followingSource ||
        requestedAuthorId != _followingAuthorId) {
      return result;
    }
    if (page == 1) {
      if (_followingAnyone != result.followingAnyone) {
        _followingAnyone = result.followingAnyone;
        _notifyFollowingMeta();
      }
      if (result.followingAnyone) {
        unawaited(loadFollowingAuthors());
      }
      if (!result.followingAnyone || result.items.isEmpty) {
        unawaited(loadSuggestedCreators());
      }
    }
    return result;
  }

  Future<void> setFollowingSource(FollowingFeedSource source) {
    if (_closed || _followingSource == source) return Future.value();
    _followingSource = source;
    _notifyFollowingMeta();
    return followingItems.refresh(discard: true);
  }

  Future<void> setFollowingAuthor(int? authorId) {
    final normalized = authorId != null && authorId > 0 ? authorId : null;
    if (_closed || _followingAuthorId == normalized) return Future.value();
    _followingAuthorId = normalized;
    _notifyFollowingMeta();
    return followingItems.refresh(discard: true);
  }

  Future<void> loadFollowingAuthors({bool force = false}) async {
    final repo = profiles;
    final userId = currentUserId;
    if (_closed ||
        !isLoggedIn ||
        repo == null ||
        userId == null ||
        userId <= 0) {
      return;
    }
    final gen = session?.generation ?? -1;
    if (!force &&
        _followingAuthorsLoaded &&
        _followingAuthorsLoadedGeneration == gen) {
      return;
    }
    final rev = ++_followingAuthorsRevision;
    try {
      final slice = await repo.relations(userId, 1, UserRelation.following);
      if (_closed ||
          rev != _followingAuthorsRevision ||
          gen != (session?.generation ?? -1)) {
        return;
      }
      final seen = <int>{};
      final deduped = <UserProfile>[];
      for (final item in slice.items) {
        if (item.id > 0 && seen.add(item.id)) {
          deduped.add(item);
        }
      }
      _followingAuthors = List.unmodifiable(deduped);
      _followingAuthorsLoaded = true;
      _followingAuthorsLoadedGeneration = gen;
    } catch (_) {
      if (_closed || rev != _followingAuthorsRevision) return;
      _followingAuthorsLoaded = false;
    } finally {
      if (!_closed && rev == _followingAuthorsRevision) {
        _notifyFollowingMeta();
      }
    }
  }

  Future<void> refreshFollowing({bool discard = false}) {
    if (_closed) return Future.value();
    unawaited(loadFollowingAuthors(force: !discard));
    return followingItems.refresh(discard: discard);
  }

  Future<void> loadSuggestedCreators({bool force = false, int size = 8}) async {
    if (_closed || !isLoggedIn) return;
    final gen = session?.generation ?? -1;
    if (!force && _suggestionsLoaded && _suggestionsLoadedGeneration == gen) {
      return;
    }
    final rev = ++_suggestionsRevision;
    _suggestedCreatorsLoading = true;
    _suggestedCreatorsError = null;
    _notifyFollowingMeta();
    try {
      final creators = await _request.repository.suggestedCreators(size: size);
      if (_closed || rev != _suggestionsRevision) return;
      _suggestedCreators = List.unmodifiable(creators);
      _suggestionsLoaded = true;
      _suggestionsLoadedGeneration = gen;
      _suggestedCreatorsError = null;
    } catch (exception) {
      if (_closed || rev != _suggestionsRevision) return;
      _suggestionsLoaded = false;
      _suggestedCreatorsError = formatUserError(
        exception,
        fallback: '加载推荐创作者失败，请稍后重试',
      );
    } finally {
      if (!_closed && rev == _suggestionsRevision) {
        _suggestedCreatorsLoading = false;
        _notifyFollowingMeta();
      }
    }
  }

  Future<bool?> toggleFollowSuggestedCreator(int creatorId) async {
    final repo = profiles;
    if (_closed ||
        !isLoggedIn ||
        repo == null ||
        _followPendingIds.contains(creatorId)) {
      return null;
    }
    final index = _suggestedCreators.indexWhere((c) => c.id == creatorId);
    if (index < 0) return null;
    final current = _suggestedCreators[index];
    final nextActive = !current.following;
    final owner = session?.generation ?? -1;
    _followPendingIds.add(creatorId);
    _notifyFollowingMeta();
    try {
      final result = await repo.setFollowing(creatorId, nextActive);
      if (_closed || owner != (session?.generation ?? -1)) return null;
      _suggestedCreators = List.unmodifiable([
        for (final creator in _suggestedCreators)
          creator.id == creatorId
              ? creator.copyWith(following: result)
              : creator,
      ]);
      _followingAuthorsLoaded = false;
      _notifyFollowingMeta();
      return result;
    } finally {
      _followPendingIds.remove(creatorId);
      if (!_closed && owner == (session?.generation ?? -1)) {
        _notifyFollowingMeta();
      }
    }
  }

  List<ContentSection> _sections = const [ContentSection(null, '推荐')];
  Map<ResourceKind, List<TaxonomyTerm>> _taxonomyByKind = const {};
  List<String> suggestions = const [];
  List<TrendingSearchTerm> _trendingTerms = const [];
  SearchOverview? searchOverview;
  int _metaRevision = 0;
  int _trendingRevision = 0;
  int _trendingLoadedGeneration = -1;
  bool _trendingLoaded = false;
  bool _trendingLoading = false;
  bool _inSearchMode = false;

  List<ContentSection> get sections => _sections;
  List<TrendingSearchTerm> get trendingTerms => _trendingTerms;
  bool get trendingLoading => _trendingLoading;
  List<String> get recentSearches =>
      _settings?.recentSearches ?? _fallbackHistory.entries;
  String? get query => _request.query;
  int? get category => _request.category;
  String? get taxonomyKey => _request.taxonomyKey;
  CategoryFeedSort get categorySort => _request.categorySort;
  HomeFeedMode get homeMode => _request.homeMode;
  SearchFilter get searchFilter => _request.searchFilter;
  SearchSort get searchSort => _request.searchFilter.sort;
  SearchPublishedWithin get publishedWithin =>
      _request.searchFilter.publishedWithin;
  List<String> get includeTags => _request.searchFilter.tags;
  List<String> get excludeTags => _request.searchFilter.excludeTags;
  bool get hasActiveSearchFilters => _request.searchFilter.hasActiveFilters;
  bool get hasActiveSearch =>
      query != null || _request.searchFilter.hasIncludedTags;
  bool get isLoggedIn => session?.isLoggedIn ?? false;

  List<TaxonomyTerm> get activeTaxonomyTerms {
    final cat = category;
    if (cat == null || cat < 0 || cat >= ResourceKind.values.length) {
      return const [];
    }
    return _taxonomyByKind[ResourceKind.values[cat]] ?? const [];
  }

  bool _closed = false,
      _sectionsLoaded = false,
      _taxonomyLoaded = false,
      _resourceFeedStale = false;
  int _lastGeneration = -1;
  int? _onboardingCheckedGeneration;
  int? _onboardingPromptedGeneration;
  InterestOverview? _interestOverview;
  final Map<int, RecommendationFeedbackTargets> _feedbackTargetsCache = {};
  String? sectionsError;

  InterestOverview? get interestOverview => _interestOverview;
  int? get currentUserId => session?.profile?.id;
  bool get isRecommendedHomeFeed =>
      homeMode == HomeFeedMode.recommended &&
      category == null &&
      !hasActiveSearch;

  void _clearPersonalizationCache() {
    _interestOverview = null;
    _onboardingCheckedGeneration = null;
    _onboardingPromptedGeneration = null;
    _feedbackTargetsCache.clear();
  }

  void _onSettingsChanged() {
    if (_closed || _settings == null) return;
    final next = _settings.recentSearches;
    if (listEquals(_lastSettingsHistory, next)) return;
    _lastSettingsHistory = next;
    _notifySearchHistoryTrending();
  }

  void _onSessionChanged() {
    final gen = session?.generation ?? -1;
    if (_closed || gen == _lastGeneration) return;
    _lastGeneration = gen;
    _clearPersonalizationCache();
    _trendingRevision++;
    _trendingLoaded = false;
    _trendingLoadedGeneration = -1;
    if (_trendingTerms.isNotEmpty || _trendingLoading) {
      _trendingTerms = const [];
      _trendingLoading = false;
      _notifySearchHistoryTrending();
    }
    if (_inSearchMode) {
      unawaited(loadTrendingTerms(force: true));
    }
    if (_request.homeMode == HomeFeedMode.following && !isLoggedIn) {
      _request.homeMode = HomeFeedMode.recommended;
    }
    _followingAuthorId = null;
    _followingAuthors = const [];
    _followingAuthorsLoaded = false;
    _followingAuthorsRevision++;
    _followingAuthorsLoadedGeneration = -1;
    _followingAnyone = true;
    _suggestionsRevision++;
    _suggestionsLoaded = false;
    _suggestionsLoadedGeneration = -1;
    _suggestedCreators = const [];
    _suggestedCreatorsLoading = false;
    _suggestedCreatorsError = null;
    _followPendingIds.clear();
    _notifyFollowingMeta();
    followingItems.reset();
    _notifyContentSwitch();
    if (query == null && category == null) {
      if (_request.homeMode == HomeFeedMode.following) {
        refreshFollowing(discard: true);
      } else {
        refresh(discard: true);
      }
    }
  }

  Future<InterestOverview?> checkInterestOnboarding() async {
    if (_closed || !isLoggedIn || !isRecommendedHomeFeed) return null;
    final owner = session?.generation ?? -1;
    if (_onboardingPromptedGeneration == owner ||
        _onboardingCheckedGeneration == owner) {
      return null;
    }
    _onboardingCheckedGeneration = owner;
    try {
      final results = await Future.wait<Object>([
        _request.repository.interestOverview(),
        _request.repository.recommendationPrivacy(),
      ]);
      if (_closed || owner != (session?.generation ?? -1)) return null;
      final overview = results[0] as InterestOverview;
      final privacy = results[1] as RecommendationPrivacySettings;
      _interestOverview = overview;
      if (!privacy.personalizedEnabled ||
          !overview.shouldShowOnboarding ||
          overview.options.isEmpty) {
        return null;
      }
      _onboardingPromptedGeneration = owner;
      return overview;
    } catch (_) {
      if (!_closed && owner == (session?.generation ?? -1)) {
        _onboardingCheckedGeneration = null;
      }
      return null;
    }
  }

  Future<InterestOverview?> saveOnboardingInterests(List<int> tagIds) async {
    if (_closed || !isLoggedIn) return null;
    final owner = session?.generation ?? -1;
    final updated = await _request.repository.declareInterests(tagIds);
    if (_closed || owner != (session?.generation ?? -1)) return null;
    _interestOverview = updated;
    _onboardingPromptedGeneration = owner;
    _onboardingCheckedGeneration = owner;
    unawaited(refresh(discard: true));
    return updated;
  }

  Future<void> skipInterestOnboarding() async {
    if (_closed || !isLoggedIn) return;
    final owner = session?.generation ?? -1;
    await _request.repository.skipInterestOnboarding();
    if (_closed || owner != (session?.generation ?? -1)) return;
    final current = _interestOverview;
    if (current != null) {
      _interestOverview = InterestOverview(
        options: current.options,
        declared: current.declared,
        onboardingPending: false,
      );
    }
    _onboardingPromptedGeneration = owner;
    _onboardingCheckedGeneration = owner;
  }

  Future<RecommendationFeedbackTargets?> loadFeedbackTargets(
    int articleId,
  ) async {
    if (_closed || !isLoggedIn) return null;
    final cached = _feedbackTargetsCache[articleId];
    if (cached != null) return cached;
    final owner = session?.generation ?? -1;
    final targets = await _request.repository.recommendationFeedbackTargets(
      articleId,
    );
    if (_closed || owner != (session?.generation ?? -1)) return null;
    _feedbackTargetsCache[articleId] = targets;
    return targets;
  }

  List<({int index, Resource item})> removeArticleLocally(int articleId) {
    final removed = <({int index, Resource item})>[];
    for (var i = 0; i < items.length; i++) {
      if (items[i].id == articleId) {
        removed.add((index: i, item: items[i]));
      }
    }
    if (removed.isNotEmpty) {
      remove(articleId);
    }
    return removed;
  }

  List<({int index, Resource item})> removeAuthorLocally(int authorId) {
    final removed = <({int index, Resource item})>[];
    for (var i = 0; i < items.length; i++) {
      if (items[i].authorId == authorId) {
        removed.add((index: i, item: items[i]));
      }
    }
    for (final entry in removed) {
      remove(entry.item.id);
    }
    return removed;
  }

  List<({int index, Resource item})> removeTagLocally(
    int sourceArticleId,
    String tagName,
  ) {
    final normalized = tagName.trim().toLowerCase();
    final removed = <({int index, Resource item})>[];
    for (var i = 0; i < items.length; i++) {
      final candidate = items[i];
      final matchesTag =
          normalized.isNotEmpty &&
          candidate.tags.any((t) => t.trim().toLowerCase() == normalized);
      if (candidate.id == sourceArticleId || matchesTag) {
        removed.add((index: i, item: candidate));
      }
    }
    for (final entry in removed) {
      remove(entry.item.id);
    }
    return removed;
  }

  Future<void> dismissRecommendationArticle(int articleId) async {
    final owner = session?.generation ?? -1;
    await _request.repository.dismissRecommendationArticle(articleId);
    if (_closed || owner != (session?.generation ?? -1)) return;
  }

  Future<void> restoreRecommendationArticle(
    int articleId,
    List<({int index, Resource item})> snapshot,
  ) async {
    final owner = session?.generation ?? -1;
    await _request.repository.restoreRecommendationArticle(articleId);
    if (_closed || owner != (session?.generation ?? -1)) return;
    restoreItems(snapshot);
  }

  Future<void> muteRecommendationAuthor(int authorId) async {
    final owner = session?.generation ?? -1;
    await _request.repository.muteRecommendationAuthor(authorId);
    if (_closed || owner != (session?.generation ?? -1)) return;
  }

  Future<void> unmuteRecommendationAuthor(
    int authorId,
    List<({int index, Resource item})> snapshot,
  ) async {
    final owner = session?.generation ?? -1;
    await _request.repository.unmuteRecommendationAuthor(authorId);
    if (_closed || owner != (session?.generation ?? -1)) return;
    restoreItems(snapshot);
  }

  Future<void> muteRecommendationTag(int tagId) async {
    final owner = session?.generation ?? -1;
    await _request.repository.muteRecommendationTag(tagId);
    if (_closed || owner != (session?.generation ?? -1)) return;
  }

  Future<void> unmuteRecommendationTag(
    int tagId,
    List<({int index, Resource item})> snapshot,
  ) async {
    final owner = session?.generation ?? -1;
    await _request.repository.unmuteRecommendationTag(tagId);
    if (_closed || owner != (session?.generation ?? -1)) return;
    restoreItems(snapshot);
  }

  void setSearchMode(bool active) {
    if (_closed || _inSearchMode == active) return;
    _inSearchMode = active;
    if (active) {
      unawaited(loadTrendingTerms());
    }
  }

  Future<void> loadTrendingTerms({bool force = false, int limit = 10}) async {
    if (_closed) return;
    final gen = session?.generation ?? -1;
    if (!force && _trendingLoaded && _trendingLoadedGeneration == gen) {
      return;
    }
    final rev = ++_trendingRevision;
    _trendingLoading = true;
    _notifySearchHistoryTrending();
    try {
      final terms = await _request.repository.trendingSearchTerms(limit: limit);
      if (_closed || rev != _trendingRevision) return;
      _trendingTerms = List.unmodifiable(terms);
      _trendingLoaded = true;
      _trendingLoadedGeneration = gen;
    } catch (_) {
      if (_closed || rev != _trendingRevision) return;
      _trendingLoaded = false;
      if (force) {
        _trendingTerms = const [];
      }
    } finally {
      if (!_closed && rev == _trendingRevision) {
        _trendingLoading = false;
        _notifySearchHistoryTrending();
      }
    }
  }

  void recordSearchQuery(String rawQuery) {
    if (_closed) return;
    final settings = _settings;
    if (settings != null) {
      settings.recordRecentSearch(rawQuery);
      return;
    }
    if (_fallbackHistory.record(rawQuery)) {
      _notifySearchHistoryTrending();
    }
  }

  void removeRecentSearch(String query) {
    if (_closed) return;
    final settings = _settings;
    if (settings != null) {
      settings.removeRecentSearch(query);
      return;
    }
    if (_fallbackHistory.remove(query)) {
      _notifySearchHistoryTrending();
    }
  }

  void clearRecentSearches() {
    if (_closed) return;
    final settings = _settings;
    if (settings != null) {
      settings.clearRecentSearches();
      return;
    }
    if (_fallbackHistory.clear()) {
      _notifySearchHistoryTrending();
    }
  }

  Future<void> initialize({
    SearchFilter? initialSearchFilter,
    bool searchAllCategories = false,
  }) async {
    _lastGeneration = session?.generation ?? -1;
    await Future.wait([
      refresh(
        searchFilter: initialSearchFilter,
        searchAllCategories: searchAllCategories,
      ),
      loadSections(),
    ]);
  }

  Future<void> loadSections() async {
    if (_sectionsLoaded || _closed) return;
    try {
      final result = await _request.repository.sections();
      if (_closed) return;
      _sections = List.unmodifiable(result);
      _sectionsLoaded = true;
      sectionsError = null;
    } catch (_) {
      if (!_closed) sectionsError = '分类暂时不可用，仍可浏览推荐';
    } finally {
      _notifySections();
    }
  }

  Future<void> ensureTaxonomyLoaded() async {
    if (_taxonomyLoaded || _closed) return;
    _taxonomyLoaded = true;
    try {
      final terms = await _request.repository.taxonomyTerms();
      if (_closed) return;
      final grouped = <ResourceKind, List<TaxonomyTerm>>{};
      for (final term in terms) {
        (grouped[term.kind] ??= []).add(term);
      }
      _taxonomyByKind = {
        for (final entry in grouped.entries)
          entry.key: List.unmodifiable(entry.value),
      };
      if (terms.isNotEmpty) {
        _notifyTaxonomy();
        _notifyContentSwitch();
      }
    } catch (_) {
      _taxonomyLoaded = false;
    }
  }

  Future<void> updateSearchMeta(String rawKeyword) async {
    if (_closed) return;
    final trimmed = rawKeyword.trim();
    final rev = ++_metaRevision;
    if (trimmed.isEmpty) {
      if (suggestions.isNotEmpty || searchOverview != null) {
        suggestions = const [];
        searchOverview = null;
        _notifySearchMeta();
      }
      return;
    }
    try {
      final results = await Future.wait<Object?>([
        _request.repository.searchSuggestions(trimmed),
        _request.repository.searchOverview(trimmed),
      ]);
      if (_closed || rev != _metaRevision) return;
      suggestions = results[0] as List<String>;
      searchOverview = results[1] as SearchOverview?;
      _notifySearchMeta();
    } catch (_) {}
  }

  void clearSearchMeta() {
    _metaRevision++;
    if (suggestions.isEmpty && searchOverview == null) return;
    suggestions = const [];
    searchOverview = null;
    _notifySearchMeta();
  }

  Future<void> setHomeMode(HomeFeedMode mode) {
    if (_closed || (_request.homeMode == mode && category == null)) {
      return Future.value();
    }
    final categoryChanged = _request.category != null;
    final taxonomyChanged =
        categoryChanged ||
        _request.taxonomyKey != null ||
        _request.categorySort != CategoryFeedSort.latest;
    final filtersChanged = _request.searchFilter != SearchFilter.empty;
    _request.homeMode = mode;
    _request.category = null;
    _request.taxonomyKey = null;
    _request.categorySort = CategoryFeedSort.latest;
    _request.query = null;
    _request.searchFilter = SearchFilter.empty;
    if (mode == HomeFeedMode.recommended) {
      _request.renewRecommendations();
    }
    if (categoryChanged) _notifySections();
    if (taxonomyChanged) _notifyTaxonomy();
    if (filtersChanged) _notifySearchFilters();
    _notifyContentSwitch();
    if (mode == HomeFeedMode.following) {
      return refreshFollowing(discard: true);
    }
    return super.refresh(discard: true);
  }

  Future<void> selectTaxonomy(String? key) {
    if (_closed || category == null) return Future.value();
    final normalized = key != null && key.trim().isNotEmpty ? key.trim() : null;
    if (_request.taxonomyKey == normalized) return Future.value();
    _request.taxonomyKey = normalized;
    _notifyTaxonomy();
    _notifyContentSwitch();
    return super.refresh(discard: true);
  }

  Future<void> setCategorySort(CategoryFeedSort sort) {
    if (_closed || category == null) return Future.value();
    if (_request.categorySort == sort) return Future.value();
    _request.categorySort = sort;
    _notifyTaxonomy();
    _notifyContentSwitch();
    return super.refresh(discard: true);
  }

  Future<void> setSearchSort(SearchSort sort) {
    if (_closed || _request.searchFilter.sort == sort) {
      return Future.value();
    }
    _request.searchFilter = _request.searchFilter.copyWith(sort: sort);
    _notifySearchFilters();
    _notifyContentSwitch();
    if (hasActiveSearch) {
      return super.refresh(discard: true);
    }
    return Future.value();
  }

  Future<void> setPublishedWithin(SearchPublishedWithin window) {
    if (_closed || _request.searchFilter.publishedWithin == window) {
      return Future.value();
    }
    _request.searchFilter = _request.searchFilter.copyWith(
      publishedWithin: window,
    );
    _notifySearchFilters();
    _notifyContentSwitch();
    if (hasActiveSearch) {
      return super.refresh(discard: true);
    }
    return Future.value();
  }

  Future<void> setTagFilters({
    required List<String> tags,
    required List<String> excludeTags,
  }) {
    if (_closed) return Future.value();
    final normalizedTags = SearchFilter.normalizeTags(tags);
    final includedLower = normalizedTags.map((t) => t.toLowerCase()).toSet();
    final normalizedExcludeTags = SearchFilter.normalizeTags(excludeTags)
        .where((t) => !includedLower.contains(t.toLowerCase()))
        .toList(growable: false);
    final nextFilter = _request.searchFilter.copyWith(
      tags: normalizedTags,
      excludeTags: normalizedExcludeTags,
    );
    if (nextFilter == _request.searchFilter) {
      return Future.value();
    }
    final hadSearch = hasActiveSearch;
    _request.searchFilter = nextFilter;
    _notifySearchFilters();
    _notifyContentSwitch();
    if (hasActiveSearch || hadSearch) {
      return super.refresh(discard: true);
    }
    return Future.value();
  }

  Future<void> removeIncludeTag(String tag) => setTagFilters(
    tags: includeTags.where((item) => item != tag).toList(growable: false),
    excludeTags: excludeTags,
  );

  Future<void> removeExcludeTag(String tag) => setTagFilters(
    tags: includeTags,
    excludeTags: excludeTags
        .where((item) => item != tag)
        .toList(growable: false),
  );

  Future<void> clearSearchFilters() {
    if (_closed || !_request.searchFilter.hasActiveFilters) {
      return Future.value();
    }
    final hadSearch = hasActiveSearch;
    _request.searchFilter = SearchFilter.empty;
    _notifySearchFilters();
    _notifyContentSwitch();
    if (hasActiveSearch || hadSearch) {
      return super.refresh(discard: true);
    }
    return Future.value();
  }

  void setSearchQuery(String? query) {
    if (_closed) return;
    final normalized = query?.trim();
    final nextQuery = normalized == null || normalized.isEmpty
        ? null
        : normalized;
    _request.query = nextQuery;
    _resourceFeedStale = true;
    _notifyContentSwitch();
  }

  @override
  Future<void> refresh({
    bool discard = false,
    String? query,
    int? category,
    String? taxonomyKey,
    CategoryFeedSort? categorySort,
    bool searchAllCategories = false,
    SearchFilter? searchFilter,
    bool resetSearchFilters = false,
  }) {
    if (_closed) return Future.value();
    final normalized = query?.trim();
    final nextQuery = normalized == null || normalized.isEmpty
        ? null
        : normalized;
    final nextFilter = resetSearchFilters
        ? SearchFilter.empty
        : (searchFilter ?? _request.searchFilter);
    final inSearch = nextQuery != null || nextFilter.hasIncludedTags;
    final nextCategory = searchAllCategories
        ? null
        : (category ?? (!inSearch ? null : ResourceKind.video.index));
    final nextTaxonomy = inSearch || nextCategory == null
        ? null
        : (taxonomyKey ??
              (nextCategory == _request.category
                  ? _request.taxonomyKey
                  : null));
    final nextCategorySort = inSearch || nextCategory == null
        ? CategoryFeedSort.latest
        : (categorySort ??
              (nextCategory == _request.category
                  ? _request.categorySort
                  : CategoryFeedSort.latest));
    final queryChanged = nextQuery != _request.query;
    final categoryChanged = nextCategory != _request.category;
    final taxonomyChanged = nextTaxonomy != _request.taxonomyKey;
    final categorySortChanged = nextCategorySort != _request.categorySort;
    final filterChanged = nextFilter != _request.searchFilter;
    final changed =
        _resourceFeedStale ||
        queryChanged ||
        categoryChanged ||
        taxonomyChanged ||
        categorySortChanged ||
        searchAllCategories != _request.searchAllCategories ||
        filterChanged;
    _resourceFeedStale = false;
    _request.query = nextQuery;
    _request.category = nextCategory;
    _request.taxonomyKey = nextTaxonomy;
    _request.categorySort = nextCategorySort;
    _request.searchAllCategories = searchAllCategories;
    _request.searchFilter = nextFilter;
    if (categoryChanged) _notifySections();
    if (categoryChanged || taxonomyChanged || categorySortChanged) {
      _notifyTaxonomy();
    }
    if (filterChanged) _notifySearchFilters();
    if (queryChanged ||
        categoryChanged ||
        taxonomyChanged ||
        categorySortChanged ||
        filterChanged) {
      _notifyContentSwitch();
    }
    if (nextCategory != null && !inSearch) {
      unawaited(ensureTaxonomyLoaded());
    }
    if (!inSearch &&
        nextCategory == null &&
        _request.homeMode == HomeFeedMode.recommended) {
      _request.renewRecommendations();
    }
    return super.refresh(discard: discard || changed);
  }

  Future<void> reload() {
    if (query == null &&
        category == null &&
        !hasActiveSearch &&
        _request.homeMode == HomeFeedMode.following) {
      return refreshFollowing();
    }
    return refresh(
      query: query,
      category: category,
      taxonomyKey: taxonomyKey,
      searchAllCategories: _request.searchAllCategories,
    );
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    session?.removeListener(_onSessionChanged);
    _settings?.removeListener(_onSettingsChanged);
    topicResults.dispose();
    userResults.dispose();
    followingItems.dispose();
    _followingMeta.dispose();
    _sectionsNotifier.dispose();
    _taxonomyNotifier.dispose();
    _searchHistoryTrendingNotifier.dispose();
    _searchMetaNotifier.dispose();
    _searchFiltersNotifier.dispose();
    _contentSwitchNotifier.dispose();
    super.dispose();
  }
}

class _DiscoverQuery {
  _DiscoverQuery(this.repository) {
    renewRecommendations();
  }
  final ResourceRepository repository;
  final _random = Random();
  int _seed = 0;
  String? query;
  int? category;
  String? taxonomyKey;
  CategoryFeedSort categorySort = CategoryFeedSort.latest;
  bool searchAllCategories = false;
  SearchFilter searchFilter = SearchFilter.empty;
  HomeFeedMode homeMode = HomeFeedMode.recommended;

  void renewRecommendations() {
    const maximumSeed = 0x7fffffff;
    final next = _random.nextInt(maximumSeed) + 1;
    _seed = next == _seed ? next % maximumSeed + 1 : next;
  }

  Future<PageSlice<Resource>> fetch(int page) {
    final hasKeyword = query != null && query!.isNotEmpty;
    final hasIncludedTags = searchFilter.hasIncludedTags;
    if (hasKeyword || hasIncludedTags) {
      if (!searchFilter.hasActiveFilters && hasKeyword) {
        return repository.page(page, query: query, category: category);
      }
      return repository.searchAll(
        page,
        query: query ?? '',
        category: category,
        sort: searchFilter.sort,
        publishedWithin: searchFilter.publishedWithin,
        tags: searchFilter.tags,
        excludeTags: searchFilter.excludeTags,
      );
    }
    if (category == null) {
      return switch (homeMode) {
        HomeFeedMode.recommended => repository.recommendations(
          page,
          seed: _seed,
        ),
        HomeFeedMode.latest => repository.latestFeed(page),
        HomeFeedMode.following => Future.value(PageSlice(const [], false)),
      };
    }
    return repository.categoryFeed(
      page,
      category: category!,
      taxonomyKey: taxonomyKey != null && taxonomyKey!.isNotEmpty
          ? taxonomyKey
          : null,
      sort: categorySort.apiValue,
    );
  }
}
