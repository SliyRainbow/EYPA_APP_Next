import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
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
  static const double _doubleTapScale = 2.5;
  static const double _zoomThreshold = 1.01;

  late int _index = widget.sources.isEmpty
      ? 0
      : widget.initialIndex.clamp(0, widget.sources.length - 1);
  late final PageController _pages = PageController(initialPage: _index);
  final TransformationController _transform = TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _isZoomed = false;
  bool _chromeVisible = true;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > _zoomThreshold;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _resetZoom() {
    _doubleTapDetails = null;
    _isZoomed = false;
    if (_transform.value != Matrix4.identity()) {
      _transform.value = Matrix4.identity();
    }
  }

  void _handleDoubleTap(Size viewportSize) {
    if (_isZoomed || _transform.value.getMaxScaleOnAxis() > _zoomThreshold) {
      _doubleTapDetails = null;
      _transform.value = Matrix4.identity();
      return;
    }
    final focalPoint =
        _doubleTapDetails?.localPosition ??
        Offset(viewportSize.width / 2, viewportSize.height / 2);
    final minTx = viewportSize.width * (1 - _doubleTapScale);
    final minTy = viewportSize.height * (1 - _doubleTapScale);
    final tx = (-focalPoint.dx * (_doubleTapScale - 1)).clamp(minTx, 0.0);
    final ty = (-focalPoint.dy * (_doubleTapScale - 1)).clamp(minTy, 0.0);
    _transform.value = Matrix4.diagonal3Values(
      _doubleTapScale,
      _doubleTapScale,
      1.0,
    )..setTranslationRaw(tx, ty, 0.0);
  }

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
  }

  @override
  void didUpdateWidget(GalleryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.sources, widget.sources)) return;
    _resetZoom();
    if (widget.sources.isEmpty) {
      _chromeVisible = true;
    }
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
    _transform.removeListener(_onTransformChanged);
    _transform.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final darkTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Theme.of(context).colorScheme.primary,
        brightness: Brightness.dark,
      ),
    );
    return Theme(
      data: darkTheme,
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: true,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: IgnorePointer(
            ignoring: !_chromeVisible,
            child: AnimatedOpacity(
              opacity: _chromeVisible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: AppBar(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                systemOverlayStyle: SystemUiOverlayStyle.light,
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
            ),
          ),
        ),
        body: widget.sources.isEmpty
            ? const StatePanel(message: '暂无图片')
            : PageView.builder(
                controller: _pages,
                physics: _isZoomed
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: widget.sources.length,
                onPageChanged: (value) => setState(() {
                  _index = value;
                  _resetZoom();
                }),
                itemBuilder: (_, index) => LayoutBuilder(
                  builder: (context, constraints) {
                    final viewportSize = constraints.biggest;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleChrome,
                      onDoubleTapDown: (details) => _doubleTapDetails = details,
                      onDoubleTap: () => _handleDoubleTap(viewportSize),
                      child: InteractiveViewer(
                        transformationController: _transform,
                        minScale: 1.0,
                        maxScale: 4.0,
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
                    );
                  },
                ),
              ),
      ),
    );
  }
}
