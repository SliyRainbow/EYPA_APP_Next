import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../domain/models/resource.dart';
import 'retained_media_stage_pager.dart';

/// Displays mixed game showcase media (screenshots and trailer videos) in
/// position order with a main stage and horizontal thumbnail strip.
class GameShowcaseStrip extends StatelessWidget {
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

  int _imageIndexFor(int showcaseIndex) {
    var count = 0;
    for (var i = 0; i < showcaseIndex && i < items.length; i++) {
      if (items[i].isImage) count++;
    }
    return count;
  }

  int _trailerIndexFor(int showcaseIndex) {
    var count = 0;
    for (var i = 0; i < showcaseIndex && i < items.length; i++) {
      if (items[i].isVideo) count++;
    }
    return count;
  }

  int get _totalTrailers => items.where((item) => item.isVideo).length;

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
    if (fallbackPoster.isNotEmpty) {
      return MediaImage(
        source: fallbackPoster,
        cache: images,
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
    GameShowcaseMedia item, {
    required bool isActive,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (item.isImage) {
      final imageIndex = _imageIndexFor(index);
      return InkWell(
        key: ValueKey('game-showcase-stage-$index'),
        onTap: () => onOpenImage(imageIndex),
        child: MediaImage(
          key: ValueKey(item.source),
          source: item.source,
          cache: images,
          fit: BoxFit.contain,
          semanticLabel: item.label.isNotEmpty
              ? item.label
              : '截图 ${imageIndex + 1}',
          priority: isActive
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
      onTap: () => onOpenTrailer(trailerIndex),
      child: Semantics(
        button: true,
        label: '播放$label',
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildPosterBackground(
              scheme,
              priority: isActive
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
    GameShowcaseMedia item, {
    required int currentIndex,
    required ValueChanged<int> onSelectPage,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = index == currentIndex;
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
          onSelectPage(index);
          if (item.isVideo) {
            onOpenTrailer(trailerIndex);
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
                  cache: images,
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
    if (items.isEmpty) return const SizedBox.shrink();
    return RetainedMediaStagePager(
      storageKeyPrefix: 'game-showcase-position-',
      sources: items.map((e) => e.source).toList(growable: false),
      aspectRatio: aspectRatio,
      itemBuilder: (context, index, isActive) =>
          _buildStageSlide(context, index, items[index], isActive: isActive),
      footerBuilder: items.length > 1
          ? (context, currentIndex, onSelectPage) => SizedBox(
              height: 70,
              child: ListView.separated(
                key: const ValueKey('game-showcase-thumbnail-strip'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => _buildThumbnailTile(
                  context,
                  index,
                  items[index],
                  currentIndex: currentIndex,
                  onSelectPage: onSelectPage,
                ),
              ),
            )
          : null,
    );
  }
}
