import 'package:flutter/material.dart';

import '../app_theme.dart';

class PointsBalanceCard extends StatelessWidget {
  const PointsBalanceCard({
    super.key,
    required this.points,
    this.onEarnPointsPressed,
    this.balanceKey,
    this.earnPointsCtaKey,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    this.borderRadius = 18,
    this.iconSize = 40,
    this.labelStyle,
  });

  final String? points;
  final VoidCallback? onEarnPointsPressed;
  final Key? balanceKey;
  final Key? earnPointsCtaKey;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double iconSize;
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rawPoints = (points ?? '').trim();
    final pointsText = rawPoints.isEmpty ? '0' : rawPoints;
    final effectiveLabelStyle = (labelStyle ?? theme.textTheme.labelSmall)
        ?.copyWith(color: labelStyle?.color ?? scheme.onSurfaceVariant);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: borderRadius),
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: iconSize,
                  child: Icon(
                    Icons.stars_rounded,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('当前可用积分', style: effectiveLabelStyle),
                    const SizedBox(height: 2),
                    Text(
                      '$pointsText 积分',
                      key: balanceKey,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (onEarnPointsPressed != null) ...[
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  key: earnPointsCtaKey,
                  onPressed: onEarnPointsPressed,
                  icon: const Icon(Icons.event_available_outlined, size: 18),
                  label: const Text('去签到赚积分'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
