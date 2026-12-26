import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../resources/resource_feed.dart';
import 'discover_view_model.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    required this.model,
    required this.images,
    required this.openResource,
    this.openTopic,
    this.openUser,
    this.onLogin,
    this.active = true,
  });

  final DiscoverViewModel model;
  final MediaImageCache images;
  final ValueChanged<Resource> openResource;
  final ValueChanged<CommunityPost>? openTopic;
  final ValueChanged<int>? openUser;
  final VoidCallback? onLogin;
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
  final _searchFocus = FocusNode();
  late final AnimationController _searchTransition;
  late final CurvedAnimation _searchCurve;
  late final AnimationController _spinController;
  bool _searching = false;
  int? _browseCategory;
  int _searchScope = _scopeAllWorks;
  Timer? _debounce;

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
    widget.model.initialize();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _applyQuery(value);
      unawaited(widget.model.updateSearchMeta(value));
    });
  }

  void _submit(String value) {
    _debounce?.cancel();
    _applyQuery(value);
    unawaited(widget.model.updateSearchMeta(value));
    _searchFocus.unfocus();
  }

  void _applyQuery(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      widget.model.refresh(category: _browseCategory);
      return;
    }
    if (_searchScope == _scopeTopics) {
      widget.model.refresh(query: trimmed, searchAllCategories: true);
      widget.model.topicResults.refresh(discard: true);
      return;
    }
    if (_searchScope == _scopeUsers) {
      widget.model.refresh(query: trimmed, searchAllCategories: true);
      widget.model.userResults.refresh(discard: true);
      return;
    }
    if (_searchScope == _scopeAllWorks) {
      widget.model.refresh(query: trimmed, searchAllCategories: true);
      return;
    }
    widget.model.refresh(query: trimmed, category: _searchScope);
  }

  Future<void> _openSearch() async {
    if (_searching) return;
    Tooltip.dismissAllToolTips();
    _browseCategory = widget.model.category;
    _searchScope = _browseCategory ?? _scopeAllWorks;
    setState(() => _searching = true);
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
    _debounce?.cancel();
    _searchFocus.unfocus();
    _search.clear();
    widget.model.clearSearchMeta();
    if (widget.model.query != null) {
      widget.model.refresh(category: _browseCategory);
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
    _debounce?.cancel();
    _spinController.dispose();
    _searchCurve.dispose();
    _searchTransition.dispose();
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
          _debounce?.cancel();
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
                  _debounce?.cancel();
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
    final suggestions = widget.model.suggestions;
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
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
                        _debounce?.cancel();
                        _applyQuery(_search.text);
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (suggestions.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Row(
                children: [
                  for (final suggestion in suggestions.take(8))
                    if (suggestion != _search.text.trim())
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.search, size: 14),
                          label: Text(suggestion),
                          onPressed: () {
                            _search.text = suggestion;
                            _search.selection = TextSelection.collapsed(
                              offset: suggestion.length,
                            );
                            _submit(suggestion);
                          },
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget? _buildTaxonomyBar(BuildContext context) {
    if (_searching || widget.model.category == null) return null;
    final terms = widget.model.activeTaxonomyTerms;
    if (terms.isEmpty) return null;
    return SingleChildScrollView(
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
          FilledButton.tonalIcon(
            onPressed: widget.model.loading ? null : _shuffleBatch,
            style: FilledButton.styleFrom(
              minimumSize: const Size(40, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              visualDensity: VisualDensity.compact,
            ),
            icon: RotationTransition(
              turns: _spinController,
              child: const Icon(Icons.sync, size: 16),
            ),
            label: const Text('换一换', style: TextStyle(fontSize: 12.5)),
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
      canPop: !_searching || !widget.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.active && _searching) _closeSearch();
      },
      child: Column(
        children: [
          AppBar(
            automaticallyImplyLeading: false,
            toolbarHeight: fieldHeight + 8,
            titleSpacing: 16,
            title: _toolbar(fieldHeight),
          ),
          if (_searching) _buildSearchScopeBar(scheme),
          SizeTransition(
            sizeFactor: ReverseAnimation(_searchCurve),
            // Keep the field supported by the locked Flutter OH 1.0.2 SDK.
            // ignore: deprecated_member_use
            axisAlignment: -1,
            child: IgnorePointer(
              ignoring: _searching,
              child: ExcludeFocus(
                excluding: _searching,
                child: ExcludeSemantics(
                  excluding: _searching,
                  child: ListenableBuilder(
                    listenable: widget.model,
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
              listenable: widget.model,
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
                  onRefresh: widget.model.reload,
                  emptyMessage: widget.model.query == null
                      ? (widget.model.homeMode == HomeFeedMode.following
                            ? '关注的创作者还没有发布新作品'
                            : '这个分区暂时没有作品')
                      : '没有找到相关作品，试试其他关键词',
                  storageKey: 'discover',
                  queryKey: (
                    widget.model.category,
                    widget.model.taxonomyKey,
                    widget.model.query,
                    widget.model.homeMode,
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
