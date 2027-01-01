import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/debouncer.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/sliver_masonry_grid.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/resource.dart';
import '../resources/resource_card.dart';
import 'profile_view_model.dart';

class PublicProfileTabBarDelegate extends SliverPersistentHeaderDelegate {
  PublicProfileTabBarDelegate({
    required this.tabBar,
    required this.backgroundColor,
    required this.dividerColor,
  });

  final TabBar tabBar;
  final Color backgroundColor;
  final Color dividerColor;

  @override
  double get minExtent => tabBar.preferredSize.height + 1;

  @override
  double get maxExtent => tabBar.preferredSize.height + 1;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => Material(
    color: backgroundColor,
    elevation: overlapsContent ? 1 : 0,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        tabBar,
        Divider(height: 1, thickness: 0.8, color: dividerColor),
      ],
    ),
  );

  @override
  bool shouldRebuild(covariant PublicProfileTabBarDelegate oldDelegate) =>
      tabBar != oldDelegate.tabBar ||
      backgroundColor != oldDelegate.backgroundColor ||
      dividerColor != oldDelegate.dividerColor;
}

class PublicProfileWorksTab extends StatefulWidget {
  const PublicProfileWorksTab({
    super.key,
    required this.profileModel,
    required this.images,
    required this.onRefresh,
    this.onOpenResource,
    required this.storageKey,
  });

  final ProfileViewModel profileModel;
  final MediaImageCache images;
  final Future<void> Function() onRefresh;
  final ValueChanged<Resource>? onOpenResource;
  final String storageKey;

  @override
  State<PublicProfileWorksTab> createState() => _PublicProfileWorksTabState();
}

class _PublicProfileWorksTabState extends State<PublicProfileWorksTab>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final Debouncer _searchDebounce = Debouncer(
    delay: const Duration(milliseconds: 350),
  );
  String _lastSyncedKeyword = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _lastSyncedKeyword = widget.profileModel.worksKeyword;
    _searchController.text = _lastSyncedKeyword;
  }

  @override
  void didUpdateWidget(covariant PublicProfileWorksTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileModel != widget.profileModel) {
      _searchDebounce.cancel();
      _lastSyncedKeyword = widget.profileModel.worksKeyword;
      _searchController.value = TextEditingValue(
        text: _lastSyncedKeyword,
        selection: TextSelection.collapsed(offset: _lastSyncedKeyword.length),
      );
    }
  }

  @override
  void dispose() {
    _searchDebounce.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _syncSearchController(String modelKeyword) {
    if (modelKeyword == _lastSyncedKeyword) return;
    _lastSyncedKeyword = modelKeyword;
    if (_searchController.text != modelKeyword) {
      _searchController.value = TextEditingValue(
        text: modelKeyword,
        selection: TextSelection.collapsed(offset: modelKeyword.length),
      );
    }
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce.run(() {
      if (!mounted) return;
      _lastSyncedKeyword = value.trim().length > 100
          ? value.trim().substring(0, 100)
          : value.trim();
      unawaited(widget.profileModel.applyWorksKeyword(value));
    });
  }

  void _submitSearch(String value) {
    _searchDebounce.cancel();
    final trimmed = value.trim();
    _lastSyncedKeyword = trimmed.length > 100
        ? trimmed.substring(0, 100)
        : trimmed;
    unawaited(widget.profileModel.applyWorksKeyword(value));
  }

  void _clearSearch() {
    _searchDebounce.cancel();
    _lastSyncedKeyword = '';
    _searchController.clear();
    setState(() {});
    unawaited(widget.profileModel.clearWorksKeyword());
  }

  Widget _buildTypeFilterBar(BuildContext context) {
    final model = widget.profileModel;
    final profile = model.profile;
    final allCount = profile?.posts ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  key: const ValueKey('profile-works-type-all'),
                  label: Text(allCount > 0 ? '全部 ($allCount)' : '全部'),
                  selected: model.selectedWorksType == null,
                  onSelected: (_) => model.selectWorksType(null),
                ),
                for (final kind in ResourceKind.values) ...[
                  const SizedBox(width: 8),
                  Builder(
                    builder: (_) {
                      final count = profile?.worksCountForKind(kind) ?? 0;
                      return ChoiceChip(
                        key: ValueKey('profile-works-type-${kind.name}'),
                        label: Text(
                          count > 0 ? '${kind.label} ($count)' : kind.label,
                        ),
                        selected: model.selectedWorksType == kind,
                        onSelected: (_) => model.selectWorksType(kind),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < AuthorWorkSort.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Builder(
                    builder: (_) {
                      final sort = AuthorWorkSort.values[i];
                      return ChoiceChip(
                        key: ValueKey('profile-works-sort-${sort.name}'),
                        label: Text(sort.label),
                        selected: model.selectedWorksSort == sort,
                        onSelected: (_) => model.selectWorksSort(sort),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('profile-works-search-input'),
            controller: _searchController,
            focusNode: _searchFocus,
            maxLength: 100,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: '搜索该创作者的作品标题或标签',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      key: const ValueKey('profile-works-search-clear'),
                      tooltip: '清空搜索',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _clearSearch,
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.profileModel,
      builder: (context, _) {
        final selectedType = widget.profileModel.selectedWorksType;
        final selectedSort = widget.profileModel.selectedWorksSort;
        final keyword = widget.profileModel.worksKeyword;
        _syncSearchController(keyword);
        final emptyMessage = keyword.isNotEmpty
            ? selectedType == null
                  ? '未找到包含“$keyword”的公开作品'
                  : '未找到包含“$keyword”的公开${selectedType.label}作品'
            : selectedType == null
            ? '暂无公开作品'
            : '暂无公开${selectedType.label}作品';
        return _ResourceMasonryTab(
          model: widget.profileModel.works,
          images: widget.images,
          onRefresh: widget.onRefresh,
          onOpenResource: widget.onOpenResource,
          header: _buildTypeFilterBar(context),
          emptyMessage: emptyMessage,
          storageKey:
              '${widget.storageKey}-${selectedType?.name ?? 'all'}-${selectedSort.name}-$keyword',
        );
      },
    );
  }
}

class PublicProfileCollectionsTab extends StatefulWidget {
  const PublicProfileCollectionsTab({
    super.key,
    required this.profileModel,
    required this.images,
    required this.onRefresh,
    this.onOpenResource,
    required this.storageKey,
  });

  final ProfileViewModel profileModel;
  final MediaImageCache images;
  final Future<void> Function() onRefresh;
  final ValueChanged<Resource>? onOpenResource;
  final String storageKey;

  @override
  State<PublicProfileCollectionsTab> createState() =>
      _PublicProfileCollectionsTabState();
}

class _PublicProfileCollectionsTabState
    extends State<PublicProfileCollectionsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Widget _buildFolderBar(BuildContext context) {
    final model = widget.profileModel;
    final scheme = Theme.of(context).colorScheme;
    if (model.collectionFolders.isEmpty &&
        !model.foldersLoading &&
        model.foldersError == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ChoiceChip(
              key: const ValueKey('profile-collection-folder-all'),
              label: const Text('全部'),
              selected: model.selectedFolderId == null,
              onSelected: (_) => model.selectCollectionFolder(null),
            ),
            for (final folder in model.collectionFolders) ...[
              const SizedBox(width: 8),
              ChoiceChip(
                key: ValueKey('profile-collection-folder-${folder.id}'),
                avatar: Icon(
                  folder.isPublic ? Icons.public : Icons.lock_outline,
                  size: 16,
                ),
                label: Text('${folder.name} (${folder.itemCount})'),
                selected: model.selectedFolderId == folder.id,
                onSelected: (_) => model.selectCollectionFolder(folder.id),
              ),
            ],
            if (model.foldersLoading) ...[
              const SizedBox(width: 12),
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
            if (model.foldersError != null) ...[
              const SizedBox(width: 8),
              ActionChip(
                key: const ValueKey('profile-collection-folders-retry'),
                avatar: Icon(Icons.refresh, size: 16, color: scheme.primary),
                label: const Text('重试加载收藏夹'),
                onPressed: model.loadCollectionFolders,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.profileModel,
      builder: (context, _) {
        final emptyMessage =
            widget.profileModel.selectedCollectionFolder == null
            ? '暂无公开收藏的作品'
            : '该收藏夹还没有作品';
        return _ResourceMasonryTab(
          model: widget.profileModel.publicFavorites,
          images: widget.images,
          onRefresh: widget.onRefresh,
          onOpenResource: widget.onOpenResource,
          header: _buildFolderBar(context),
          emptyMessage: emptyMessage,
          storageKey:
              '${widget.storageKey}-${widget.profileModel.selectedFolderId ?? 'all'}',
        );
      },
    );
  }
}

class _ResourceMasonryTab extends StatelessWidget {
  const _ResourceMasonryTab({
    required this.model,
    required this.images,
    required this.onRefresh,
    required this.emptyMessage,
    required this.storageKey,
    this.onOpenResource,
    this.header,
  });

  final PagedListViewModel<Resource> model;
  final MediaImageCache images;
  final Future<void> Function() onRefresh;
  final ValueChanged<Resource>? onOpenResource;
  final String emptyMessage;
  final String storageKey;
  final Widget? header;

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 500 &&
        model.canLoadNextAutomatically) {
      model.loadNext();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth, 840.0);
        final side = constraints.maxWidth > 640 ? 20.0 : 10.0;
        final available = (width - side * 2).clamp(120.0, 840.0);
        final gap = constraints.maxWidth > 640 ? 14.0 : 10.0;
        final scaler = MediaQuery.textScalerOf(context);
        final minimumCardWidth = 156 * scaler.scale(14) / 14;
        final columns = ((available + gap) / (minimumCardWidth + gap))
            .floor()
            .clamp(1, 3);
        final cardWidth = (available - (columns - 1) * gap) / columns;
        final showSkeleton =
            model.loading && model.items.isEmpty && model.error == null;

        final scrollView = CustomScrollView(
          key: PageStorageKey<String>(storageKey),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (header != null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 10, side, 0),
                sliver: SliverToBoxAdapter(child: header),
              ),
            if (model.refreshing && model.items.isNotEmpty)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (showSkeleton)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 20),
                sliver: SliverMasonryGrid.builder(
                  crossAxisCount: columns,
                  mainAxisSpacing: gap,
                  crossAxisSpacing: gap,
                  itemCount: columns * 3,
                  itemBuilder: (context, index) =>
                      ResourceCardSkeleton(index: index),
                ),
              )
            else if (model.items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: StatePanel(
                  message: model.error ?? emptyMessage,
                  icon: model.error == null
                      ? Icons.inbox_outlined
                      : Icons.cloud_off_outlined,
                  action: model.error != null ? model.refresh : null,
                  actionLabel: '重试',
                ),
              )
            else ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 16),
                sliver: SliverMasonryGrid.builder(
                  crossAxisCount: columns,
                  mainAxisSpacing: gap,
                  crossAxisSpacing: gap,
                  itemCount: model.items.length,
                  itemBuilder: (context, index) {
                    final item = model.items[index];
                    return ResourceCard(
                      key: ValueKey('profile-resource-${item.id}'),
                      resource: item,
                      images: images,
                      decodeWidth:
                          (cardWidth * MediaQuery.devicePixelRatioOf(context))
                              .ceil()
                              .clamp(160, 1280),
                      onTap: () => onOpenResource?.call(item),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(child: _PagedFooter(model: model)),
            ],
          ],
        );

        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: showSkeleton ? ShimmerSweep(child: scrollView) : scrollView,
          ),
        );
      },
    ),
  );
}

class PublicProfileForumPostsTab extends StatefulWidget {
  const PublicProfileForumPostsTab({
    super.key,
    required this.model,
    required this.images,
    required this.onRefresh,
    this.onOpenTopic,
    required this.storageKey,
  });

  final PagedListViewModel<CommunityPost> model;
  final MediaImageCache images;
  final Future<void> Function() onRefresh;
  final ValueChanged<CommunityPost>? onOpenTopic;
  final String storageKey;

  @override
  State<PublicProfileForumPostsTab> createState() =>
      _PublicProfileForumPostsTabState();
}

class _PublicProfileForumPostsTabState extends State<PublicProfileForumPostsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 500 &&
        widget.model.canLoadNextAutomatically) {
      widget.model.loadNext();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final model = widget.model;
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final showSkeleton =
            model.loading && model.items.isEmpty && model.error == null;
        final side = MediaQuery.sizeOf(context).width > 640 ? 20.0 : 10.0;
        final scrollView = CustomScrollView(
          key: PageStorageKey<String>(widget.storageKey),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (model.refreshing && model.items.isNotEmpty)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (showSkeleton)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 20),
                sliver: SliverList.separated(
                  itemCount: 4,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, _) => const ForumPostSkeleton(),
                ),
              )
            else if (model.items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: StatePanel(
                  message: model.error ?? '暂无公开帖子',
                  icon: model.error == null
                      ? Icons.forum_outlined
                      : Icons.cloud_off_outlined,
                  action: model.error != null ? model.refresh : null,
                  actionLabel: '重试',
                ),
              )
            else ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 16),
                sliver: SliverList.separated(
                  itemCount: model.items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final post = model.items[index];
                    return _ProfileTopicCard(
                      key: ValueKey('profile-topic-${post.id}'),
                      post: post,
                      images: widget.images,
                      onTap: () => widget.onOpenTopic?.call(post),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(child: _PagedFooter(model: model)),
            ],
          ],
        );

        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: showSkeleton ? ShimmerSweep(child: scrollView) : scrollView,
          ),
        );
      },
    );
  }
}

class _ProfileTopicCard extends StatelessWidget {
  const _ProfileTopicCard({
    super.key,
    required this.post,
    required this.images,
    required this.onTap,
  });

  final CommunityPost post;
  final MediaImageCache images;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final excerpt = post.editableText.trim();
    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (post.plate.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        post.plate,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  if (post.isFeatured) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '精华',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (post.date.isNotEmpty)
                    Text(
                      post.date,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                post.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (excerpt.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.chat_bubble_outline,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${post.replies}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Icon(
                    Icons.visibility_outlined,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${post.views}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (post.score != 0) ...[
                    const SizedBox(width: 14),
                    Icon(
                      Icons.thumb_up_outlined,
                      size: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${post.score}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PublicProfileCommentsTab extends StatefulWidget {
  const PublicProfileCommentsTab({
    super.key,
    required this.model,
    required this.images,
    required this.onRefresh,
    required this.authorName,
    required this.authorAvatar,
    this.onOpenResource,
    required this.storageKey,
  });

  final PagedListViewModel<UserProfileComment> model;
  final MediaImageCache images;
  final Future<void> Function() onRefresh;
  final String authorName;
  final String authorAvatar;
  final ValueChanged<Resource>? onOpenResource;
  final String storageKey;

  @override
  State<PublicProfileCommentsTab> createState() =>
      _PublicProfileCommentsTabState();
}

class _PublicProfileCommentsTabState extends State<PublicProfileCommentsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 500 &&
        widget.model.canLoadNextAutomatically) {
      widget.model.loadNext();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final model = widget.model;
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final showSkeleton =
            model.loading && model.items.isEmpty && model.error == null;
        final side = MediaQuery.sizeOf(context).width > 640 ? 20.0 : 10.0;
        final scrollView = CustomScrollView(
          key: PageStorageKey<String>(widget.storageKey),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (model.refreshing && model.items.isNotEmpty)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (showSkeleton)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 20),
                sliver: SliverList.separated(
                  itemCount: 4,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, _) => const AvatarRowSkeleton(),
                ),
              )
            else if (model.items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: StatePanel(
                  message: model.error ?? '暂无公开评论',
                  icon: model.error == null
                      ? Icons.mode_comment_outlined
                      : Icons.cloud_off_outlined,
                  action: model.error != null ? model.refresh : null,
                  actionLabel: '重试',
                ),
              )
            else ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 16),
                sliver: SliverList.separated(
                  itemCount: model.items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final comment = model.items[index];
                    return _ProfileCommentCard(
                      key: ValueKey('profile-comment-${comment.id}'),
                      comment: comment,
                      authorName: widget.authorName,
                      authorAvatar: widget.authorAvatar,
                      images: widget.images,
                      onTap: () => widget.onOpenResource?.call(
                        comment.toResourceSummary(),
                      ),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(child: _PagedFooter(model: model)),
            ],
          ],
        );

        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: showSkeleton ? ShimmerSweep(child: scrollView) : scrollView,
          ),
        );
      },
    );
  }
}

class _ProfileCommentCard extends StatelessWidget {
  const _ProfileCommentCard({
    super.key,
    required this.comment,
    required this.authorName,
    required this.authorAvatar,
    required this.images,
    required this.onTap,
  });

  final UserProfileComment comment;
  final String authorName;
  final String authorAvatar;
  final MediaImageCache images;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final actionText = comment.replyToUser.isNotEmpty
        ? '回复了 @${comment.replyToUser}'
        : '发表了评论';
    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UserAvatar(source: authorAvatar, images: images, size: 26),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      authorName.isEmpty
                          ? actionText
                          : '$authorName · $actionText',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (comment.likeCount > 0) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.favorite_outline,
                      size: 13,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${comment.likeCount}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (comment.createdAt.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      comment.createdAt,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                comment.content,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 68,
                          height: 46,
                          child: comment.articleCover.isNotEmpty
                              ? MediaImage(
                                  source: comment.articleCover,
                                  cache: images,
                                  fit: BoxFit.cover,
                                )
                              : ColoredBox(
                                  color: scheme.surfaceContainerHighest,
                                  child: Icon(
                                    Icons.article_outlined,
                                    size: 20,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    comment.articleKind.label,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSecondaryContainer,
                                    ),
                                  ),
                                ),
                                if (comment.articleAuthorName.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '@${comment.articleAuthorName}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              comment.articleTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PagedFooter<T> extends StatelessWidget {
  const _PagedFooter({required this.model});

  final PagedListViewModel<T> model;

  @override
  Widget build(BuildContext context) {
    if (model.error != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: StatePanel(message: model.error!, action: model.loadNext),
      );
    }
    if (model.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Center(
        child: TextButton(
          onPressed: model.hasMore ? model.loadNext : null,
          child: Text(model.hasMore ? '加载更多' : '已显示全部内容'),
        ),
      ),
    );
  }
}
