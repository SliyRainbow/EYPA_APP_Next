import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'pager_index_helper.dart';

typedef RetainedMediaStageItemBuilder =
    Widget Function(BuildContext context, int index, bool isActive);

typedef RetainedMediaStageFooterBuilder =
    Widget Function(
      BuildContext context,
      int currentIndex,
      ValueChanged<int> onSelectPage,
    );

/// Shared media stage pager with [PageStorage] index restoration, source-list
/// retention across rebuilds, clamped stage height, and top-right counter pill.
class RetainedMediaStagePager extends StatefulWidget {
  const RetainedMediaStagePager({
    super.key,
    required this.storageKeyPrefix,
    required this.sources,
    required this.aspectRatio,
    required this.itemBuilder,
    this.footerBuilder,
  });

  final String storageKeyPrefix;
  final List<String> sources;
  final double aspectRatio;
  final RetainedMediaStageItemBuilder itemBuilder;
  final RetainedMediaStageFooterBuilder? footerBuilder;

  @override
  State<RetainedMediaStagePager> createState() =>
      _RetainedMediaStagePagerState();
}

class _RetainedMediaStagePagerState extends State<RetainedMediaStagePager> {
  int _index = 0;
  PageController? _pages;
  int _revision = 0;

  Object get _storageId =>
      '${widget.storageKeyPrefix}${Object.hashAll(widget.sources)}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pages != null) return;
    final restored = restoreStoredPagerController(
      context,
      storageId: _storageId,
      itemCount: widget.sources.length,
    );
    _index = restored.index;
    _pages = restored.controller;
  }

  @override
  void didUpdateWidget(RetainedMediaStagePager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.sources, widget.sources)) return;
    _index = resolveRetainedPageIndex(
      oldWidget.sources,
      widget.sources,
      _index,
    );
    final target = _index;
    final request = ++_revision;
    scheduleRetainedPageJump(
      targetPage: target,
      isActive: () => mounted && request == _revision,
      controller: () => _pages,
    );
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    if (_index == index) return;
    setState(() => _index = index);
    PageStorage.maybeOf(
      context,
    )?.writeState(context, index, identifier: _storageId);
  }

  void _selectPage(int index) {
    if (index < 0 || index >= widget.sources.length) return;
    _onPageChanged(index);
    if (_pages?.hasClients ?? false) {
      _pages!.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.sources.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          SizedBox(
            height: (constraints.maxWidth / widget.aspectRatio).clamp(
              160.0,
              500.0,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: theme.colorScheme.surfaceContainerLowest,
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: widget.sources.length,
                      onPageChanged: _onPageChanged,
                      itemBuilder: (context, index) =>
                          widget.itemBuilder(context, index, index == _index),
                    ),
                  ),
                ),
                if (widget.sources.length > 1)
                  Positioned(
                    right: 16,
                    top: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          '${_index + 1}/${widget.sources.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.footerBuilder != null)
            widget.footerBuilder!(context, _index, _selectPage),
        ],
      ),
    );
  }
}
