import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import 'gallery_page_indicator.dart';

class ResourceGalleryPager extends StatefulWidget {
  const ResourceGalleryPager({
    super.key,
    required this.sources,
    required this.images,
    required this.onOpen,
    this.aspectRatio = 4 / 5,
  });
  final double aspectRatio;
  final List<String> sources;
  final MediaImageCache images;
  final void Function(int index) onOpen;
  @override
  State<ResourceGalleryPager> createState() => _ResourceGalleryPagerState();
}

class _ResourceGalleryPagerState extends State<ResourceGalleryPager> {
  int _index = 0;
  PageController? _pages;
  int _revision = 0;
  Object get _storageId => 'gallery-position-${Object.hashAll(widget.sources)}';
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pages != null) return;
    final saved = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _storageId);
    if (saved is int && widget.sources.isNotEmpty) {
      _index = saved.clamp(0, widget.sources.length - 1);
    }
    _pages = PageController(initialPage: _index, keepPage: false);
  }

  void _changed(int index) {
    setState(() => _index = index);
    PageStorage.maybeOf(
      context,
    )?.writeState(context, index, identifier: _storageId);
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ResourceGalleryPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.sources, widget.sources)) return;
    final previous = _index < oldWidget.sources.length
        ? oldWidget.sources[_index]
        : null;
    final retained = previous == null ? -1 : widget.sources.indexOf(previous);
    _index = retained < 0 ? 0 : retained;
    final target = _index;
    final request = ++_revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && request == _revision && (_pages?.hasClients ?? false)) {
        _pages!.jumpToPage(target);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
                      onPageChanged: _changed,
                      itemBuilder: (context, index) => InkWell(
                        onTap: () => widget.onOpen(index),
                        child: MediaImage(
                          key: ValueKey(widget.sources[index]),
                          source: widget.sources[index],
                          cache: widget.images,
                          fit: BoxFit.contain,
                          semanticLabel: '图片 ${index + 1}',
                          priority: index == _index
                              ? ImageLoadPriority.foreground
                              : ImageLoadPriority.background,
                        ),
                      ),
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
          if (widget.sources.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: GalleryPageIndicator(
                index: _index,
                count: widget.sources.length,
              ),
            ),
        ],
      ),
    );
  }
}
