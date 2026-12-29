import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';

/// Vertical 1:1 artwork product card shared by Mall and Shopfront grids.
class StorefrontProductCard extends StatelessWidget {
  const StorefrontProductCard({
    super.key,
    required this.product,
    required this.images,
    required this.onTap,
    this.showMerchant = true,
  });

  final StorefrontProduct product;
  final MediaImageCache images;
  final VoidCallback onTap;
  final bool showMerchant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (product.coverUrl.isEmpty)
                      ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.shopping_bag_outlined,
                          size: 32,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else
                      MediaImage(source: product.coverUrl, cache: images),
                    if (product.discount != null)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            product.discount!.badgeText,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: scheme.onPrimary,
                            ),
                          ),
                        ),
                      )
                    else if (product.skuCount > 1 && !product.soldOut)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.54),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '${product.skuCount}款可选',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (product.soldOut)
                      ColoredBox(
                        color: Colors.black.withValues(alpha: 0.34),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Text(
                              '已售罄',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          height: 1.28,
                        ),
                      ),
                      const Spacer(),
                      _buildTieredPriceRow(scheme),
                      if (showMerchant) ...[
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            UserAvatar(
                              source: product.merchantAvatarUrl,
                              images: images,
                              size: 16,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                product.merchantName.isEmpty
                                    ? '官方周边店'
                                    : product.merchantName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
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

  Widget _buildTieredPriceRow(ColorScheme scheme) {
    final amount = product.minPriceAmount;
    if (amount != null && amount.isNotEmpty) {
      final dot = amount.indexOf('.');
      final intPart = dot >= 0 ? amount.substring(0, dot) : amount;
      final decPart = dot >= 0 ? amount.substring(dot) : '';
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            '¥',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: scheme.primary,
            ),
          ),
          Text(
            intPart,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              height: 1.05,
              color: scheme.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (decPart.isNotEmpty)
            Text(
              decPart,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: scheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (product.originalAmount != null &&
              product.originalAmount!.isNotEmpty) ...[
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '¥${product.originalAmount}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ] else if (product.minPricePoints != null) ...[
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '或 ${product.minPricePoints}积分',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.secondary,
                ),
              ),
            ),
          ],
        ],
      );
    }
    if (product.minPricePoints != null) {
      return Text(
        '${product.minPricePoints} 积分',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: scheme.primary,
        ),
      );
    }
    return Text(
      '暂无报价',
      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
    );
  }
}
