import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/resource.dart';

/// Bespoke multi-format content card family aligned with `next.eqmemory.cn`
/// and idiomatic Flutter Material 3 design:
/// - **Video (`ResourceKind.video`)**: Full-bleed `16:9` top frame + duration
///   badge + title + optional summary/tags + creator/stats footer.
/// - **Music (`ResourceKind.music`)**: OuterTune / Spotube-inspired symmetric
///   `1:1` rounded album artwork with a subtle stacked-album tonal top lip,
///   waveform duration pill, and Material 3 `primaryContainer` squircle play
///   badge (horizontal ambient capsule on wide columns).
/// - **Gallery (`ResourceKind.gallery`)**: Chromeless 100% full-bleed poster
///   preserving natural artwork aspect ratio + multi-stop bottom gradient
///   overlay with crisp white typography.
/// - **Game (`ResourceKind.game`)**: Inset `2:1` widescreen banner fused with
///   a bottom Material 3 tonal spec bar (`左平台图标 · 右游戏引擎`) + title +
///   summary/tags + creator/stats footer.
/// - **Literature (`ResourceKind.article`)**: ReadYou / Material 3-inspired
///   pure flat editorial reading card — reading eyebrow + bold headline title +
///   optional flat rounded `16:10` inline illustration + comfortable synopsis.
class ResourceCard extends StatelessWidget {
  const ResourceCard({
    super.key,
    required this.resource,
    required this.images,
    required this.onTap,
    this.decodeWidth = 640,
    this.coverPriority = ImageLoadPriority.normal,
    this.avatarPriority = ImageLoadPriority.background,
    this.showReasonSlot = false,
    this.allowReason = true,
    this.onFeedbackMenu,
    this.feedbackMenuTooltip = '不感兴趣',
  });

  final Resource resource;
  final MediaImageCache images;
  final VoidCallback onTap;
  final int decodeWidth;
  final ImageLoadPriority coverPriority;
  final ImageLoadPriority avatarPriority;
  final bool showReasonSlot;
  final bool allowReason;
  final VoidCallback? onFeedbackMenu;
  final String feedbackMenuTooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reason = allowReason ? (resource.recommendReason?.trim() ?? '') : '';

    return RepaintBoundary(
      child: Semantics(
        button: true,
        label: resource.title,
        onTap: onTap,
        excludeSemantics: onFeedbackMenu == null,
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final cardWidth = outerConstraints.maxWidth.isFinite
                ? outerConstraints.maxWidth
                : 180.0;
            final content = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (reason.isNotEmpty || onFeedbackMenu != null)
                  _buildExternalReasonHeader(scheme, reason),
                switch (resource.kind) {
                  ResourceKind.video => _buildVideoCard(
                    context,
                    scheme,
                    cardWidth,
                  ),
                  ResourceKind.music => _buildMusicCard(
                    context,
                    scheme,
                    cardWidth,
                  ),
                  ResourceKind.gallery => _buildGalleryPosterCard(
                    context,
                    scheme,
                    cardWidth,
                  ),
                  ResourceKind.game => _buildGameCard(
                    context,
                    scheme,
                    cardWidth,
                  ),
                  ResourceKind.article => _buildLiteratureBookCard(
                    context,
                    scheme,
                    cardWidth,
                  ),
                },
              ],
            );

            if (!outerConstraints.hasBoundedHeight) {
              return content;
            }
            return SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: content,
            );
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. VideoCard (16:9 full-bleed top frame)
  // ---------------------------------------------------------------------------
  Widget _buildVideoCard(
    BuildContext context,
    ColorScheme scheme,
    double cardWidth,
  ) {
    final theme = Theme.of(context);
    final durationLabel = formatDurationMs(resource.durationMs);
    final summary = resource.excerpt.trim();
    final hasCover = resource.cover.trim().isNotEmpty;

    return _buildStandardSurface(
      scheme: scheme,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: scheme.surfaceContainerHigh,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasCover)
                    MediaImage(
                      source: resource.cover,
                      cache: images,
                      decodeWidth: decodeWidth,
                      priority: coverPriority,
                    )
                  else
                    _buildNeutralCoverPlaceholder(
                      scheme,
                      Icons.movie_creation_outlined,
                    ),
                  if (durationLabel != null)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: _buildDarkCornerBadge(label: durationLabel),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  resource.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13.8,
                    height: 1.34,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _buildSummaryText(scheme, summary, maxLines: 2),
                ],
                if (resource.tags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _buildTagRow(scheme, cardWidth),
                ],
                const SizedBox(height: 8),
                _buildAuthorStatsFooter(scheme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. MusicCard (OuterTune / Spotube M3 1:1 album + tonal stack lip + squircle play)
  // ---------------------------------------------------------------------------
  Widget _buildMusicCard(
    BuildContext context,
    ColorScheme scheme,
    double cardWidth,
  ) {
    final theme = Theme.of(context);
    final isWide = cardWidth >= 252;
    final durationLabel = formatDurationMs(
      resource.durationMs ?? resource.music?.durationMs,
    );
    final artist = (resource.music?.albumArtist ?? '').trim();
    final album = (resource.music?.albumTitle ?? '').trim();
    final musicSubtitle = [
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty && album != resource.title.trim() && album != artist)
        album,
    ].join(' · ');
    final summary = resource.excerpt.trim();

    return _buildStandardSurface(
      scheme: scheme,
      child: Padding(
        padding: const EdgeInsets.all(8.5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isWide)
              _buildWideMusicCapsule(
                theme: theme,
                scheme: scheme,
                durationLabel: durationLabel,
                musicSubtitle: musicSubtitle,
              )
            else ...[
              _buildSquareAlbumStage(
                scheme: scheme,
                durationLabel: durationLabel,
              ),
              const SizedBox(height: 8.5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  resource.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13.8,
                    height: 1.32,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (musicSubtitle.isNotEmpty) ...[
                const SizedBox(height: 3.5),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Row(
                    children: [
                      Icon(
                        Icons.graphic_eq_rounded,
                        size: 13,
                        color: scheme.primary.withValues(alpha: 0.86),
                      ),
                      const SizedBox(width: 3.5),
                      Expanded(
                        child: Text(
                          musicSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary.withValues(alpha: 0.90),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (summary.isNotEmpty) ...[
                const SizedBox(height: 3.5),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _buildSummaryText(scheme, summary, maxLines: 1),
                ),
              ],
            ],
            if (isWide && summary.isNotEmpty) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _buildSummaryText(scheme, summary, maxLines: 2),
              ),
            ],
            if (resource.tags.isNotEmpty) ...[
              const SizedBox(height: 6.5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _buildTagRow(scheme, cardWidth - 17),
              ),
            ],
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _buildAuthorStatsFooter(scheme),
            ),
          ],
        ),
      ),
    );
  }

  /// Symmetric Material 3 `1:1` rounded album cover with subtle stacked-album
  /// top lip, bottom-left waveform duration pill, and bottom-right M3 squircle
  /// play badge (OuterTune / Spotube / Material You style).
  Widget _buildSquareAlbumStage({
    required ColorScheme scheme,
    required String? durationLabel,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final hasCover = resource.cover.trim().isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FractionallySizedBox(
          widthFactor: 0.84,
          child: Container(
            height: 4.5,
            decoration: BoxDecoration(
              color: isDark
                  ? scheme.primary.withValues(alpha: 0.24)
                  : scheme.primaryContainer.withValues(alpha: 0.85),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(6),
              ),
            ),
          ),
        ),
        AspectRatio(
          aspectRatio: 1.0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.24),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasCover)
                    MediaImage(
                      source: resource.cover,
                      cache: images,
                      decodeWidth: decodeWidth,
                      priority: coverPriority,
                    )
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? [
                                  const Color(0xFF2B233D),
                                  const Color(0xFF1B1726),
                                ]
                              : [
                                  scheme.primaryContainer.withValues(
                                    alpha: 0.60,
                                  ),
                                  scheme.secondaryContainer.withValues(
                                    alpha: 0.78,
                                  ),
                                ],
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.music_note_rounded,
                          size: 34,
                          color: isDark
                              ? scheme.primary.withValues(alpha: 0.82)
                              : scheme.onPrimaryContainer.withValues(
                                  alpha: 0.70,
                                ),
                        ),
                      ),
                    ),
                  if (durationLabel != null)
                    Positioned(
                      left: 7,
                      bottom: 7,
                      child: _buildDarkCornerBadge(
                        icon: Icons.graphic_eq_rounded,
                        label: durationLabel,
                      ),
                    ),
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: _buildM3PlaySquircle(scheme, size: 30),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Wide column horizontal M3 Album Capsule (`>= 252dp`).
  Widget _buildWideMusicCapsule({
    required ThemeData theme,
    required ColorScheme scheme,
    required String? durationLabel,
    required String musicSubtitle,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final hasCover = resource.cover.trim().isNotEmpty;
    const sleeveSize = 84.0;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(
          alpha: isDark ? 0.65 : 0.55,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.22),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (hasCover)
            Positioned.fill(
              child: IgnorePointer(
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: 22,
                    sigmaY: 22,
                    tileMode: TileMode.clamp,
                  ),
                  child: Opacity(
                    opacity: isDark ? 0.18 : 0.20,
                    child: MediaImage(
                      source: resource.cover,
                      cache: images,
                      decodeWidth: 180,
                      priority: coverPriority,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                SizedBox(
                  width: sleeveSize,
                  height: sleeveSize,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.24),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (hasCover)
                            MediaImage(
                              source: resource.cover,
                              cache: images,
                              decodeWidth: decodeWidth,
                              priority: coverPriority,
                            )
                          else
                            _buildNeutralCoverPlaceholder(
                              scheme,
                              Icons.music_note_rounded,
                            ),
                          if (durationLabel != null)
                            Positioned(
                              left: 4,
                              bottom: 4,
                              child: _buildDarkCornerBadge(
                                label: durationLabel,
                              ),
                            ),
                          Positioned(
                            right: 4,
                            bottom: 4,
                            child: _buildM3PlaySquircle(scheme, size: 24),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        resource.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 13.8,
                          height: 1.32,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (musicSubtitle.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          musicSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildM3PlaySquircle(ColorScheme scheme, {required double size}) {
    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      key: const ValueKey('music-card-play-badge'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(size * 0.34),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.18),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.play_arrow_rounded,
        size: size * 0.62,
        color: scheme.onPrimaryContainer,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. GalleryCard (Chromeless full-image poster + dark scrim overlay)
  // ---------------------------------------------------------------------------
  Widget _buildGalleryPosterCard(
    BuildContext context,
    ColorScheme scheme,
    double cardWidth,
  ) {
    final hasCover = resource.cover.trim().isNotEmpty;
    final ratio = _resolveGalleryAspectRatio();
    final posterHeight = (cardWidth / ratio).clamp(150.0, 340.0);
    final summary = resource.excerpt.trim();
    final authorName = resource.author.trim().isEmpty
        ? 'EYPA 社区'
        : resource.author.trim();

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Material(
        key: const ValueKey('resource-card-surface'),
        color: scheme.surfaceContainerHigh,
        shape: AppTheme.cardShapeOf(scheme, radius: 14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: cardWidth,
            height: posterHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasCover)
                  MediaImage(
                    source: resource.cover,
                    cache: images,
                    decodeWidth: decodeWidth,
                    priority: coverPriority,
                  )
                else
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF3E2E68), Color(0xFF221B38)],
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.photo_library_outlined,
                        size: 34,
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                if (resource.imageCount > 1)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: _buildDarkCornerBadge(
                      icon: Icons.photo_library_outlined,
                      label: '${resource.imageCount}P',
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Color(0x73000000),
                          Color(0xDE000000),
                        ],
                        stops: [0.0, 0.42, 1.0],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 26, 10, 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            resource.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.8,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                          if (summary.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.80),
                                fontSize: 11.5,
                                height: 1.3,
                              ),
                            ),
                          ],
                          if (resource.tags.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final tag in resource.tags.take(2))
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6.5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.20,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      tag,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              UserAvatar(
                                source: resource.avatar,
                                images: images,
                                size: 17,
                                priority: avatarPriority,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.90),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.visibility_outlined,
                                size: 12,
                                color: Colors.white.withValues(alpha: 0.82),
                              ),
                              const SizedBox(width: 2),
                              Text(
                                formatCompactNumber(resource.views),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (resource.likes > 0) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.favorite_border_rounded,
                                  size: 12,
                                  color: Colors.white.withValues(alpha: 0.82),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  formatCompactNumber(resource.likes),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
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

  double _resolveGalleryAspectRatio() {
    final natural = resource.coverAspectRatio;
    if (natural != null && natural > 0) {
      return natural.clamp(0.68, 1.55);
    }
    return switch (resource.galleryAspectRatio) {
      '1:1' => 1.0,
      '4:5' => 4 / 5,
      '16:9' => 16 / 10,
      _ => 4 / 5,
    };
  }

  // ---------------------------------------------------------------------------
  // 4. GameCard (Inset 2:1 widescreen capsule + fused bottom MD3 tonal spec bar)
  // ---------------------------------------------------------------------------
  Widget _buildGameCard(
    BuildContext context,
    ColorScheme scheme,
    double cardWidth,
  ) {
    final theme = Theme.of(context);
    final hasCover = resource.cover.trim().isNotEmpty;
    final platforms = resource.game?.platforms ?? const [];
    final engine = (resource.game?.engine ?? '').trim();
    final hasSpec = platforms.isNotEmpty || engine.isNotEmpty;
    final summary = resource.excerpt.trim();

    return _buildStandardSurface(
      scheme: scheme,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const ValueKey('game-card-showcase'),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.25),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 2 / 1,
                    child: ColoredBox(
                      color: scheme.surfaceContainerHighest,
                      child: hasCover
                          ? MediaImage(
                              source: resource.cover,
                              cache: images,
                              decodeWidth: decodeWidth,
                              priority: coverPriority,
                            )
                          : _buildNeutralCoverPlaceholder(
                              scheme,
                              Icons.sports_esports_outlined,
                            ),
                    ),
                  ),
                  if (hasSpec)
                    Container(
                      key: const ValueKey('game-card-spec-bar'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        border: Border(
                          top: BorderSide(
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.28,
                            ),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (platforms.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (
                                  var i = 0;
                                  i < platforms.take(4).length;
                                  i++
                                ) ...[
                                  if (i > 0) const SizedBox(width: 4),
                                  Icon(
                                    _platformIcon(platforms[i]),
                                    size: 12.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ],
                            )
                          else
                            Icon(
                              Icons.sports_esports_outlined,
                              size: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              engine,
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    resource.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 13.8,
                      height: 1.32,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    _buildSummaryText(scheme, summary, maxLines: 2),
                  ],
                  if (resource.tags.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _buildTagRow(scheme, cardWidth - 16),
                  ],
                  const SizedBox(height: 8),
                  _buildAuthorStatsFooter(scheme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 5. LiteratureCard (Pure Flat M3 Editorial Reading Card — zero skeuomorphism)
  // ---------------------------------------------------------------------------
  Widget _buildLiteratureBookCard(
    BuildContext context,
    ColorScheme scheme,
    double cardWidth,
  ) {
    final theme = Theme.of(context);
    final isWide = cardWidth >= 268;
    final hasCover = resource.cover.trim().isNotEmpty;
    final words = resource.wordCount ?? resource.literature?.wordCount;
    final mins = resource.readingMinutes ?? resource.literature?.readingMinutes;
    final wordsLabel = words != null && words > 0
        ? '${formatCompactNumber(words)}字'
        : '';
    final minsLabel = mins != null && mins > 0
        ? (mins < 60
              ? '约$mins分'
              : '约${(mins / 60).toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}小时')
        : '';
    final eyebrowLabel = [
      if (wordsLabel.isNotEmpty) wordsLabel,
      if (minsLabel.isNotEmpty) minsLabel,
    ].join(' · ');
    final summary = resource.excerpt.trim();

    Widget buildEyebrow() => Row(
      children: [
        Icon(
          Icons.menu_book_outlined,
          size: 12.5,
          color: scheme.primary.withValues(alpha: 0.88),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            eyebrowLabel.isNotEmpty ? eyebrowLabel : '文学阅读',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: scheme.primary.withValues(alpha: 0.90),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );

    if (isWide) {
      return _buildStandardSurface(
        scheme: scheme,
        child: Padding(
          key: const ValueKey('literature-card-sheet'),
          padding: const EdgeInsets.all(11),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        buildEyebrow(),
                        const SizedBox(height: 5),
                        Text(
                          resource.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.2,
                            height: 1.34,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (summary.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.44,
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: 0.86,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasCover) ...[
                    const SizedBox(width: 11),
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.22),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: MediaImage(
                        source: resource.cover,
                        cache: images,
                        decodeWidth: 256,
                        priority: coverPriority,
                      ),
                    ),
                  ],
                ],
              ),
              if (resource.tags.isNotEmpty) ...[
                const SizedBox(height: 7),
                _buildTagRow(scheme, cardWidth - 22),
              ],
              const SizedBox(height: 8),
              _buildAuthorStatsFooter(scheme),
            ],
          ),
        ),
      );
    }

    return _buildStandardSurface(
      scheme: scheme,
      child: Padding(
        key: const ValueKey('literature-card-sheet'),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            buildEyebrow(),
            const SizedBox(height: 5),
            Text(
              resource.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 14,
                height: 1.34,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (hasCover) ...[
              const SizedBox(height: 7.5),
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.22),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: MediaImage(
                    source: resource.cover,
                    cache: images,
                    decodeWidth: decodeWidth,
                    priority: coverPriority,
                  ),
                ),
              ),
            ],
            if (summary.isNotEmpty) ...[
              const SizedBox(height: 6.5),
              Text(
                summary,
                maxLines: hasCover ? 2 : 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.44,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.86),
                ),
              ),
            ] else if (!hasCover) ...[
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '点击展开阅读正文',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
                  ),
                ),
              ),
            ],
            if (resource.tags.isNotEmpty) ...[
              const SizedBox(height: 7),
              _buildTagRow(scheme, cardWidth - 20),
            ],
            const SizedBox(height: 8.5),
            _buildAuthorStatsFooter(scheme),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Shared card primitives
  // ---------------------------------------------------------------------------
  Widget _buildStandardSurface({
    required ColorScheme scheme,
    required Widget child,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      boxShadow: AppTheme.cardShadowOf(scheme),
    ),
    child: Material(
      key: const ValueKey('resource-card-surface'),
      color: AppTheme.cardColorOf(scheme),
      shape: AppTheme.cardShapeOf(scheme, radius: 14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: child),
    ),
  );

  Widget _buildNeutralCoverPlaceholder(ColorScheme scheme, IconData icon) =>
      ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: Center(
          child: Icon(
            icon,
            size: 30,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.48),
          ),
        ),
      );

  Widget _buildSummaryText(
    ColorScheme scheme,
    String text, {
    int maxLines = 2,
  }) => Text(
    text,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 11.8,
      height: 1.38,
      color: scheme.onSurfaceVariant.withValues(alpha: 0.84),
    ),
  );

  Widget _buildTagRow(ColorScheme scheme, double availableWidth) {
    final unique = <String>[];
    for (final raw in resource.tags) {
      final t = raw.trim();
      if (t.isNotEmpty && !unique.contains(t)) unique.add(t);
    }
    if (unique.isEmpty) return const SizedBox.shrink();

    final int limit;
    if (availableWidth >= 240) {
      limit = 3;
    } else if (unique.length >= 2 &&
        unique[0].runes.length + unique[1].runes.length <= 9) {
      limit = 2;
    } else {
      limit = 1;
    }
    final visible = unique.take(limit).toList(growable: false);
    final remaining = unique.length - visible.length;

    return Row(
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(width: 4.5),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                visible[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
        ],
        if (remaining > 0) ...[
          const SizedBox(width: 4.5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '+$remaining',
              style: TextStyle(
                fontSize: 10.5,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: scheme.onSecondaryContainer,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAuthorStatsFooter(ColorScheme scheme) {
    final authorName = resource.author.trim().isEmpty
        ? 'EYPA 社区'
        : resource.author.trim();
    return Row(
      children: [
        UserAvatar(
          source: resource.avatar,
          images: images,
          size: 18,
          priority: avatarPriority,
        ),
        const SizedBox(width: 5.5),
        Expanded(
          child: Text(
            authorName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          Icons.visibility_outlined,
          size: 12.5,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
        ),
        const SizedBox(width: 2),
        Text(
          formatCompactNumber(resource.views),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.82),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (resource.likes > 0) ...[
          const SizedBox(width: 6),
          Icon(
            resource.isLiked
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            size: 12,
            color: resource.isLiked
                ? scheme.primary
                : scheme.onSurfaceVariant.withValues(alpha: 0.72),
          ),
          const SizedBox(width: 2),
          Text(
            formatCompactNumber(resource.likes),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.82),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFeedbackButton(ColorScheme scheme) => Tooltip(
    message: feedbackMenuTooltip,
    child: InkWell(
      key: ValueKey('resource-card-more-${resource.id}'),
      borderRadius: BorderRadius.circular(999),
      onTap: onFeedbackMenu,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Icon(
          Icons.more_horiz_rounded,
          size: 16,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
        ),
      ),
    ),
  );

  /// Quiet top recommendation caption placed outside & above the card box,
  /// aligned 1:1 with `next.eqmemory.cn`'s `ContentFeedbackCard`.
  Widget _buildExternalReasonHeader(ColorScheme scheme, String reason) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(3, 0, 3, 5),
        child: Row(
          children: [
            if (reason.isNotEmpty) ...[
              Icon(
                _reasonIcon(reason),
                size: 13.5,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  reason,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ] else
              const Spacer(),
            if (onFeedbackMenu != null) ...[
              const SizedBox(width: 4),
              _buildFeedbackButton(scheme),
            ],
          ],
        ),
      );

  static IconData _reasonIcon(String reason) {
    if (reason.contains('关注')) return Icons.how_to_reg_outlined;
    if (reason.contains('看过') || reason.contains('也在看')) {
      return Icons.people_outline_rounded;
    }
    if (reason.contains('喜欢')) return Icons.sell_outlined;
    if (reason.contains('热')) return Icons.local_fire_department_outlined;
    if (reason.contains('新')) return Icons.auto_awesome_outlined;
    return Icons.explore_outlined;
  }

  static Widget _buildDarkCornerBadge({
    IconData? icon,
    required String label,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2.5),
    decoration: BoxDecoration(
      color: const Color(0xB80F0D13),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 10.5, color: Colors.white),
          const SizedBox(width: 2.5),
        ],
        Text(
          label,
          maxLines: 1,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            height: 1.15,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  static IconData _platformIcon(GamePlatform platform) => switch (platform) {
    GamePlatform.windows => Icons.desktop_windows_outlined,
    GamePlatform.macos => Icons.laptop_mac_outlined,
    GamePlatform.linux => Icons.terminal_outlined,
    GamePlatform.android => Icons.android_outlined,
    GamePlatform.ios => Icons.phone_iphone_outlined,
    GamePlatform.web => Icons.language_outlined,
    GamePlatform.other => Icons.devices_other_outlined,
  };
}
