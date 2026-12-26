import 'package:flutter/material.dart';

/// Canonical Material 3 tonal squircle badge framing the uncropped circular
/// EYPA brand emblem (`assets/brand/eypa-logo.webp`).
class BrandEmblemBadge extends StatelessWidget {
  const BrandEmblemBadge({
    super.key,
    this.size = 46,
    this.radius = 14,
    this.semanticLabel = '马国记忆',
  });

  final double size;
  final double radius;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final inset = (size * 0.11).roundToDouble();
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.secondaryContainer.withValues(
            alpha: isDark ? 0.56 : 0.68,
          ),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Padding(
          padding: EdgeInsets.all(inset),
          child: Image.asset(
            'assets/brand/eypa-logo.webp',
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            semanticLabel: semanticLabel,
          ),
        ),
      ),
    );
  }
}
