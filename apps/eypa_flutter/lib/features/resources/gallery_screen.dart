import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/state_panel.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({
    super.key,
    required this.sources,
    required this.images,
    required this.onSave,
    this.initialIndex = 0,
  });
  final List<String> sources;
  final MediaImageCache images;
  final ValueChanged<String> onSave;
  final int initialIndex;
  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late int _index = widget.sources.isEmpty
      ? 0
      : widget.initialIndex.clamp(0, widget.sources.length - 1);
  late final _pages = PageController(initialPage: _index);
  int _revision = 0;
  @override
  void didUpdateWidget(GalleryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.sources, widget.sources)) return;
    final previous = _index < oldWidget.sources.length
        ? oldWidget.sources[_index]
        : null;
    final retained = previous == null ? -1 : widget.sources.indexOf(previous);
    _index = retained < 0 ? 0 : retained;
    final target = _index, request = ++_revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && request == _revision && _pages.hasClients) {
        _pages.jumpToPage(target);
      }
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        '${widget.sources.isEmpty ? 0 : _index + 1} / ${widget.sources.length}',
      ),
      actions: [
        IconButton(
          tooltip: '保存图片',
          onPressed: widget.sources.isEmpty
              ? null
              : () => widget.onSave(widget.sources[_index]),
          icon: const Icon(Icons.download_outlined),
        ),
      ],
    ),
    body: widget.sources.isEmpty
        ? const StatePanel(message: '暂无图片')
        : PageView.builder(
            controller: _pages,
            itemCount: widget.sources.length,
            onPageChanged: (value) => setState(() => _index = value),
            itemBuilder: (_, index) => InteractiveViewer(
              minScale: .8,
              maxScale: 4,
              child: Center(
                child: MediaImage(
                  source: widget.sources[index],
                  cache: widget.images,
                  fit: BoxFit.contain,
                  decodeWidth: 1600,
                  priority: index == _index
                      ? ImageLoadPriority.foreground
                      : ImageLoadPriority.background,
                ),
              ),
            ),
          ),
  );
}
