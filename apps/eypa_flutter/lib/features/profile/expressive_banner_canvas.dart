import 'package:flutter/material.dart';

/// Restrained Material 3 Twilight Lavender tonal backdrop for signed-in
/// profiles that have not uploaded a custom banner image.
///
/// Stays strictly within the active [ColorScheme] tonal palette (zero clashing
/// multi-hue candy stickers, zero offscreen `saveLayer` passes).
class ExpressiveBannerCanvas extends StatelessWidget {
  const ExpressiveBannerCanvas({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  scheme.primaryContainer.withValues(alpha: 0.46),
                  scheme.surfaceContainerHigh,
                  scheme.secondaryContainer.withValues(alpha: 0.52),
                ]
              : [
                  scheme.primaryContainer.withValues(alpha: 0.72),
                  scheme.secondaryContainer.withValues(alpha: 0.78),
                  scheme.surfaceContainerHigh,
                ],
        ),
      ),
      child: CustomPaint(
        painter: _TonalHorizonPainter(scheme: scheme, isDark: isDark),
        child: child ?? const SizedBox.expand(),
      ),
    );
  }
}

class _TonalHorizonPainter extends CustomPainter {
  const _TonalHorizonPainter({required this.scheme, required this.isDark});

  final ColorScheme scheme;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // Soft upper-right lavender horizon arc.
    final primaryArc = Paint()
      ..style = PaintingStyle.fill
      ..color = scheme.primary.withValues(alpha: isDark ? 0.12 : 0.09);
    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.14),
      size.height * 0.82,
      primaryArc,
    );

    // Subtle lower-right secondary tonal contour.
    final secondaryArc = Paint()
      ..style = PaintingStyle.fill
      ..color = (isDark ? scheme.tertiaryContainer : scheme.primaryContainer)
          .withValues(alpha: isDark ? 0.18 : 0.34);
    canvas.drawCircle(
      Offset(size.width * 0.68, size.height * 1.15),
      size.height * 0.72,
      secondaryArc,
    );

    // Quiet upper-left ambient highlight ring.
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = scheme.onPrimaryContainer.withValues(
        alpha: isDark ? 0.10 : 0.08,
      );
    canvas.drawCircle(
      Offset(size.width * 0.16, size.height * 0.18),
      size.height * 0.48,
      ringPaint,
    );
  }

  @override
  bool shouldRepaint(_TonalHorizonPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.scheme != scheme;
}
