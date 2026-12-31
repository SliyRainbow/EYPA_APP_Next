import 'package:flutter/material.dart';

import 'package:eypa/core/paging/paged_list_view_model.dart';
import 'package:eypa/design_system/components/shimmer_skeleton.dart';
import 'package:eypa/design_system/components/state_panel.dart';

class PagedList<T> extends StatefulWidget {
  const PagedList({
    super.key,
    required this.model,
    required this.itemBuilder,
    this.onRefresh,
    this.emptyMessage = '暂时没有内容',
    this.emptyActionLabel,
    this.emptyAction,
    this.padding = const EdgeInsets.all(16),
    this.separatorBuilder,
    this.skeletonBuilder,
    this.skeletonCount = 4,
  });
  final PagedListViewModel<T> model;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Future<void> Function()? onRefresh;
  final String emptyMessage;
  final String? emptyActionLabel;
  final VoidCallback? emptyAction;
  final EdgeInsetsGeometry padding;
  final IndexedWidgetBuilder? separatorBuilder;
  final WidgetBuilder? skeletonBuilder;
  final int skeletonCount;
  @override
  State<PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends State<PagedList<T>> {
  final _scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    _loadInitially();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 500 &&
          widget.model.canLoadNextAutomatically) {
        widget.model.loadNext();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PagedList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model && !widget.model.started) {
      _loadInitially();
    }
  }

  void _loadInitially() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.model.started) widget.model.loadNext();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      if (model.items.isEmpty && model.loading) {
        final skeletonBuilder =
            widget.skeletonBuilder ?? (_) => const AvatarRowSkeleton();
        return ShimmerSweep(
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            padding: widget.padding,
            itemCount: widget.skeletonCount,
            separatorBuilder:
                widget.separatorBuilder ??
                (_, index) => const SizedBox(height: 16),
            itemBuilder: (context, _) => skeletonBuilder(context),
          ),
        );
      }
      if (model.items.isEmpty && model.error != null) {
        return StatePanel(
          message: model.error!,
          action: widget.onRefresh ?? model.refresh,
        );
      }
      return RefreshIndicator(
        onRefresh: widget.onRefresh ?? model.refresh,
        child: ListView.separated(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: widget.padding,
          itemCount: model.items.length + 1,
          separatorBuilder:
              widget.separatorBuilder ??
              (_, index) => const SizedBox(height: 16),
          itemBuilder: (context, index) {
            if (index < model.items.length) {
              return KeyedSubtree(
                key: ValueKey(widget.model.identity(model.items[index])),
                child: widget.itemBuilder(context, model.items[index]),
              );
            }
            if (model.loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (model.error != null) {
              return StatePanel(message: model.error!, action: model.loadNext);
            }
            if (model.items.isEmpty) {
              return StatePanel(
                message: widget.emptyMessage,
                actionLabel: widget.emptyActionLabel ?? '重试',
                action: widget.emptyAction,
              );
            }
            return Center(
              child: TextButton(
                onPressed: model.hasMore ? model.loadNext : null,
                child: Text(model.hasMore ? '加载更多' : '已经到底了'),
              ),
            );
          },
        ),
      );
    },
  );
}
