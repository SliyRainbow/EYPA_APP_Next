import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/resource.dart';

/// Mainstream horizontal media recommendation list (aligned with Bilibili /
/// PiliPlus / YouTube Mobile detail feeds):
/// - `142 × 84` rounded thumbnail with crisp hairline outline, missing-cover
///   editorial/gradient fallback, and bottom-right duration / spec pill;
/// - Right column top-to-bottom aligned with the thumbnail (`minHeight: 84`),
///   featuring a 2-line `14sp` title, mini creator avatar + `同作者` / cross-kind
///   context badge, and single-line tabular metrics (`播放/收听/浏览 · 点赞 · 评论`).
class RelatedResourceList extends StatelessWidget {
  const RelatedResourceList({
    super.key,
    required this.items,
    required this.images,
    required this.onOpen,
    this.currentAuthorId,
    this.currentKind,
  });

  final List<Resource> items;
  final MediaImageCache images;
  final ValueChanged<Resource> onOpen;
  final int? currentAuthorId;
  final ResourceKind? currentKind;

  static const double _thumbWidth = 142;
  static const double _thumbHeight = 84;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final decodeWidth = (_thumbWidth * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(284, 680);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 0.7,
              color: scheme.outlineVariant.withValues(alpha: 0.30),
            ),
          _RelatedResourceTile(
            resource: items[i],
            images: images,
            decodeWidth: decodeWidth,
            sameAuthor:
                currentAuthorId != null &&
                currentAuthorId! > 0 &&
                items[i].authorId == currentAuthorId,
            crossKind: currentKind != null && items[i].kind != currentKind,
            onTap: () => onOpen(items[i]),
          ),
        ],
      ],
    );
  }
}

class RelatedResourceSkeletonList extends StatelessWidget {
  const RelatedResourceSkeletonList({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) => ShimmerSweep(
    child: Column(
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkeletonBlock(width: 142, height: 84, radius: 10),
                const SizedBox(width: 12),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 84),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBlock(height: 14),
                            SizedBox(height: 7),
                            SkeletonBlock(width: 150, height: 14),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBlock(width: 96, height: 12),
                            SizedBox(height: 6),
                            SkeletonBlock(width: 120, height: 11),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _RelatedResourceTile extends StatelessWidget {
  const _RelatedResourceTile({
    required this.resource,
    required this.images,
    required this.decodeWidth,
    required this.sameAuthor,
    required this.crossKind,
    required this.onTap,
  });

  final Resource resource;
  final MediaImageCache images;
  final int decodeWidth;
  final bool sameAuthor;
  final bool crossKind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final authorName = resource.author.trim().isEmpty
        ? 'EYPA 社区'
        : resource.author.trim();
    final shortDate = _shortDate(resource.date);

    return Semantics(
      button: true,
      label: resource.title,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10.5, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildThumbnail(scheme),
              const SizedBox(width: 12),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: RelatedResourceList._thumbHeight,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        resource.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.32,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              UserAvatar(
                                source: resource.avatar,
                                images: images,
                                size: 16,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    height: 1.2,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              if (sameAuthor) ...[
                                const SizedBox(width: 6),
                                _buildContextBadge(
                                  label: '同作者',
                                  background: scheme.primaryContainer
                                      .withValues(alpha: 0.72),
                                  foreground: scheme.onPrimaryContainer,
                                ),
                              ] else if (crossKind) ...[
                                const SizedBox(width: 6),
                                _buildContextBadge(
                                  label: resource.kind.label,
                                  background: scheme.surfaceContainerHighest,
                                  foreground: scheme.onSurfaceVariant,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4.5),
                          DefaultTextStyle(
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: 0.78,
                              ),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _viewsIcon(resource.kind),
                                  size: 13.5,
                                  color: scheme.onSurfaceVariant.withValues(
                                    alpha: 0.74,
                                  ),
                                ),
                                const SizedBox(width: 2.5),
                                Flexible(
                                  child: Text(
                                    _compactNumber(resource.views),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (resource.likes > 0) ...[
                                  const SizedBox(width: 11),
                                  Icon(
                                    Icons.thumb_up_alt_outlined,
                                    size: 12,
                                    color: scheme.onSurfaceVariant.withValues(
                                      alpha: 0.74,
                                    ),
                                  ),
                                  const SizedBox(width: 2.5),
                                  Text(_compactNumber(resource.likes)),
                                ],
                                if (resource.comments > 0) ...[
                                  const SizedBox(width: 11),
                                  Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 11.5,
                                    color: scheme.onSurfaceVariant.withValues(
                                      alpha: 0.74,
                                    ),
                                  ),
                                  const SizedBox(width: 2.5),
                                  Text(_compactNumber(resource.comments)),
                                ] else if (resource.likes == 0 &&
                                    shortDate.isNotEmpty) ...[
                                  Flexible(
                                    child: Text(
                                      ' · $shortDate',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThumbnail(ColorScheme scheme) {
    final hasCover = resource.cover.trim().isNotEmpty;
    return Container(
      width: RelatedResourceList._thumbWidth,
      height: RelatedResourceList._thumbHeight,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.24),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasCover)
            MediaImage(
              source: resource.cover,
              cache: images,
              decodeWidth: decodeWidth,
            )
          else if (resource.kind == ResourceKind.article)
            _buildCompactBookCover(scheme)
          else
            _buildCompactFallback(scheme),
          Positioned(right: 5.5, bottom: 5, child: _buildSpecPill()),
        ],
      ),
    );
  }

  Widget _buildCompactFallback(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final icon = switch (resource.kind) {
      ResourceKind.video => Icons.play_circle_outline_rounded,
      ResourceKind.music => Icons.album_outlined,
      ResourceKind.gallery => Icons.photo_library_outlined,
      ResourceKind.game => Icons.sports_esports_outlined,
      ResourceKind.article => Icons.auto_stories_outlined,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [scheme.surfaceContainerHigh, scheme.surfaceContainerHighest]
              : [
                  scheme.primaryContainer.withValues(alpha: 0.48),
                  scheme.secondaryContainer.withValues(alpha: 0.62),
                ],
        ),
      ),
      child: Center(
        child: Icon(
          icon,
          size: 26,
          color: isDark
              ? scheme.primary.withValues(alpha: 0.72)
              : scheme.onPrimaryContainer.withValues(alpha: 0.65),
        ),
      ),
    );
  }

  Widget _buildCompactBookCover(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF282334), const Color(0xFF1F1C28)]
              : [
                  scheme.primaryContainer.withValues(alpha: 0.55),
                  scheme.secondaryContainer.withValues(alpha: 0.72),
                ],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 4,
            color: scheme.primary.withValues(alpha: isDark ? 0.55 : 0.4),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 8, 9, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.menu_book_rounded,
                    size: 15,
                    color: isDark
                        ? scheme.primary
                        : scheme.onPrimaryContainer.withValues(alpha: 0.85),
                  ),
                  const SizedBox(height: 3),
                  Flexible(
                    child: Text(
                      resource.excerpt.isNotEmpty ? resource.excerpt : '文学作品',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        color: isDark
                            ? scheme.onSurface.withValues(alpha: 0.86)
                            : scheme.onPrimaryContainer.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpecPill() {
    switch (resource.kind) {
      case ResourceKind.video:
        final dur = _formatDuration(resource.durationMs);
        return _mediaPill(label: dur ?? '视频');
      case ResourceKind.music:
        final dur = _formatDuration(
          resource.durationMs ?? resource.music?.durationMs,
        );
        return _mediaPill(icon: Icons.music_note_rounded, label: dur ?? '音乐');
      case ResourceKind.gallery:
        return _mediaPill(
          icon: Icons.photo_library_outlined,
          label: resource.imageCount > 0 ? '${resource.imageCount}P' : '图集',
        );
      case ResourceKind.game:
        final engine = resource.game?.engine ?? '';
        return _mediaPill(
          icon: Icons.sports_esports_outlined,
          label: engine.isNotEmpty ? engine : '游戏',
        );
      case ResourceKind.article:
        final words = resource.wordCount ?? resource.literature?.wordCount;
        if (words != null && words > 0) {
          return _mediaPill(
            icon: Icons.menu_book_outlined,
            label: '${_compactNumber(words)}字',
          );
        }
        return _mediaPill(icon: Icons.menu_book_outlined, label: '文学');
    }
  }

  static Widget _mediaPill({IconData? icon, required String label}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xB3100E14),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 10.5, color: Colors.white),
              const SizedBox(width: 2.5),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 64),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );

  static Widget _buildContextBadge({
    required String label,
    required Color background,
    required Color foreground,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(4.5),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 10,
        height: 1.15,
        fontWeight: FontWeight.w700,
        color: foreground,
      ),
    ),
  );

  static IconData _viewsIcon(ResourceKind kind) => switch (kind) {
    ResourceKind.video => Icons.play_arrow_rounded,
    ResourceKind.music => Icons.headphones_rounded,
    _ => Icons.visibility_outlined,
  };

  static String _shortDate(String value) =>
      RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(value)?.group(0) ?? '';

  static String? _formatDuration(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return null;
    final totalSeconds = (durationMs / 1000).round();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    String two(int n) => '$n'.padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  static String _compactNumber(int value) =>
      value < 10000 ? '$value' : '${(value / 10000).toStringAsFixed(1)}万';
}
