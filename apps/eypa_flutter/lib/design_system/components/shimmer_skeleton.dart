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
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final Animation<double> _pulse = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return _ShimmerScope(animation: _pulse, child: widget.child);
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
