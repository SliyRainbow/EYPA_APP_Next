import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/sliver_masonry_grid.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/resource.dart';
import 'resource_card.dart';

/// Shared shortest-column masonry waterfall feed for discovery, favorites,
/// history and an author's works, aligned with `next.eqmemory.cn`'s
/// `HomeFeedPanel.vue` + `MasonryGrid.vue`.
class ResourceFeed extends StatefulWidget {
  const ResourceFeed({
    super.key,
    required this.model,
    required this.images,
    required this.onOpen,
    this.onRefresh,
    this.header,
    this.emptyMessage = '暂时没有资源',
    this.storageKey = 'resources',
    this.queryKey,
    this.showReasonSlot = false,
    this.allowReasons = true,
    this.skeletonKind,
    this.onFeedbackMenu,
    this.feedbackMenuTooltip = '不感兴趣',
    this.emptyActionLabel,
    this.emptyAction,
  });

  final PagedListViewModel<Resource> model;
  final MediaImageCache images;
  final ValueChanged<Resource> onOpen;
  final Future<void> Function()? onRefresh;
  final Widget? header;
  final String emptyMessage, storageKey;
  final bool showReasonSlot;
  final bool allowReasons;
  final ResourceKind? skeletonKind;
  final ValueChanged<Resource>? onFeedbackMenu;
  final String feedbackMenuTooltip;
  final String? emptyActionLabel;
  final VoidCallback? emptyAction;

  /// Changing the query starts at the top; refreshing the same query does not.
  final Object? queryKey;

  @override
  State<ResourceFeed> createState() => _ResourceFeedState();
}

class _ResourceFeedState extends State<ResourceFeed> {
  final _scroll = ScrollController();
  bool _layoutCheckScheduled = false,
      _resetScroll = false,
      _hasScrolled = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadMore);
  }

  @override
  void didUpdateWidget(covariant ResourceFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.queryKey != widget.queryKey ||
        oldWidget.model != widget.model) {
      _resetScroll = true;
    }
  }

  void _loadMore() {
    if (!_hasScrolled && _scroll.hasClients && _scroll.offset > 0) {
      setState(() => _hasScrolled = true);
    }
    if (_resetScroll ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions ||
        !widget.model.canLoadNextAutomatically) {
      return;
    }
    if (_scroll.position.extentAfter < 600) widget.model.loadNext();
  }

  void _checkAfterLayout() {
    if (_layoutCheckScheduled) return;
    _layoutCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutCheckScheduled = false;
      if (!mounted) return;
      if (_resetScroll && _scroll.hasClients) {
        _resetScroll = false;
        _scroll.jumpTo(0);
      }
      _loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      return LayoutBuilder(
        builder: (context, constraints) {
          _checkAfterLayout();
          final width = math.min(constraints.maxWidth, 1240.0);
          final padding = constraints.maxWidth > 640 ? 20.0 : 10.0;
          final side = (constraints.maxWidth - width) / 2 + padding;
          final available = width - padding * 2;
          final gap = constraints.maxWidth > 640 ? 14.0 : 10.0;
          final scaler = MediaQuery.textScalerOf(context);
          final minimumCardWidth = 156 * scaler.scale(14) / 14;
          final columns = ((available + gap) / (minimumCardWidth + gap))
              .floor()
              .clamp(1, 4);
          final cardWidth = (available - (columns - 1) * gap) / columns;
          final showSkeletonGrid =
              model.loading && model.items.isEmpty && model.error == null;
          final hasReasonHeader = widget.allowReasons && widget.showReasonSlot;
          final gridTopPadding = widget.header != null ? 10.0 : 12.0;
          final prefixSignature = Object.hash(
            widget.queryKey,
            model.items.firstOrNull?.id,
            model.items.skip(1).firstOrNull?.id,
          );

          final scrollView = CustomScrollView(
            key: PageStorageKey(widget.storageKey),
            controller: _scroll,
            scrollCacheExtent: _hasScrolled
                ? null
                : const ScrollCacheExtent.pixels(0),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (widget.header != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                  sliver: SliverToBoxAdapter(child: widget.header),
                ),
              if (model.refreshing && model.items.isNotEmpty)
                const SliverToBoxAdapter(
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (showSkeletonGrid)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, gridTopPadding, side, 16),
                  sliver: SliverMasonryGrid.builder(
                    crossAxisCount: columns,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    itemCount: columns * 3,
                    itemBuilder: (context, index) => ResourceCardSkeleton(
                      index: index,
                      kind: widget.skeletonKind,
                      showReason: hasReasonHeader && index.isEven,
                    ),
                  ),
                )
              else if (model.items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: StatePanel(
                    message: model.error ?? widget.emptyMessage,
                    icon: model.error == null
                        ? Icons.search_off
                        : Icons.cloud_off_outlined,
                    action: model.hasMore
                        ? model.loadNext
                        : (model.error == null ? widget.emptyAction : null),
                    actionLabel: model.error != null
                        ? '重试'
                        : (model.hasMore
                              ? '继续加载'
                              : (widget.emptyActionLabel ?? '继续加载')),
                  ),
                ),
              if (model.items.isNotEmpty) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, gridTopPadding, side, 16),
                  sliver: SliverMasonryGrid.builder(
                    crossAxisCount: columns,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    prefixSignature: prefixSignature,
                    itemCount: model.items.length,
                    itemBuilder: (context, index) {
                      final resource = model.items[index];
                      final aboveFold = index < columns * 3;
                      return ResourceCard(
                        key: ValueKey(resource.id),
                        resource: resource,
                        images: widget.images,
                        allowReason: widget.allowReasons,
                        coverPriority: aboveFold
                            ? ImageLoadPriority.foreground
                            : ImageLoadPriority.background,
                        avatarPriority: aboveFold
                            ? ImageLoadPriority.normal
                            : ImageLoadPriority.background,
                        decodeWidth:
                            (cardWidth * MediaQuery.devicePixelRatioOf(context))
                                .ceil()
                                .clamp(160, 1280),
                        onTap: () => widget.onOpen(resource),
                        onFeedbackMenu: widget.onFeedbackMenu == null
                            ? null
                            : () => widget.onFeedbackMenu!(resource),
                        feedbackMenuTooltip: widget.feedbackMenuTooltip,
                      );
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: model.error != null
                        ? StatePanel(
                            message: model.error!,
                            action: model.loadNext,
                          )
                        : model.loading
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(),
                            ),
                          )
                        : Center(
                            child: TextButton(
                              onPressed: model.hasMore ? model.loadNext : null,
                              child: Text(model.hasMore ? '加载更多' : '已显示全部内容'),
                            ),
                          ),
                  ),
                ),
              ],
            ],
          );

          return RefreshIndicator(
            onRefresh: widget.onRefresh ?? model.refresh,
            child: showSkeletonGrid
                ? ShimmerSweep(child: scrollView)
                : scrollView,
          );
        },
      );
    },
  );
}
