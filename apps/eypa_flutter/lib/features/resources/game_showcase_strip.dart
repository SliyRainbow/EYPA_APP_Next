import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../domain/models/resource.dart';

/// Displays mixed game showcase media (screenshots and trailer videos) in
/// position order with a main stage and horizontal thumbnail strip.
class GameShowcaseStrip extends StatefulWidget {
  const GameShowcaseStrip({
    super.key,
    required this.items,
    required this.images,
    required this.onOpenImage,
    required this.onOpenTrailer,
    this.fallbackPoster = '',
    this.aspectRatio = 16 / 10,
  });

  final List<GameShowcaseMedia> items;
  final MediaImageCache images;
  final ValueChanged<int> onOpenImage;
  final ValueChanged<int> onOpenTrailer;
  final String fallbackPoster;
  final double aspectRatio;

  @override
  State<GameShowcaseStrip> createState() => _GameShowcaseStripState();
}

class _GameShowcaseStripState extends State<GameShowcaseStrip> {
  int _index = 0;
  PageController? _pages;
  int _revision = 0;

  Object get _storageId =>
      'game-showcase-position-${Object.hashAll(widget.items.map((e) => e.source))}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pages != null) return;
    final saved = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _storageId);
    if (saved is int && widget.items.isNotEmpty) {
      _index = saved.clamp(0, widget.items.length - 1);
    }
    _pages = PageController(initialPage: _index, keepPage: false);
  }

  @override
  void didUpdateWidget(GameShowcaseStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSources = oldWidget.items.map((e) => e.source).toList();
    final newSources = widget.items.map((e) => e.source).toList();
    if (listEquals(oldSources, newSources)) return;
    final previous = _index < oldSources.length ? oldSources[_index] : null;
    final retained = previous == null ? -1 : newSources.indexOf(previous);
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
    if (index < 0 || index >= widget.items.length) return;
    _onPageChanged(index);
    if (_pages?.hasClients ?? false) {
      _pages!.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  int _imageIndexFor(int showcaseIndex) {
    var count = 0;
    for (var i = 0; i < showcaseIndex && i < widget.items.length; i++) {
      if (widget.items[i].isImage) count++;
    }
    return count;
  }

  int _trailerIndexFor(int showcaseIndex) {
    var count = 0;
    for (var i = 0; i < showcaseIndex && i < widget.items.length; i++) {
      if (widget.items[i].isVideo) count++;
    }
    return count;
  }

  int get _totalTrailers => widget.items.where((item) => item.isVideo).length;

  String _trailerLabel(GameShowcaseMedia item, int trailerIndex) {
    if (item.label.isNotEmpty) return item.label;
    return _totalTrailers > 1 ? '宣传视频 ${trailerIndex + 1}' : '宣传视频';
  }

  String? _formatDuration(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return null;
    final totalSeconds = durationMs ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Widget _buildPosterBackground(
    ColorScheme scheme, {
    ImageLoadPriority priority = ImageLoadPriority.background,
  }) {
    if (widget.fallbackPoster.isNotEmpty) {
      return MediaImage(
        source: widget.fallbackPoster,
        cache: widget.images,
        fit: BoxFit.cover,
        priority: priority,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.surfaceContainerHighest, scheme.surfaceContainerLow],
        ),
      ),
    );
  }

  Widget _buildStageSlide(
    BuildContext context,
    int index,
    GameShowcaseMedia item,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (item.isImage) {
      final imageIndex = _imageIndexFor(index);
      return InkWell(
        key: ValueKey('game-showcase-stage-$index'),
        onTap: () => widget.onOpenImage(imageIndex),
        child: MediaImage(
          key: ValueKey(item.source),
          source: item.source,
          cache: widget.images,
          fit: BoxFit.contain,
          semanticLabel: item.label.isNotEmpty
              ? item.label
              : '截图 ${imageIndex + 1}',
          priority: index == _index
              ? ImageLoadPriority.foreground
              : ImageLoadPriority.background,
        ),
      );
    }

    final trailerIndex = _trailerIndexFor(index);
    final label = _trailerLabel(item, trailerIndex);
    final duration = _formatDuration(item.durationMs);
    return InkWell(
      key: ValueKey('game-showcase-stage-$index'),
      onTap: () => widget.onOpenTrailer(trailerIndex),
      child: Semantics(
        button: true,
        label: '播放$label',
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildPosterBackground(
              scheme,
              priority: index == _index
                  ? ImageLoadPriority.foreground
                  : ImageLoadPriority.background,
            ),
            ColoredBox(color: Colors.black.withValues(alpha: 0.36)),
            Center(
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.64),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: 1.5,
                  ),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 36,
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.videocam_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (duration != null)
              Positioned(
                right: 12,
                bottom: 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      duration,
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
    );
  }

  Widget _buildThumbnailTile(
    BuildContext context,
    int index,
    GameShowcaseMedia item,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = index == _index;
    final borderColor = selected
        ? scheme.primary
        : scheme.outlineVariant.withValues(alpha: 0.45);
    final trailerIndex = item.isVideo ? _trailerIndexFor(index) : -1;
    final trailerLabel = item.isVideo ? _trailerLabel(item, trailerIndex) : '';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('game-showcase-thumb-$index'),
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          _selectPage(index);
          if (item.isVideo) {
            widget.onOpenTrailer(trailerIndex);
          }
        },
        child: Container(
          width: 108,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: selected ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: item.isImage
              ? MediaImage(
                  source: item.source,
                  cache: widget.images,
                  fit: BoxFit.cover,
                  semanticLabel: item.label.isNotEmpty
                      ? item.label
                      : '截图缩略图 ${_imageIndexFor(index) + 1}',
                )
              : Semantics(
                  button: true,
                  label: '播放$trailerLabel',
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildPosterBackground(scheme),
                      ColoredBox(color: Colors.black.withValues(alpha: 0.4)),
                      Center(
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.68),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.85),
                              width: 1.2,
                            ),
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 4,
                        child: Text(
                          trailerLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            shadows: const [
                              Shadow(blurRadius: 4, color: Colors.black87),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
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
                      itemCount: widget.items.length,
                      onPageChanged: _onPageChanged,
                      itemBuilder: (context, index) =>
                          _buildStageSlide(context, index, widget.items[index]),
                    ),
                  ),
                ),
                if (widget.items.length > 1)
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
                          '${_index + 1}/${widget.items.length}',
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
          if (widget.items.length > 1)
            SizedBox(
              height: 70,
              child: ListView.separated(
                key: const ValueKey('game-showcase-thumbnail-strip'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                itemCount: widget.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) =>
                    _buildThumbnailTile(context, index, widget.items[index]),
              ),
            ),
        ],
      ),
    );
  }
}
