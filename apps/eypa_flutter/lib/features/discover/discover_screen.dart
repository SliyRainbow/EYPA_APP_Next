import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/debouncer.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/content_section.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../resources/resource_feed.dart';
import 'discover_view_model.dart';
import 'following_feed_view.dart';
import 'interest_onboarding_sheet.dart';
import 'recommendation_feedback_sheet.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    required this.model,
    required this.images,
    required this.openResource,
    this.openTopic,
    this.openUser,
    this.onLogin,
    this.initialTag,
    this.active = true,
  });

  final DiscoverViewModel model;
  final MediaImageCache images;
  final ValueChanged<Resource> openResource;
  final ValueChanged<CommunityPost>? openTopic;
  final ValueChanged<int>? openUser;
  final VoidCallback? onLogin;
  final String? initialTag;
  final bool active;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen>
    with TickerProviderStateMixin {
  static const _scopeAllWorks = -1;
  static const _scopeTopics = -2;
  static const _scopeUsers = -3;

  final _search = TextEditingController();
  final _isEmptySearch = ValueNotifier<bool>(true);
  late Listenable _recentTrendingListenable;
  late Listenable _suggestionsListenable;
  final _searchFocus = FocusNode();
  late final AnimationController _searchTransition;
  late final CurvedAnimation _searchCurve;
  late final AnimationController _spinController;
  bool _searching = false;
  bool _launchedWithInitialTag = false;
  bool _onboardingSheetOpen = false;
  int? _browseCategory;
  int _searchScope = _scopeAllWorks;
  final _debounce = Debouncer(delay: const Duration(milliseconds: 400));

  @override
  void initState() {
    super.initState();
    _searchTransition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _searchCurve = CurvedAnimation(
      parent: _searchTransition,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _isEmptySearch.value = _search.text.trim().isEmpty;
    _search.addListener(_onSearchTextChanged);
    _recentTrendingListenable = Listenable.merge([
      widget.model.searchHistoryTrendingListenable,
      _isEmptySearch,
    ]);
    _suggestionsListenable = Listenable.merge([
      widget.model.searchMetaListenable,
      _search,
    ]);
    widget.model.contentSwitchListenable.addListener(_onModelChanged);
    final initialTags = widget.initialTag == null
        ? const <String>[]
        : SearchFilter.normalizeTags([widget.initialTag!]);
    if (initialTags.isNotEmpty) {
      _searching = true;
      _launchedWithInitialTag = true;
      _searchScope = _scopeAllWorks;
      _searchTransition.value = 1.0;
      widget.model.setSearchMode(true);
      widget.model.initialize(
        initialSearchFilter: SearchFilter(tags: initialTags),
        searchAllCategories: true,
      );
    } else {
      widget.model.initialize().then((_) => _maybeShowInterestOnboarding());
    }
  }

  @override
  void didUpdateWidget(covariant DiscoverScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      oldWidget.model.contentSwitchListenable.removeListener(_onModelChanged);
      widget.model.contentSwitchListenable.addListener(_onModelChanged);
      _recentTrendingListenable = Listenable.merge([
        widget.model.searchHistoryTrendingListenable,
        _isEmptySearch,
      ]);
      _suggestionsListenable = Listenable.merge([
        widget.model.searchMetaListenable,
        _search,
      ]);
    }
    if (!oldWidget.active && widget.active) {
      unawaited(_maybeShowInterestOnboarding());
    }
  }

  void _onSearchTextChanged() {
    final isEmpty = _search.text.trim().isEmpty;
    if (_isEmptySearch.value != isEmpty) {
      _isEmptySearch.value = isEmpty;
    }
  }

  void _onModelChanged() {
    if (!mounted || !widget.active || _searching) return;
    if (widget.model.isLoggedIn && widget.model.isRecommendedHomeFeed) {
      unawaited(_maybeShowInterestOnboarding());
    }
  }

  Future<void> _maybeShowInterestOnboarding() async {
    if (!mounted ||
        !widget.active ||
        _searching ||
        _onboardingSheetOpen ||
        !widget.model.isLoggedIn ||
        !widget.model.isRecommendedHomeFeed) {
      return;
    }
    final overview = await widget.model.checkInterestOnboarding();
    if (!mounted ||
        overview == null ||
        !widget.active ||
        _searching ||
        _onboardingSheetOpen) {
      return;
    }
    _onboardingSheetOpen = true;
    try {
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => InterestOnboardingSheet(
          overview: overview,
          onSave: (tagIds) async {
            await widget.model.saveOnboardingInterests(tagIds);
          },
          onSkip: widget.model.skipInterestOnboarding,
        ),
      );
    } finally {
      _onboardingSheetOpen = false;
    }
  }

  Future<void> _openFeedbackMenu(Resource resource) async {
    if (!widget.model.isLoggedIn) return;
    _searchFocus.unfocus();
    final action = await showModalBottomSheet<RecommendationFeedbackAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => RecommendationFeedbackSheet(
        resource: resource,
        loadTargets: widget.model.loadFeedbackTargets,
        currentUserId: widget.model.currentUserId,
      ),
    );
    if (!mounted || action == null) return;
    await _handleFeedbackAction(resource, action);
  }

  Future<void> _handleFeedbackAction(
    Resource source,
    RecommendationFeedbackAction action,
  ) async {
    switch (action) {
      case DismissArticleAction(:final resource):
        final snapshot = widget.model.removeArticleLocally(resource.id);
        await _runOptimisticFeedback(
          snapshot: snapshot,
          message: '已隐藏该内容并减少同类推荐',
          undoFallback: '撤销隐藏失败，请稍后重试',
          onUndo: () =>
              widget.model.restoreRecommendationArticle(resource.id, snapshot),
          onCommit: () =>
              widget.model.dismissRecommendationArticle(resource.id),
        );
      case MuteAuthorAction(:final authorId, :final authorName):
        final snapshot = widget.model.removeAuthorLocally(authorId);
        await _runOptimisticFeedback(
          snapshot: snapshot,
          message: '已减少推荐作者「$authorName」的作品',
          undoFallback: '撤销操作失败，请稍后重试',
          onUndo: () =>
              widget.model.unmuteRecommendationAuthor(authorId, snapshot),
          onCommit: () => widget.model.muteRecommendationAuthor(authorId),
        );
      case MuteTagAction(:final tag):
        final snapshot = widget.model.removeTagLocally(source.id, tag.name);
        await _runOptimisticFeedback(
          snapshot: snapshot,
          message: '已减少推荐「${tag.name}」相关内容',
          undoFallback: '撤销操作失败，请稍后重试',
          onUndo: () => widget.model.unmuteRecommendationTag(tag.id, snapshot),
          onCommit: () => widget.model.muteRecommendationTag(tag.id),
        );
    }
  }

  Future<void> _runOptimisticFeedback({
    required List<({int index, Resource item})> snapshot,
    required String message,
    required String undoFallback,
    required Future<void> Function() onUndo,
    required Future<void> Function() onCommit,
  }) async {
    final owner = widget.model.session?.generation ?? -1;
    final messenger = ScaffoldMessenger.of(context);
    _showUndoSnackBar(
      messenger,
      message: message,
      onUndo: () async {
        if (owner != (widget.model.session?.generation ?? -1)) return;
        try {
          await onUndo();
        } catch (exception) {
          if (!mounted || owner != (widget.model.session?.generation ?? -1)) {
            return;
          }
          messenger.showSnackBar(
            SnackBar(
              content: Text(formatUserError(exception, fallback: undoFallback)),
            ),
          );
        }
      },
    );
    try {
      await onCommit();
    } catch (exception) {
      if (!mounted || owner != (widget.model.session?.generation ?? -1)) {
        return;
      }
      widget.model.restoreItems(snapshot);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(formatUserError(exception, fallback: '操作失败，请稍后重试')),
          ),
        );
    }
  }

  void _showUndoSnackBar(
    ScaffoldMessengerState messenger, {
    required String message,
    required Future<void> Function() onUndo,
  }) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              unawaited(onUndo());
            },
          ),
        ),
      );
  }

  void _searchChanged(String value) {
    _debounce.run(() {
      if (!mounted) return;
      _applyQuery(value);
      unawaited(widget.model.updateSearchMeta(value));
    });
  }

  void _submit(String value) {
    _debounce.cancel();
    widget.model.recordSearchQuery(value);
    _applyQuery(value);
    unawaited(widget.model.updateSearchMeta(value));
    _searchFocus.unfocus();
  }

  void _selectSearchTerm(String term) {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return;
    _search.text = trimmed;
    _search.selection = TextSelection.collapsed(offset: trimmed.length);
    _submit(trimmed);
  }

  bool get _isContentScope =>
      _searchScope != _scopeTopics && _searchScope != _scopeUsers;

  void _applyQuery(String value) {
    final trimmed = value.trim();
    if (_searchScope == _scopeTopics) {
      if (trimmed.isEmpty) {
        widget.model.refresh(category: _browseCategory);
        return;
      }
      widget.model.setSearchQuery(trimmed);
      widget.model.topicResults.refresh(discard: true);
      return;
    }
    if (_searchScope == _scopeUsers) {
      if (trimmed.isEmpty) {
        widget.model.refresh(category: _browseCategory);
        return;
      }
      widget.model.setSearchQuery(trimmed);
      widget.model.userResults.refresh(discard: true);
      return;
    }
    final hasIncludedTags = widget.model.includeTags.isNotEmpty;
    if (trimmed.isEmpty && !hasIncludedTags) {
      widget.model.refresh(category: _browseCategory);
      return;
    }
    if (_searchScope == _scopeAllWorks) {
      widget.model.refresh(query: trimmed, searchAllCategories: true);
      return;
    }
    widget.model.refresh(query: trimmed, category: _searchScope);
  }

  Future<void> _openTagFilterSheet() async {
    _searchFocus.unfocus();
    final result =
        await showModalBottomSheet<
          ({List<String> tags, List<String> excludeTags})
        >(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (context) => _SearchTagFilterSheet(
            initialTags: widget.model.includeTags,
            initialExcludeTags: widget.model.excludeTags,
          ),
        );
    if (!mounted || result == null) return;
    final hadIncludedTags = widget.model.includeTags.isNotEmpty;
    final hasNextIncludedTags = result.tags.isNotEmpty;
    final hasKeyword = _search.text.trim().isNotEmpty;
    await widget.model.setTagFilters(
      tags: result.tags,
      excludeTags: result.excludeTags,
    );
    if (!mounted) return;
    if (!hasKeyword && (hasNextIncludedTags || hadIncludedTags)) {
      _applyQuery(_search.text);
    }
  }

  Future<void> _clearSearchFilters() async {
    final hadIncludedTags = widget.model.includeTags.isNotEmpty;
    await widget.model.clearSearchFilters();
    if (!mounted) return;
    if (_search.text.trim().isEmpty && hadIncludedTags) {
      widget.model.refresh(category: _browseCategory);
    }
  }

  Future<void> _openSearch() async {
    if (_searching) return;
    Tooltip.dismissAllToolTips();
    _browseCategory = widget.model.category;
    _searchScope = _browseCategory ?? _scopeAllWorks;
    setState(() => _searching = true);
    widget.model.setSearchMode(true);
    _searchTransition.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);
    try {
      await _searchTransition.forward().orCancel;
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && _searching && widget.active) _searchFocus.requestFocus();
    } on TickerCanceled {
      // An interrupted expansion must never request focus later.
    }
  }

  void _closeSearch() {
    if (!_searching) return;
    _debounce.cancel();
    _searchFocus.unfocus();
    _search.clear();
    widget.model.setSearchMode(false);
    widget.model.clearSearchMeta();
    if (widget.model.query != null || widget.model.hasActiveSearchFilters) {
      widget.model.refresh(category: _browseCategory, resetSearchFilters: true);
    }
    setState(() => _searching = false);
    _searchTransition.reverseDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    _searchTransition.reverse();
  }

  Future<void> _shuffleBatch() async {
    if (!MediaQuery.disableAnimationsOf(context)) {
      unawaited(_spinController.forward(from: 0));
    }
    await widget.model.refresh(discard: true, category: widget.model.category);
  }

  @override
  void dispose() {
    widget.model.contentSwitchListenable.removeListener(_onModelChanged);
    _debounce.dispose();
    _spinController.dispose();
    _searchCurve.dispose();
    _searchTransition.dispose();
    _search.removeListener(_onSearchTextChanged);
    _isEmptySearch.dispose();
    _search.dispose();
    _searchFocus.dispose();
    widget.model.dispose();
    super.dispose();
  }

  String _scopeLabel(int scope) => switch (scope) {
    _scopeAllWorks => '全部作品',
    _scopeTopics => '帖子',
    _scopeUsers => '用户',
    >= 0 && < 5 => ResourceKind.values[scope].label,
    _ => '资源',
  };

  Widget _searchField(double fieldHeight) => SearchBar(
    key: const ValueKey('discover-search'),
    controller: _search,
    focusNode: _searchFocus,
    hintText: '搜索${_scopeLabel(_searchScope)}…',
    constraints: BoxConstraints(minHeight: fieldHeight),
    textInputAction: TextInputAction.search,
    leading: const Icon(Icons.search, size: 22),
    onChanged: _searchChanged,
    onSubmitted: _submit,
    trailing: [
      PopupMenuButton<int>(
        tooltip: '搜索类型',
        initialValue: _searchScope,
        onSelected: (value) {
          setState(() => _searchScope = value);
          _debounce.cancel();
          _applyQuery(_search.text);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: _scopeAllWorks, child: Text('全部作品')),
          for (final kind in ResourceKind.values)
            PopupMenuItem(value: kind.index, child: Text(kind.label)),
          if (widget.openTopic != null)
            const PopupMenuItem(value: _scopeTopics, child: Text('社区帖子')),
          if (widget.openUser != null)
            const PopupMenuItem(value: _scopeUsers, child: Text('社区用户')),
        ],
        icon: const Icon(Icons.tune, size: 20),
      ),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _search,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: '清除搜索',
                onPressed: () {
                  _search.clear();
                  _debounce.cancel();
                  widget.model.clearSearchMeta();
                  _applyQuery('');
                  _searchFocus.requestFocus();
                },
                icon: const Icon(Icons.close, size: 20),
              ),
      ),
    ],
  );

  Widget _toolbar(double height) => LayoutBuilder(
    builder: (context, constraints) {
      final cancelWidth = (MediaQuery.textScalerOf(context).scale(14) * 2 + 32)
          .clamp(64.0, 120.0);
      final expandedWidth = constraints.maxWidth - cancelWidth - 8;
      return AnimatedBuilder(
        animation: _searchCurve,
        child: _searchField(height),
        builder: (context, field) {
          final progress = _searchCurve.value;
          final idle = !_searching && _searchTransition.isDismissed;
          return SizedBox(
            height: height,
            child: Stack(
              alignment: Alignment.centerRight,
              children: [
                IgnorePointer(
                  ignoring: !idle,
                  child: ExcludeSemantics(
                    excluding: !idle,
                    child: Opacity(
                      opacity: 1 - progress,
                      child: Row(
                        children: [
                          const Expanded(child: Text('首页')),
                          IconButton(
                            tooltip: '搜索',
                            onPressed: _openSearch,
                            icon: const Icon(Icons.search),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!idle)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IgnorePointer(
                        ignoring: !_searching || !_searchTransition.isCompleted,
                        child: ExcludeFocus(
                          excluding: !_searching,
                          child: SizedBox(
                            key: const ValueKey('discover-search-reveal'),
                            width: 48 + (expandedWidth - 48) * progress,
                            height: height,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(height / 2),
                              child: OverflowBox(
                                alignment: Alignment.centerRight,
                                minWidth: expandedWidth,
                                maxWidth: expandedWidth,
                                child: FadeTransition(
                                  opacity: _searchCurve,
                                  child: field,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 8 * progress),
                      ClipRect(
                        child: Align(
                          widthFactor: progress,
                          child: SizedBox(
                            width: cancelWidth,
                            child: FadeTransition(
                              opacity: _searchCurve,
                              child: TextButton(
                                onPressed: _searching ? _closeSearch : null,
                                child: const Text('取消'),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      );
    },
  );

  String _scopeChipLabel(int scope) {
    final base = _scopeLabel(scope);
    final overview = widget.model.searchOverview;
    if (overview == null) return base;
    final count = switch (scope) {
      _scopeAllWorks => overview.worksCount,
      _scopeTopics => overview.topicCount,
      _scopeUsers => overview.userCount,
      >= 0 && < 5 => overview.countForKind(ResourceKind.values[scope]),
      _ => 0,
    };
    return count > 0 ? '$base $count' : base;
  }

  Widget _buildSearchScopeBar(ColorScheme scheme) {
    final scopes = <int>[
      _scopeAllWorks,
      for (final kind in ResourceKind.values) kind.index,
      if (widget.openTopic != null) _scopeTopics,
      if (widget.openUser != null) _scopeUsers,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: widget.model.searchMetaListenable,
          builder: (context, _) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(
              children: [
                for (final scope in scopes)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_scopeChipLabel(scope)),
                      selected: _searchScope == scope,
                      onSelected: (_) {
                        if (_searchScope == scope) return;
                        setState(() => _searchScope = scope);
                        _debounce.cancel();
                        _applyQuery(_search.text);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_isContentScope)
          ListenableBuilder(
            listenable: widget.model.searchFiltersListenable,
            builder: (context, _) {
              final filter = widget.model.searchFilter;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    key: const ValueKey('discover-search-filter-bar'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: Row(
                      children: [
                        for (final sort in SearchSort.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              key: ValueKey('discover-sort-${sort.name}'),
                              visualDensity: VisualDensity.compact,
                              label: Text(sort.label),
                              selected: filter.sort == sort,
                              onSelected: (_) {
                                unawaited(widget.model.setSearchSort(sort));
                              },
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            key: const ValueKey('discover-tag-filter-button'),
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.sell_outlined, size: 15),
                            label: Text(
                              filter.tagFilterCount > 0
                                  ? '标签 (${filter.tagFilterCount})'
                                  : '标签',
                            ),
                            selected: filter.tagFilterCount > 0,
                            onSelected: (_) => _openTagFilterSheet(),
                          ),
                        ),
                        if (filter.hasActiveFilters)
                          ActionChip(
                            key: const ValueKey(
                              'discover-clear-filters-button',
                            ),
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.clear_all, size: 15),
                            label: const Text('清除筛选'),
                            onPressed: _clearSearchFilters,
                          ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    key: const ValueKey('discover-search-time-bar'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: Row(
                      children: [
                        for (final window in SearchPublishedWithin.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              key: ValueKey('discover-time-${window.name}'),
                              visualDensity: VisualDensity.compact,
                              label: Text(window.label),
                              selected: filter.publishedWithin == window,
                              onSelected: (_) {
                                unawaited(
                                  widget.model.setPublishedWithin(window),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (filter.tags.isNotEmpty || filter.excludeTags.isNotEmpty)
                    SingleChildScrollView(
                      key: const ValueKey('discover-active-tags-bar'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                      child: Row(
                        children: [
                          for (final tag in filter.tags)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InputChip(
                                visualDensity: VisualDensity.compact,
                                label: Text('+$tag'),
                                onDeleted: () async {
                                  final remaining = filter.tags
                                      .where((item) => item != tag)
                                      .toList(growable: false);
                                  await widget.model.removeIncludeTag(tag);
                                  if (!mounted) return;
                                  if (_search.text.trim().isEmpty &&
                                      remaining.isEmpty) {
                                    widget.model.refresh(
                                      category: _browseCategory,
                                    );
                                  }
                                },
                              ),
                            ),
                          for (final tag in filter.excludeTags)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InputChip(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: scheme.errorContainer
                                    .withValues(alpha: 0.45),
                                label: Text('-$tag'),
                                onDeleted: () {
                                  unawaited(widget.model.removeExcludeTag(tag));
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ListenableBuilder(
          listenable: _recentTrendingListenable,
          builder: (context, _) {
            if (!_isEmptySearch.value) return const SizedBox.shrink();
            final recentSearches = widget.model.recentSearches;
            final trendingTerms = widget.model.trendingTerms;
            if (recentSearches.isEmpty && trendingTerms.isEmpty) {
              return const SizedBox.shrink();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (recentSearches.isNotEmpty)
                  Column(
                    key: const ValueKey('discover-recent-searches'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 8, 2),
                        child: Row(
                          children: [
                            Icon(
                              Icons.history,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '最近搜索',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const Spacer(),
                            TextButton(
                              key: const ValueKey(
                                'discover-clear-recent-searches',
                              ),
                              onPressed: widget.model.clearRecentSearches,
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                minimumSize: const Size(0, 28),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              child: const Text('清空'),
                            ),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        child: Row(
                          children: [
                            for (final term in recentSearches)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: InputChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(Icons.history, size: 14),
                                  label: Text(term),
                                  deleteButtonTooltipMessage: '删除搜索记录',
                                  onPressed: () => _selectSearchTerm(term),
                                  onDeleted: () =>
                                      widget.model.removeRecentSearch(term),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                if (trendingTerms.isNotEmpty)
                  Column(
                    key: const ValueKey('discover-trending-searches'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.local_fire_department_outlined,
                              size: 14,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '热门搜索',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        child: Row(
                          children: [
                            for (final item in trendingTerms)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: Icon(
                                    Icons.local_fire_department_outlined,
                                    size: 14,
                                    color: scheme.primary,
                                  ),
                                  label: Text(item.term),
                                  onPressed: () => _selectSearchTerm(item.term),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
        ListenableBuilder(
          listenable: _suggestionsListenable,
          builder: (context, _) {
            final trimmedQuery = _search.text.trim();
            final suggestions = widget.model.suggestions;
            if (trimmedQuery.isEmpty || suggestions.isEmpty) {
              return const SizedBox.shrink();
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Row(
                children: [
                  for (final suggestion in suggestions.take(8))
                    if (suggestion != trimmedQuery)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.search, size: 14),
                          label: Text(suggestion),
                          onPressed: () => _selectSearchTerm(suggestion),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget? _buildTaxonomyBar(BuildContext context) {
    if (_searching || widget.model.category == null) return null;
    final terms = widget.model.activeTaxonomyTerms;
    final sortSelector = _buildCategorySortSelector(context);
    if (terms.isEmpty) {
      return Align(alignment: Alignment.centerLeft, child: sortSelector);
    }
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('全部'),
                    selected: widget.model.taxonomyKey == null,
                    onSelected: (_) => widget.model.selectTaxonomy(null),
                  ),
                ),
                for (final term in terms)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(term.nameZh),
                      selected: widget.model.taxonomyKey == term.key,
                      onSelected: (_) => widget.model.selectTaxonomy(term.key),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        sortSelector,
      ],
    );
  }

  Widget _buildCategorySortSelector(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeSort = widget.model.categorySort;
    return DecoratedBox(
      key: const ValueKey('discover-category-sort-bar'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in CategoryFeedSort.values)
              Semantics(
                button: true,
                selected: activeSort == option,
                child: Material(
                  color: activeSort == option
                      ? scheme.secondaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: ValueKey('discover-category-sort-${option.apiValue}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => widget.model.setCategorySort(option),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        option.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: activeSort == option
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: activeSort == option
                              ? scheme.onSecondaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget? _buildHomeFeedBar(BuildContext context) {
    if (_searching || widget.model.category != null) return null;
    final scheme = Theme.of(context).colorScheme;
    final currentMode = widget.model.homeMode;
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _modePill(
                  scheme: scheme,
                  selected: currentMode == HomeFeedMode.recommended,
                  icon: Icons.auto_awesome_outlined,
                  selectedIcon: Icons.auto_awesome,
                  label: '推荐',
                  onTap: () =>
                      widget.model.setHomeMode(HomeFeedMode.recommended),
                ),
                const SizedBox(width: 8),
                _modePill(
                  scheme: scheme,
                  selected: currentMode == HomeFeedMode.latest,
                  icon: Icons.schedule_outlined,
                  selectedIcon: Icons.schedule,
                  label: '最新',
                  onTap: () => widget.model.setHomeMode(HomeFeedMode.latest),
                ),
                const SizedBox(width: 8),
                _modePill(
                  scheme: scheme,
                  selected: currentMode == HomeFeedMode.following,
                  icon: Icons.people_outline,
                  selectedIcon: Icons.people,
                  label: '关注',
                  onTap: () {
                    if (!widget.model.isLoggedIn && widget.onLogin != null) {
                      widget.onLogin!();
                      return;
                    }
                    widget.model.setHomeMode(HomeFeedMode.following);
                  },
                ),
              ],
            ),
          ),
        ),
        if (currentMode == HomeFeedMode.recommended) ...[
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: widget.model,
            builder: (context, _) => FilledButton.tonalIcon(
              onPressed: widget.model.loading ? null : _shuffleBatch,
              style: FilledButton.styleFrom(
                minimumSize: const Size(40, 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                visualDensity: VisualDensity.compact,
              ),
              icon: RotationTransition(
                turns: _spinController,
                child: const Icon(Icons.sync, size: 16),
              ),
              label: const Text('换一换', style: TextStyle(fontSize: 12.5)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _modePill({
    required ColorScheme scheme,
    required bool selected,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? scheme.secondaryContainer : scheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(999),
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? selectedIcon : icon,
              size: 16,
              color: selected
                  ? scheme.onSecondaryContainer
                  : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildTopicResults() => PagedList<CommunityPost>(
    model: widget.model.topicResults,
    emptyMessage: '没有找到相关社区帖子',
    skeletonCount: 5,
    skeletonBuilder: (_) => const AvatarRowSkeleton(avatarSize: 40, lines: 2),
    itemBuilder: (context, post) => Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: UserAvatar(source: post.avatar, images: widget.images),
        title: Text(post.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${post.plate} · ${post.author} · ${post.replies} 回复',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: widget.openTopic == null
            ? null
            : () {
                _searchFocus.unfocus();
                widget.openTopic!(post);
              },
      ),
    ),
  );

  Widget _buildUserResults() => PagedList<UserProfile>(
    model: widget.model.userResults,
    emptyMessage: '没有找到相关社区用户',
    skeletonCount: 5,
    skeletonBuilder: (_) => const AvatarRowSkeleton(
      avatarSize: 40,
      lines: 2,
      showTrailingPill: true,
      trailingWidth: 36,
      trailingHeight: 18,
    ),
    itemBuilder: (context, user) => Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: UserAvatar(source: user.avatar, images: widget.images),
        title: Row(
          children: [
            Flexible(
              child: Text(
                user.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (user.level > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Lv.${user.level}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: user.description.isEmpty
            ? null
            : Text(
                user.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: const Icon(Icons.chevron_right),
        onTap: widget.openUser == null
            ? null
            : () {
                _searchFocus.unfocus();
                widget.openUser!(user.id);
              },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final fieldHeight = 48 + MediaQuery.textScalerOf(context).scale(16) - 16;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_searching || !widget.active || _launchedWithInitialTag,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.active && _searching) _closeSearch();
      },
      child: Column(
        children: [
          AppBar(
            toolbarHeight: fieldHeight + 8,
            titleSpacing: 16,
            title: _toolbar(fieldHeight),
          ),
          if (_searching) _buildSearchScopeBar(scheme),
          SizeTransition(
            sizeFactor: ReverseAnimation(_searchCurve),
            alignment: AlignmentDirectional.topStart,
            child: IgnorePointer(
              ignoring: _searching,
              child: ExcludeFocus(
                excluding: _searching,
                child: ExcludeSemantics(
                  excluding: _searching,
                  child: ListenableBuilder(
                    listenable: widget.model.sectionsListenable,
                    builder: (context, _) {
                      final sections = widget.model.sections;
                      final selected = sections.indexWhere(
                        (section) => section.id == widget.model.category,
                      );
                      return Column(
                        children: [
                          if (widget.model.sectionsError != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                widget.model.sectionsError!,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          DefaultTabController(
                            key: ValueKey(sections.length),
                            length: sections.length,
                            initialIndex: selected < 0 ? 0 : selected,
                            child: Builder(
                              builder: (context) {
                                final targetIndex = selected < 0 ? 0 : selected;
                                final controller = DefaultTabController.maybeOf(
                                  context,
                                );
                                if (controller != null &&
                                    controller.index != targetIndex &&
                                    !controller.indexIsChanging) {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (controller.index != targetIndex &&
                                        targetIndex < controller.length) {
                                      controller.animateTo(targetIndex);
                                    }
                                  });
                                }
                                return TabBar(
                                  isScrollable: true,
                                  tabAlignment: TabAlignment.start,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  dividerColor: Colors.transparent,
                                  onTap: (index) {
                                    _browseCategory = sections[index].id;
                                    widget.model.refresh(
                                      category: _browseCategory,
                                    );
                                  },
                                  tabs: [
                                    for (final section in sections)
                                      Tab(text: section.title),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.model.contentSwitchListenable,
              builder: (context, _) {
                if (_searching &&
                    widget.model.query != null &&
                    _searchScope == _scopeTopics) {
                  return _buildTopicResults();
                }
                if (_searching &&
                    widget.model.query != null &&
                    _searchScope == _scopeUsers) {
                  return _buildUserResults();
                }
                final activeCat = widget.model.category;
                if (!_searching &&
                    activeCat == null &&
                    widget.model.query == null &&
                    widget.model.homeMode == HomeFeedMode.following) {
                  return FollowingFeedView(
                    model: widget.model,
                    images: widget.images,
                    header: _buildHomeFeedBar(context),
                    onOpenResource: (resource) {
                      _searchFocus.unfocus();
                      widget.openResource(resource);
                    },
                    onOpenTopic: widget.openTopic == null
                        ? null
                        : (post) {
                            _searchFocus.unfocus();
                            widget.openTopic!(post);
                          },
                    onOpenUser: widget.openUser == null
                        ? null
                        : (userId) {
                            _searchFocus.unfocus();
                            widget.openUser!(userId);
                          },
                  );
                }
                final skeletonKind =
                    activeCat != null &&
                        activeCat >= 0 &&
                        activeCat < ResourceKind.values.length
                    ? ResourceKind.values[activeCat]
                    : null;
                final showReasonSlot =
                    widget.model.isLoggedIn &&
                    !_searching &&
                    activeCat == null &&
                    widget.model.query == null &&
                    widget.model.homeMode == HomeFeedMode.recommended;
                return ResourceFeed(
                  model: widget.model,
                  images: widget.images,
                  header:
                      _buildHomeFeedBar(context) ?? _buildTaxonomyBar(context),
                  showReasonSlot: showReasonSlot,
                  allowReasons: widget.model.isLoggedIn,
                  skeletonKind: skeletonKind,
                  onOpen: (resource) {
                    _searchFocus.unfocus();
                    widget.openResource(resource);
                  },
                  onFeedbackMenu: showReasonSlot ? _openFeedbackMenu : null,
                  onRefresh: widget.model.reload,
                  emptyMessage: !widget.model.hasActiveSearch
                      ? (widget.model.homeMode == HomeFeedMode.following
                            ? '关注的创作者还没有发布新作品'
                            : '这个分区暂时没有作品')
                      : '没有找到相关作品，试试其他关键词或筛选条件',
                  storageKey: 'discover',
                  queryKey: (
                    widget.model.category,
                    widget.model.taxonomyKey,
                    widget.model.categorySort,
                    widget.model.query,
                    widget.model.homeMode,
                    widget.model.searchFilter,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchTagFilterSheet extends StatefulWidget {
  const _SearchTagFilterSheet({
    required this.initialTags,
    required this.initialExcludeTags,
  });

  final List<String> initialTags;
  final List<String> initialExcludeTags;

  @override
  State<_SearchTagFilterSheet> createState() => _SearchTagFilterSheetState();
}

class _SearchTagFilterSheetState extends State<_SearchTagFilterSheet> {
  final _includeController = TextEditingController();
  final _excludeController = TextEditingController();
  late List<String> _tags;
  late List<String> _excludeTags;
  String? _includeError;
  String? _excludeError;

  @override
  void initState() {
    super.initState();
    _tags = List<String>.of(widget.initialTags);
    _excludeTags = List<String>.of(widget.initialExcludeTags);
  }

  @override
  void dispose() {
    _includeController.dispose();
    _excludeController.dispose();
    super.dispose();
  }

  void _addTags({required bool exclude}) {
    final controller = exclude ? _excludeController : _includeController;
    final target = exclude ? _excludeTags : _tags;
    final opposite = exclude ? _tags : _excludeTags;
    final raw = controller.text.trim();
    if (raw.isEmpty) {
      setState(() {
        if (exclude) {
          _excludeError = '请输入标签名称';
        } else {
          _includeError = '请输入标签名称';
        }
      });
      return;
    }

    String? error;
    final parts = raw
        .split(RegExp(r'[,，]'))
        .map((piece) => piece.trim())
        .where((piece) => piece.isNotEmpty);
    for (final part in parts) {
      if (part.length > SearchFilter.maxTagLength) {
        error = '单个标签最多 ${SearchFilter.maxTagLength} 个字符';
        continue;
      }
      final lower = part.toLowerCase();
      if (target.any((existing) => existing.toLowerCase() == lower)) {
        continue;
      }
      if (target.length >= SearchFilter.maxTagsPerList) {
        error = exclude
            ? '最多添加 ${SearchFilter.maxTagsPerList} 个排除标签'
            : '最多添加 ${SearchFilter.maxTagsPerList} 个包含标签';
        break;
      }
      opposite.removeWhere((existing) => existing.toLowerCase() == lower);
      target.add(part);
    }

    setState(() {
      if (exclude) {
        _excludeError = error;
      } else {
        _includeError = error;
      }
      if (error == null) {
        controller.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('标签筛选', style: textTheme.titleMedium)),
                TextButton(
                  key: const ValueKey('tag-filter-reset'),
                  onPressed: _tags.isEmpty && _excludeTags.isEmpty
                      ? null
                      : () => setState(() {
                          _tags.clear();
                          _excludeTags.clear();
                          _includeError = null;
                          _excludeError = null;
                        }),
                  child: const Text('重置'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '包含标签 (${_tags.length}/${SearchFilter.maxTagsPerList})',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tag-filter-include-input'),
                    controller: _includeController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addTags(exclude: false),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '输入包含标签，逗号分隔',
                      errorText: _includeError,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  key: const ValueKey('tag-filter-include-add'),
                  onPressed: () => _addTags(exclude: false),
                  child: const Text('添加'),
                ),
              ],
            ),
            if (_tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in _tags)
                    InputChip(
                      label: Text('+$tag'),
                      onDeleted: () => setState(() {
                        _tags.remove(tag);
                        _includeError = null;
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              '排除标签 (${_excludeTags.length}/${SearchFilter.maxTagsPerList})',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tag-filter-exclude-input'),
                    controller: _excludeController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addTags(exclude: true),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '输入排除标签，逗号分隔',
                      errorText: _excludeError,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  key: const ValueKey('tag-filter-exclude-add'),
                  onPressed: () => _addTags(exclude: true),
                  child: const Text('添加'),
                ),
              ],
            ),
            if (_excludeTags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in _excludeTags)
                    InputChip(
                      backgroundColor: scheme.errorContainer.withValues(
                        alpha: 0.45,
                      ),
                      label: Text('-$tag'),
                      onDeleted: () => setState(() {
                        _excludeTags.remove(tag);
                        _excludeError = null;
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('tag-filter-apply'),
                    onPressed: () => Navigator.of(context).pop((
                      tags: List<String>.unmodifiable(_tags),
                      excludeTags: List<String>.unmodifiable(_excludeTags),
                    )),
                    child: const Text('应用筛选'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
