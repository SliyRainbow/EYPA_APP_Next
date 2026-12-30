import 'package:flutter/material.dart';
import '../../domain/models/resource.dart';
import '../app_theme.dart';

/// Material 3 zero-saveLayer breathing skeleton coordinator.
///
/// Avoids [ShaderMask] offscreen render-target allocation so route transitions
/// and high-refresh-rate scrolling remain locked at 120fps on OLED devices.
class ShimmerSweep extends StatefulWidget {
  const ShimmerSweep({super.key, required this.child});

  final Widget child;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShimmerScope>()?.animation;

  @override
  State<ShimmerSweep> createState() => _ShimmerSweepState();
}

class _ShimmerSweepState extends State<ShimmerSweep>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _pulse;

  void _ensureController() {
    if (_controller != null) return;
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _controller = controller;
    _pulse = CurvedAnimation(parent: controller, curve: Curves.easeInOut);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _controller?.stop();
    } else {
      _ensureController();
      if (!_controller!.isAnimating) {
        _controller!.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pulse = _pulse;
    if (MediaQuery.disableAnimationsOf(context) || pulse == null) {
      return widget.child;
    }
    return _ShimmerScope(animation: pulse, child: widget.child);
  }
}

class _ShimmerScope extends InheritedWidget {
  const _ShimmerScope({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_ShimmerScope oldWidget) =>
      oldWidget.animation != animation;
}

class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHigh;
    final highlight = scheme.surfaceContainerHighest;
    final pulse = ShimmerSweep.maybeOf(context);
    if (pulse == null) {
      return SizedBox(
        width: width,
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      );
    }
    return AnimatedBuilder(
      animation: pulse,
      builder: (context, _) => SizedBox(
        width: width,
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color.lerp(base, highlight, pulse.value) ?? base,
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      ),
    );
  }
}

/// Isomorphic category-aware waterfall skeleton matching [ResourceCard]'s 5
/// bespoke card silhouettes (`Video`, `Music`, `Gallery`, `Game`, `Literature`),
/// and neutral staggered presets (`mixedSkeletonLayout.ts`) when `kind` is null.
class ResourceCardSkeleton extends StatelessWidget {
  const ResourceCardSkeleton({
    super.key,
    this.index = 0,
    this.kind,
    this.showReason = false,
  });

  final int index;
  final ResourceKind? kind;
  final bool showReason;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, outerConstraints) {
          final cardWidth = outerConstraints.maxWidth.isFinite
              ? outerConstraints.maxWidth
              : 180.0;
          final content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showReason)
                Padding(
                  padding: const EdgeInsets.fromLTRB(3, 0, 3, 5),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SkeletonBlock(
                      width: index.isEven ? 112 : 96,
                      height: 11,
                      radius: 999,
                    ),
                  ),
                ),
              switch (kind) {
                ResourceKind.music => _buildMusicSkeleton(scheme, cardWidth),
                ResourceKind.gallery => _buildGallerySkeleton(
                  scheme,
                  cardWidth,
                ),
                ResourceKind.game => _buildGameSkeleton(scheme),
                ResourceKind.article => _buildLiteratureSkeleton(scheme),
                ResourceKind.video => _buildVideoOrNeutralSkeleton(
                  scheme,
                  hasSummary: index.isOdd,
                  aspectRatio: 16 / 9,
                ),
                null => _buildVideoOrNeutralSkeleton(
                  scheme,
                  hasSummary: index % 3 == 1,
                  aspectRatio: index.isEven ? 16 / 9 : 16 / 10,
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
    );
  }

  Widget _buildSurface(ColorScheme scheme, Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      boxShadow: AppTheme.cardShadowOf(scheme),
    ),
    child: Material(
      color: AppTheme.cardColorOf(scheme),
      shape: AppTheme.cardShapeOf(scheme, radius: 14),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );

  Widget _buildFooterSkeleton() => const Row(
    children: [
      SkeletonBlock(width: 18, height: 18, radius: 999),
      SizedBox(width: 6),
      SkeletonBlock(width: 60, height: 11, radius: 5),
      Spacer(),
      SkeletonBlock(width: 28, height: 11, radius: 5),
    ],
  );

  Widget _buildVideoOrNeutralSkeleton(
    ColorScheme scheme, {
    required bool hasSummary,
    required double aspectRatio,
  }) => _buildSurface(
    scheme,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: aspectRatio,
          child: const SkeletonBlock(
            width: double.infinity,
            height: double.infinity,
            radius: 0,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SkeletonBlock(
                width: double.infinity,
                height: 14,
                radius: 5,
              ),
              if (hasSummary) ...[
                const SizedBox(height: 6),
                const FractionallySizedBox(
                  widthFactor: 0.78,
                  child: SkeletonBlock(height: 11, radius: 4),
                ),
              ],
              const SizedBox(height: 7),
              const Row(
                children: [
                  SkeletonBlock(width: 44, height: 16, radius: 999),
                  SizedBox(width: 5),
                  SkeletonBlock(width: 38, height: 16, radius: 999),
                ],
              ),
              const SizedBox(height: 9),
              _buildFooterSkeleton(),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildMusicSkeleton(ColorScheme scheme, double cardWidth) =>
      _buildSurface(
        scheme,
        Padding(
          padding: const EdgeInsets.all(8.5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: FractionallySizedBox(
                  widthFactor: 0.84,
                  child: SkeletonBlock(height: 4.5, radius: 5),
                ),
              ),
              const SizedBox(height: 1),
              const AspectRatio(
                aspectRatio: 1.0,
                child: SkeletonBlock(
                  width: double.infinity,
                  height: double.infinity,
                  radius: 12,
                ),
              ),
              const SizedBox(height: 8.5),
              const SkeletonBlock(
                width: double.infinity,
                height: 14,
                radius: 5,
              ),
              const SizedBox(height: 5),
              const SkeletonBlock(width: 92, height: 11, radius: 4),
              const SizedBox(height: 9),
              _buildFooterSkeleton(),
            ],
          ),
        ),
      );

  Widget _buildGallerySkeleton(ColorScheme scheme, double cardWidth) {
    final ratio = index.isEven ? 4 / 5 : 1.0;
    return _buildSurface(
      scheme,
      SizedBox(
        width: cardWidth,
        height: (cardWidth / ratio).clamp(150.0, 290.0),
        child: const Stack(
          fit: StackFit.expand,
          children: [
            SkeletonBlock(
              width: double.infinity,
              height: double.infinity,
              radius: 0,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGameSkeleton(ColorScheme scheme) => _buildSurface(
    scheme,
    Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 2 / 1,
                  child: SkeletonBlock(
                    width: double.infinity,
                    height: double.infinity,
                    radius: 0,
                  ),
                ),
                SizedBox(height: 1),
                SkeletonBlock(width: double.infinity, height: 22, radius: 0),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const SkeletonBlock(width: double.infinity, height: 14, radius: 5),
          const SizedBox(height: 6),
          const FractionallySizedBox(
            widthFactor: 0.72,
            child: SkeletonBlock(height: 11, radius: 4),
          ),
          const SizedBox(height: 9),
          _buildFooterSkeleton(),
        ],
      ),
    ),
  );

  Widget _buildLiteratureSkeleton(ColorScheme scheme) => _buildSurface(
    scheme,
    Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBlock(width: 86, height: 11, radius: 4),
          const SizedBox(height: 6),
          const SkeletonBlock(width: double.infinity, height: 14, radius: 5),
          const SizedBox(height: 5),
          const FractionallySizedBox(
            widthFactor: 0.76,
            child: SkeletonBlock(height: 14, radius: 5),
          ),
          if (index.isEven) ...[
            const SizedBox(height: 8),
            const AspectRatio(
              aspectRatio: 16 / 10,
              child: SkeletonBlock(
                width: double.infinity,
                height: double.infinity,
                radius: 9,
              ),
            ),
          ],
          const SizedBox(height: 7),
          const SkeletonBlock(width: double.infinity, height: 11, radius: 4),
          const SizedBox(height: 5),
          const FractionallySizedBox(
            widthFactor: 0.68,
            child: SkeletonBlock(height: 11, radius: 4),
          ),
          const SizedBox(height: 9),
          _buildFooterSkeleton(),
        ],
      ),
    ),
  );
}

class ForumPostSkeleton extends StatelessWidget {
  const ForumPostSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.cardShadowOf(scheme),
        ),
        child: Material(
          color: AppTheme.cardColorOf(scheme),
          shape: AppTheme.cardShapeOf(scheme, radius: 16),
          clipBehavior: Clip.antiAlias,
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SkeletonBlock(width: 34, height: 34, radius: 999),
                    SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBlock(width: 92, height: 12.5, radius: 5),
                        SizedBox(height: 5),
                        SkeletonBlock(width: 58, height: 10, radius: 4),
                      ],
                    ),
                    Spacer(),
                    SkeletonBlock(width: 56, height: 20, radius: 999),
                  ],
                ),
                SizedBox(height: 12),
                SkeletonBlock(width: double.infinity, height: 16, radius: 5),
                SizedBox(height: 8),
                SkeletonBlock(width: double.infinity, height: 12.5, radius: 5),
                SizedBox(height: 5),
                FractionallySizedBox(
                  widthFactor: 0.72,
                  child: SkeletonBlock(height: 12.5, radius: 5),
                ),
                SizedBox(height: 13),
                Row(
                  children: [
                    SkeletonBlock(width: 64, height: 18, radius: 6),
                    Spacer(),
                    SkeletonBlock(width: 36, height: 12, radius: 5),
                    SizedBox(width: 12),
                    SkeletonBlock(width: 36, height: 12, radius: 5),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _buildSkeletonCardSurface(
  ColorScheme scheme, {
  double radius = 16,
  required Widget child,
}) => DecoratedBox(
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    boxShadow: AppTheme.cardShadowOf(scheme),
  ),
  child: Material(
    color: AppTheme.cardColorOf(scheme),
    shape: AppTheme.cardShapeOf(scheme, radius: radius),
    clipBehavior: Clip.antiAlias,
    child: child,
  ),
);

/// Reusable avatar + text list row skeleton for messages, comments, search
/// results, relations, suggested creators, licenses, and [PagedList] defaults.
class AvatarRowSkeleton extends StatelessWidget {
  const AvatarRowSkeleton({
    super.key,
    this.card = true,
    this.avatarSize = 40,
    this.avatarRadius = 999,
    this.lines = 2,
    this.showTrailingPill = false,
    this.trailingWidth = 56,
    this.trailingHeight = 20,
    this.radius = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  });

  final bool card;
  final double avatarSize;
  final double avatarRadius;
  final int lines;
  final bool showTrailingPill;
  final double trailingWidth;
  final double trailingHeight;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: lines >= 3
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          SkeletonBlock(
            width: avatarSize,
            height: avatarSize,
            radius: avatarRadius,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const FractionallySizedBox(
                  widthFactor: 0.52,
                  child: SkeletonBlock(height: 14, radius: 5),
                ),
                if (lines >= 2) ...[
                  const SizedBox(height: 7),
                  const FractionallySizedBox(
                    widthFactor: 0.86,
                    child: SkeletonBlock(height: 11.5, radius: 4),
                  ),
                ],
                if (lines >= 3) ...[
                  const SizedBox(height: 6),
                  const FractionallySizedBox(
                    widthFactor: 0.64,
                    child: SkeletonBlock(height: 11.5, radius: 4),
                  ),
                ],
              ],
            ),
          ),
          if (showTrailingPill) ...[
            const SizedBox(width: 12),
            SkeletonBlock(
              width: trailingWidth,
              height: trailingHeight,
              radius: 999,
            ),
          ],
        ],
      ),
    );
    return RepaintBoundary(
      child: card
          ? _buildSkeletonCardSurface(scheme, radius: radius, child: row)
          : row,
    );
  }
}

/// Reusable horizontal commerce product / cart / decoration card skeleton.
class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({
    super.key,
    this.showLeadingCheckbox = false,
    this.showTrailingPill = false,
    this.thumbnailSize = 64,
    this.radius = 16,
  });

  final bool showLeadingCheckbox;
  final bool showTrailingPill;
  final double thumbnailSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: _buildSkeletonCardSurface(
        scheme,
        radius: radius,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              if (showLeadingCheckbox) ...[
                const SkeletonBlock(width: 20, height: 20, radius: 5),
                const SizedBox(width: 12),
              ],
              SkeletonBlock(
                width: thumbnailSize,
                height: thumbnailSize,
                radius: 12,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FractionallySizedBox(
                      widthFactor: 0.82,
                      child: SkeletonBlock(height: 14, radius: 5),
                    ),
                    SizedBox(height: 6),
                    FractionallySizedBox(
                      widthFactor: 0.56,
                      child: SkeletonBlock(height: 11.5, radius: 4),
                    ),
                    SizedBox(height: 8),
                    SkeletonBlock(width: 76, height: 13, radius: 5),
                  ],
                ),
              ),
              if (showTrailingPill) ...[
                const SizedBox(width: 12),
                const SkeletonBlock(width: 68, height: 32, radius: 999),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable order, after-sale, address, or moderation record card skeleton.
class OrderCardSkeleton extends StatelessWidget {
  const OrderCardSkeleton({
    super.key,
    this.bodyLines = 2,
    this.showChipRow = false,
    this.radius = 16,
  });

  final int bodyLines;
  final bool showChipRow;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: _buildSkeletonCardSurface(
        scheme,
        radius: radius,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Row(
                children: [
                  SkeletonBlock(width: 116, height: 14, radius: 5),
                  Spacer(),
                  SkeletonBlock(width: 64, height: 22, radius: 999),
                ],
              ),
              if (showChipRow) ...[
                const SizedBox(height: 10),
                const Row(
                  children: [
                    SkeletonBlock(width: 68, height: 24, radius: 8),
                    SizedBox(width: 8),
                    SkeletonBlock(width: 132, height: 12, radius: 4),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              const FractionallySizedBox(
                widthFactor: 0.9,
                child: SkeletonBlock(height: 12.5, radius: 4),
              ),
              if (bodyLines >= 2) ...[
                const SizedBox(height: 6),
                const FractionallySizedBox(
                  widthFactor: 0.68,
                  child: SkeletonBlock(height: 12, radius: 4),
                ),
              ],
              const SizedBox(height: 12),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SkeletonBlock(width: 96, height: 11, radius: 4),
                  SkeletonBlock(width: 84, height: 14, radius: 5),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable detail card section skeleton for order detail, after-sale detail,
/// checkout, account security summary, and access pass plans.
class DetailSectionSkeleton extends StatelessWidget {
  const DetailSectionSkeleton({
    super.key,
    this.lineCount = 3,
    this.showDivider = false,
    this.radius = 18,
  });

  final int lineCount;
  final bool showDivider;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: _buildSkeletonCardSurface(
        scheme,
        radius: radius,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Row(
                children: [
                  SkeletonBlock(width: 132, height: 17, radius: 6),
                  Spacer(),
                  SkeletonBlock(width: 56, height: 14, radius: 5),
                ],
              ),
              if (showDivider) ...[
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ],
              for (var i = 0; i < lineCount; i++) ...[
                SizedBox(height: i == 0 ? 12 : 8),
                FractionallySizedBox(
                  widthFactor: i == lineCount - 1 ? 0.62 : 0.92,
                  child: const SkeletonBlock(height: 12.5, radius: 4),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Single chat bubble placeholder aligned left (peer) or right (self).
class ChatBubbleSkeleton extends StatelessWidget {
  const ChatBubbleSkeleton({
    super.key,
    required this.isMe,
    this.widthFactor = 0.64,
    this.lines = 2,
  });

  final bool isMe;
  final double widthFactor;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: widthFactor,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isMe
                  ? scheme.primaryContainer.withValues(alpha: 0.45)
                  : AppTheme.cardColorOf(scheme),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isMe ? 18 : 6),
                bottomRight: Radius.circular(isMe ? 6 : 18),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SkeletonBlock(
                    width: double.infinity,
                    height: 13,
                    radius: 5,
                  ),
                  if (lines >= 2) ...[
                    const SizedBox(height: 6),
                    const FractionallySizedBox(
                      widthFactor: 0.74,
                      child: SkeletonBlock(height: 13, radius: 5),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const SkeletonBlock(width: 56, height: 10, radius: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Non-scrollable reversed chat thread skeleton for initial empty thread load.
class ChatThreadSkeleton extends StatelessWidget {
  const ChatThreadSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ShimmerSweep(
    child: ListView(
      reverse: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: const [
        ChatBubbleSkeleton(isMe: true, widthFactor: 0.56, lines: 1),
        SizedBox(height: 12),
        ChatBubbleSkeleton(isMe: false, widthFactor: 0.72, lines: 2),
        SizedBox(height: 12),
        ChatBubbleSkeleton(isMe: true, widthFactor: 0.66, lines: 2),
        SizedBox(height: 12),
        ChatBubbleSkeleton(isMe: false, widthFactor: 0.52, lines: 1),
        SizedBox(height: 12),
        ChatBubbleSkeleton(isMe: false, widthFactor: 0.68, lines: 2),
      ],
    ),
  );
}

/// Reusable grouped settings rows skeleton for security, privacy, and feed
/// preference screens.
class SettingsGroupSkeleton extends StatelessWidget {
  const SettingsGroupSkeleton({
    super.key,
    this.rowCount = 3,
    this.showHeader = true,
    this.radius = 18,
  });

  final int rowCount;
  final bool showHeader;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showHeader) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: SkeletonBlock(width: 112, height: 15, radius: 5),
            ),
          ],
          _buildSkeletonCardSurface(
            scheme,
            radius: radius,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < rowCount; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: scheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 15,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FractionallySizedBox(
                                widthFactor: i.isEven ? 0.54 : 0.44,
                                child: const SkeletonBlock(
                                  height: 13.5,
                                  radius: 5,
                                ),
                              ),
                              const SizedBox(height: 6),
                              FractionallySizedBox(
                                widthFactor: i.isEven ? 0.78 : 0.66,
                                child: const SkeletonBlock(
                                  height: 10.5,
                                  radius: 4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const SkeletonBlock(width: 38, height: 22, radius: 999),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
