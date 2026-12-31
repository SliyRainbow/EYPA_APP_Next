import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import 'authorized_image_provider.dart';

class MediaImage extends StatefulWidget {
  const MediaImage({
    super.key,
    required this.source,
    required this.cache,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.decodeWidth,
    this.priority = ImageLoadPriority.normal,
  });

  static const int defaultDecodeWidth = 960;
  static const int _minDecodeWidth = 64;
  static const int _maxDecodeWidth = 1280;
  static const int _decodeWidthBucket = 64;

  final String source;
  final MediaImageCache cache;
  final BoxFit fit;
  final String? semanticLabel;
  final int? decodeWidth;
  final ImageLoadPriority priority;

  static int _deriveDecodeWidth(double maxWidth, double devicePixelRatio) {
    if (!maxWidth.isFinite ||
        maxWidth <= 0 ||
        !devicePixelRatio.isFinite ||
        devicePixelRatio <= 0) {
      return defaultDecodeWidth;
    }
    final physicalPixels = maxWidth * devicePixelRatio;
    if (!physicalPixels.isFinite || physicalPixels <= 0) {
      return defaultDecodeWidth;
    }
    final bucketed =
        (physicalPixels / _decodeWidthBucket).ceil() * _decodeWidthBucket;
    return bucketed.clamp(_minDecodeWidth, _maxDecodeWidth);
  }

  @override
  State<MediaImage> createState() => _MediaImageState();
}

class _MediaImageState extends State<MediaImage> {
  MediaImageReference? _reference;
  late final _scrollContext = DisposableBuildContext<_MediaImageState>(this);
  int _generation = -1;
  bool _enabled = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _prepare();
    widget.cache.session.addListener(_sessionChanged);
  }

  void _prepare() {
    _reference?.release();
    _reference = null;
    _generation = widget.cache.session.generation;
    _failed = false;
    if (!_enabled ||
        widget.source.isEmpty ||
        widget.source.startsWith('asset:')) {
      return;
    }
    try {
      _reference = widget.cache.watch(widget.source, priority: widget.priority);
    } catch (_) {
      _failed = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_enabled != enabled) {
      _enabled = enabled;
      if (enabled) {
        _prepare();
      } else {
        // Release queued work while keeping an already painted frame through
        // route transitions. Identity/source changes still clear it immediately.
        _reference?.release();
      }
    }
  }

  void _sessionChanged() {
    if (_generation != widget.cache.session.generation) setState(_prepare);
  }

  @override
  void didUpdateWidget(MediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cache != widget.cache) {
      oldWidget.cache.session.removeListener(_sessionChanged);
      widget.cache.session.addListener(_sessionChanged);
    }
    if (oldWidget.cache != widget.cache || oldWidget.source != widget.source) {
      _prepare();
    } else if (oldWidget.priority != widget.priority) {
      _reference?.setPriority(widget.priority);
    }
  }

  @override
  void dispose() {
    widget.cache.session.removeListener(_sessionChanged);
    _reference?.release();
    _scrollContext.dispose();
    super.dispose();
  }

  Widget _placeholder(BuildContext context, {bool failed = false}) {
    final scheme = Theme.of(context).colorScheme;
    if (!failed) {
      return ColoredBox(color: scheme.surfaceContainerHighest);
    }
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.image_not_supported_outlined,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context, int decodeWidth) {
    if (widget.source.startsWith('asset:')) {
      return Image.asset(
        widget.source.substring(6),
        fit: widget.fit,
        semanticLabel: widget.semanticLabel,
        cacheWidth: decodeWidth,
        errorBuilder: (context, error, stack) =>
            _placeholder(context, failed: true),
      );
    }
    final reference = _reference;
    if (reference == null) return _placeholder(context, failed: _failed);
    return Image(
      key: ValueKey(reference.identity),
      image: ScrollAwareImageProvider(
        context: _scrollContext,
        imageProvider: AuthorizedImageProvider(reference, decodeWidth),
      ),
      fit: widget.fit,
      semanticLabel: widget.semanticLabel,
      gaplessPlayback: false,
      frameBuilder: (context, child, frame, synchronous) {
        if (frame == null) return _placeholder(context);
        return child;
      },
      errorBuilder: (context, error, stack) =>
          _placeholder(context, failed: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.source.startsWith('asset:') && _reference == null) {
      return _placeholder(context, failed: _failed);
    }
    final explicitDecodeWidth = widget.decodeWidth;
    if (explicitDecodeWidth != null) {
      return _buildImage(context, explicitDecodeWidth);
    }
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => _buildImage(
        context,
        MediaImage._deriveDecodeWidth(constraints.maxWidth, devicePixelRatio),
      ),
    );
  }
}
