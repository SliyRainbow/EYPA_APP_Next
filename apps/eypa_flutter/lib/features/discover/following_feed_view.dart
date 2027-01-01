import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/following_feed.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../resources/resource_card.dart';
import 'discover_view_model.dart';

/// Following tab stream in Discover supporting mixed works and forum topics,
/// source filtering (`全部` / `作品` / `帖子`), and suggested creators with inline
/// follow toggles.
class FollowingFeedView extends StatefulWidget {
  const FollowingFeedView({
    super.key,
    required this.model,
    required this.images,
    required this.onOpenResource,
    this.onOpenTopic,
    this.onOpenUser,
    this.header,
  });

  final DiscoverViewModel model;
  final MediaImageCache images;
  final ValueChanged<Resource> onOpenResource;
  final ValueChanged<CommunityPost>? onOpenTopic;
  final ValueChanged<int>? onOpenUser;
  final Widget? header;

  @override
  State<FollowingFeedView> createState() => _FollowingFeedViewState();
}

class _FollowingFeedViewState extends State<FollowingFeedView> {
  final _scroll = ScrollController();
  late Listenable _mergedListenable;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _mergedListenable = _createMergedListenable(widget.model);
    if (widget.model.isLoggedIn) {
      widget.model.loadFollowingAuthors();
    }
  }

  Listenable _createMergedListenable(DiscoverViewModel model) =>
      Listenable.merge([model.followingMetaListenable, model.followingItems]);

  @override
  void didUpdateWidget(covariant FollowingFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      _mergedListenable = _createMergedListenable(widget.model);
      if (widget.model.isLoggedIn) {
        widget.model.loadFollowingAuthors();
      }
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    if (_scroll.position.extentAfter < 600 &&
        widget.model.followingItems.canLoadNextAutomatically) {
      widget.model.followingItems.loadNext();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _toggleFollow(SuggestedCreator creator) async {
    try {
      await widget.model.toggleFollowSuggestedCreator(creator.id);
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '更新关注状态失败，请稍后重试')),
        ),
      );
    }
  }

  Widget _buildAuthorFilterStrip(BuildContext context) {
    final authors = widget.model.followingAuthors;
    if (authors.isEmpty) return const SizedBox.shrink();
    final selectedId = widget.model.followingAuthorId;
    return SingleChildScrollView(
      key: const ValueKey('following-author-strip'),
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AuthorFilterItem(
            key: const ValueKey('following-author-all'),
            label: '全部',
            selected: selectedId == null,
            onTap: () => widget.model.setFollowingAuthor(null),
            avatar: Builder(
              builder: (context) {
                final scheme = Theme.of(context).colorScheme;
                final isSelected = selectedId == null;
                return ClipOval(
                  child: SizedBox.square(
                    dimension: 44,
                    child: ColoredBox(
                      color: isSelected
                          ? scheme.secondaryContainer
                          : scheme.surfaceContainerHigh,
                      child: Icon(
                        Icons.people_outline_rounded,
                        size: 22,
                        color: isSelected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          for (final author in authors) ...[
            const SizedBox(width: 8),
            _AuthorFilterItem(
              key: ValueKey('following-author-${author.id}'),
              label: author.name.isEmpty ? '创作者' : author.name,
              selected: selectedId == author.id,
              onTap: () => widget.model.setFollowingAuthor(author.id),
              avatar: UserAvatar(
                source: author.avatar,
                images: widget.images,
                size: 44,
                priority: ImageLoadPriority.normal,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSourceFilterBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.model.followingSource;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < FollowingFeedSource.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ChoiceChip(
              key: ValueKey(
                'following-filter-${FollowingFeedSource.values[i].name}',
              ),
              label: Text(FollowingFeedSource.values[i].label),
              selected: selected == FollowingFeedSource.values[i],
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              selectedColor: scheme.secondaryContainer,
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: selected == FollowingFeedSource.values[i]
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: selected == FollowingFeedSource.values[i]
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              onSelected: (_) => widget.model.setFollowingSource(
                FollowingFeedSource.values[i],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _emptyMessage(
    FollowingFeedSource source,
    bool followingAnyone,
    UserProfile? selectedAuthor,
    int? selectedAuthorId,
  ) {
    if (!followingAnyone) {
      return '还没有关注任何创作者';
    }
    if (selectedAuthorId != null) {
      final name = selectedAuthor?.name.trim() ?? '';
      final subject = name.isNotEmpty ? name : '该创作者';
      return switch (source) {
        FollowingFeedSource.all => '$subject 最近还没有发布新动态',
        FollowingFeedSource.content => '$subject 最近还没有发布新作品',
        FollowingFeedSource.forumTopic => '$subject 最近还没有发布新帖子',
      };
    }
    return switch (source) {
      FollowingFeedSource.all => '关注的创作者最近还没有发布新动态',
      FollowingFeedSource.content => '关注的创作者最近还没有发布新作品',
      FollowingFeedSource.forumTopic => '关注的创作者最近还没有发布新帖子',
    };
  }

  String _emptySubtitle(bool followingAnyone, int? selectedAuthorId) {
    if (!followingAnyone) {
      return '关注喜欢的创作者，在这里第一时间看到他们的作品和社区帖子。';
    }
    if (selectedAuthorId != null) {
      return '可以切换回“全部”查看其他关注创作者的最新动态。';
    }
    return '去发现更多感兴趣的创作者，或稍后下拉刷新看看。';
  }

  Widget _buildEmptyAndSuggestions(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final followingAnyone = widget.model.followingAnyone;
    final selectedAuthorId = widget.model.followingAuthorId;
    final selectedAuthor = widget.model.selectedFollowingAuthor;
    final creators = widget.model.suggestedCreators;
    final loadingSuggestions = widget.model.suggestedCreatorsLoading;
    final suggestionsError = widget.model.suggestedCreatorsError;
    final followedAny = creators.any((c) => c.following);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          child: Column(
            children: [
              Icon(
                followingAnyone
                    ? Icons.dynamic_feed_outlined
                    : Icons.person_add_alt_1_outlined,
                size: 40,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                _emptyMessage(
                  widget.model.followingSource,
                  followingAnyone,
                  selectedAuthor,
                  selectedAuthorId,
                ),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _emptySubtitle(followingAnyone, selectedAuthorId),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (selectedAuthorId != null) ...[
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  key: const ValueKey('following-clear-author-filter'),
                  onPressed: () => widget.model.setFollowingAuthor(null),
                  icon: const Icon(Icons.people_outline_rounded, size: 18),
                  label: const Text('查看全部关注'),
                ),
              ] else if (followedAny) ...[
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  key: const ValueKey('following-refresh-after-follow'),
                  onPressed: widget.model.refreshFollowing,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('刷新关注动态'),
                ),
              ],
            ],
          ),
        ),
        if (loadingSuggestions && creators.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: ShimmerSweep(
              child: Column(
                children: [
                  AvatarRowSkeleton(
                    avatarSize: 44,
                    lines: 2,
                    showTrailingPill: true,
                    trailingWidth: 68,
                    trailingHeight: 30,
                  ),
                  SizedBox(height: 10),
                  AvatarRowSkeleton(
                    avatarSize: 44,
                    lines: 2,
                    showTrailingPill: true,
                    trailingWidth: 68,
                    trailingHeight: 30,
                  ),
                  SizedBox(height: 10),
                  AvatarRowSkeleton(
                    avatarSize: 44,
                    lines: 2,
                    showTrailingPill: true,
                    trailingWidth: 68,
                    trailingHeight: 30,
                  ),
                ],
              ),
            ),
          )
        else if (suggestionsError != null && creators.isEmpty)
          StatePanel(
            message: suggestionsError,
            icon: Icons.cloud_off_outlined,
            action: () => widget.model.loadSuggestedCreators(force: true),
            actionLabel: '重试推荐',
          )
        else if (creators.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  size: 18,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  followingAnyone ? '发现更多创作者' : '推荐关注的创作者',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Column(
            key: const ValueKey('following-suggested-creators'),
            children: [
              for (var i = 0; i < creators.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _SuggestedCreatorCard(
                  creator: creators[i],
                  images: widget.images,
                  pending: widget.model.isFollowPending(creators[i].id),
                  onToggleFollow: () => _toggleFollow(creators[i]),
                  onOpenUser: widget.onOpenUser == null
                      ? null
                      : () => widget.onOpenUser!(creators[i].id),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _mergedListenable,
      builder: (context, _) {
        final feed = widget.model.followingItems;
        final showInitialLoading =
            feed.loading && feed.items.isEmpty && feed.error == null;

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = math.min(constraints.maxWidth, 720.0);
            final padding = constraints.maxWidth > 640 ? 20.0 : 12.0;
            final side = (constraints.maxWidth - maxWidth) / 2 + padding;
            final contentWidth = maxWidth - padding * 2;
            final dpr = MediaQuery.devicePixelRatioOf(context);
            final decodeWidth = (contentWidth * dpr).ceil().clamp(240, 1280);

            return RefreshIndicator(
              onRefresh: widget.model.refreshFollowing,
              child: CustomScrollView(
                key: const PageStorageKey('discover-following'),
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (widget.header != null)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                      sliver: SliverToBoxAdapter(child: widget.header),
                    ),
                  if (widget.model.followingAuthors.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 10, side, 2),
                      sliver: SliverToBoxAdapter(
                        child: _buildAuthorFilterStrip(context),
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 4),
                    sliver: SliverToBoxAdapter(
                      child: _buildSourceFilterBar(context),
                    ),
                  ),
                  if (feed.refreshing && feed.items.isNotEmpty)
                    const SliverToBoxAdapter(
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (showInitialLoading)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 16),
                      sliver: const SliverToBoxAdapter(
                        child: ShimmerSweep(
                          child: Column(
                            children: [
                              ResourceCardSkeleton(index: 0),
                              SizedBox(height: 12),
                              ForumPostSkeleton(),
                              SizedBox(height: 12),
                              ResourceCardSkeleton(index: 1),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (feed.items.isEmpty && feed.error != null)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: StatePanel(
                        message: feed.error!,
                        icon: Icons.cloud_off_outlined,
                        action: widget.model.refreshFollowing,
                        actionLabel: '重试',
                      ),
                    )
                  else if (feed.items.isEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 28),
                      sliver: SliverToBoxAdapter(
                        child: _buildEmptyAndSuggestions(context),
                      ),
                    )
                  else ...[
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 16),
                      sliver: SliverList.separated(
                        itemCount: feed.items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final item = feed.items[index];
                          return switch (item) {
                            FollowingContentItem() => KeyedSubtree(
                              key: ValueKey(
                                'following-content-card-${item.content.id}',
                              ),
                              child: ResourceCard(
                                resource: item.content,
                                images: widget.images,
                                allowReason: false,
                                coverPriority: index < 4
                                    ? ImageLoadPriority.foreground
                                    : ImageLoadPriority.background,
                                avatarPriority: index < 4
                                    ? ImageLoadPriority.normal
                                    : ImageLoadPriority.background,
                                decodeWidth: decodeWidth,
                                onTap: () =>
                                    widget.onOpenResource(item.content),
                              ),
                            ),
                            FollowingForumTopicItem() =>
                              FollowingForumTopicCard(
                                key: ValueKey(
                                  'following-topic-card-${item.topic.id}',
                                ),
                                item: item,
                                images: widget.images,
                                decodeWidth: decodeWidth,
                                onTap: widget.onOpenTopic == null
                                    ? null
                                    : () => widget.onOpenTopic!(item.topic),
                                onOpenUser:
                                    widget.onOpenUser == null ||
                                        item.topic.authorId <= 0
                                    ? null
                                    : () => widget.onOpenUser!(
                                        item.topic.authorId,
                                      ),
                              ),
                          };
                        },
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: feed.error != null
                            ? StatePanel(
                                message: feed.error!,
                                action: feed.loadNext,
                              )
                            : feed.loading
                            ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            : Center(
                                child: TextButton(
                                  onPressed: feed.hasMore
                                      ? feed.loadNext
                                      : null,
                                  child: Text(
                                    feed.hasMore ? '加载更多' : '已显示全部内容',
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class FollowingForumTopicCard extends StatelessWidget {
  const FollowingForumTopicCard({
    super.key,
    required this.item,
    required this.images,
    this.decodeWidth = 640,
    this.onTap,
    this.onOpenUser,
  });

  final FollowingForumTopicItem item;
  final MediaImageCache images;
  final int decodeWidth;
  final VoidCallback? onTap;
  final VoidCallback? onOpenUser;

  String _withheldNotice() => switch (item.viewAccess) {
    'SIGNIN' => '该帖子正文需登录后进入详情查看',
    'REPLY' => '该帖子包含回复可见内容，点击进入详情查看',
    'VIP' => '该帖子为会员可见内容，点击进入详情查看',
    _ => '点击进入帖子详情查看完整内容',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final topic = item.topic;
    final previewImages = item.images.isNotEmpty
        ? item.images.take(3).toList(growable: false)
        : (topic.cover.isNotEmpty ? [topic.cover] : const <String>[]);
    final timestamp = item.publishedAt.isNotEmpty
        ? item.publishedAt
        : topic.date;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        margin: EdgeInsets.zero,
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: onOpenUser,
                      child: UserAvatar(
                        source: topic.avatar,
                        images: images,
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            topic.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (timestamp.isNotEmpty)
                            Text(
                              timestamp,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (topic.plate.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          topic.plate,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (topic.isQuestion) ...[
                      Container(
                        margin: const EdgeInsets.only(top: 2, right: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: topic.solved
                              ? scheme.tertiaryContainer
                              : scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          topic.solved ? '已解决' : '问答',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: topic.solved
                                ? scheme.onTertiaryContainer
                                : scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                    Expanded(
                      child: Text(
                        topic.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                if (item.previewWithheld) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _withheldNotice(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (item.excerpt.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    item.excerpt,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ],
                if (!item.previewWithheld && previewImages.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (previewImages.length == 1)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: MediaImage(
                          source: previewImages.first,
                          cache: images,
                          decodeWidth: decodeWidth,
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        for (var i = 0; i < previewImages.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: MediaImage(
                                  source: previewImages[i],
                                  cache: images,
                                  decodeWidth: (decodeWidth / 3).round().clamp(
                                    160,
                                    480,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    _metric(
                      scheme,
                      Icons.visibility_outlined,
                      formatCompactNumber(topic.views),
                    ),
                    const SizedBox(width: 14),
                    _metric(
                      scheme,
                      Icons.chat_bubble_outline_rounded,
                      formatCompactNumber(topic.replies),
                    ),
                    const SizedBox(width: 14),
                    _metric(
                      scheme,
                      item.favorited
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      formatCompactNumber(topic.favorites),
                      highlighted: item.favorited,
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '帖子',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metric(
    ColorScheme scheme,
    IconData icon,
    String text, {
    bool highlighted = false,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        icon,
        size: 15,
        color: highlighted ? scheme.primary : scheme.onSurfaceVariant,
      ),
      const SizedBox(width: 4),
      Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: highlighted ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class _SuggestedCreatorCard extends StatelessWidget {
  const _SuggestedCreatorCard({
    required this.creator,
    required this.images,
    required this.pending,
    required this.onToggleFollow,
    this.onOpenUser,
  });

  final SuggestedCreator creator;
  final MediaImageCache images;
  final bool pending;
  final VoidCallback onToggleFollow;
  final VoidCallback? onOpenUser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        key: ValueKey('suggested-creator-${creator.id}'),
        margin: EdgeInsets.zero,
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpenUser,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                UserAvatar(source: creator.avatarUrl, images: images, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              creator.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (creator.level > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Lv.${creator.level}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (creator.bio.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          creator.bio,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        '${formatCompactNumber(creator.works)} 作品 · ${formatCompactNumber(creator.likes)} 获赞',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (creator.following)
                  OutlinedButton(
                    key: ValueKey('suggested-creator-follow-${creator.id}'),
                    onPressed: pending ? null : onToggleFollow,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(72, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('已关注'),
                  )
                else
                  FilledButton.tonal(
                    key: ValueKey('suggested-creator-follow-${creator.id}'),
                    onPressed: pending ? null : onToggleFollow,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(72, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('关注'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthorFilterItem extends StatelessWidget {
  const _AuthorFilterItem({
    super.key,
    required this.label,
    required this.selected,
    required this.avatar,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Widget avatar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 62,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? scheme.primary : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: avatar,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
