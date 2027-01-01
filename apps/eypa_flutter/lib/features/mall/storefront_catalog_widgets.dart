import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../domain/models/commerce.dart';
import 'storefront_product_card.dart';

/// Responsive grid layout metrics shared by mall and shopfront catalogs.
class StorefrontGridMetrics {
  const StorefrontGridMetrics({
    required this.columns,
    required this.horizontalPadding,
    required this.spacing,
    required this.cardWidth,
    required this.infoHeight,
    required this.mainAxisExtent,
  });

  factory StorefrontGridMetrics.resolve({
    required double width,
    required double textScale,
    double narrowHorizontalPadding = 10.0,
    double wideHorizontalPadding = 20.0,
    double narrowSpacing = 9.0,
    double wideSpacing = 14.0,
    double baseInfoHeight = 96.0,
    double textScaleInfoFactor = 56.0,
  }) {
    final columns = width >= 960
        ? 4
        : width >= 640
        ? 3
        : (width < 340 && textScale > 1.6 ? 1 : 2);
    final horizontalPadding = width > 640
        ? wideHorizontalPadding
        : narrowHorizontalPadding;
    final spacing = width > 640 ? wideSpacing : narrowSpacing;
    final cardWidth =
        (width - horizontalPadding * 2 - spacing * (columns - 1)) / columns;
    final infoHeight =
        baseInfoHeight +
        (textScale - 1.0).clamp(0.0, 1.2) * textScaleInfoFactor;
    return StorefrontGridMetrics(
      columns: columns,
      horizontalPadding: horizontalPadding,
      spacing: spacing,
      cardWidth: cardWidth,
      infoHeight: infoHeight,
      mainAxisExtent: cardWidth + infoHeight,
    );
  }

  final int columns;
  final double horizontalPadding;
  final double spacing;
  final double cardWidth;
  final double infoHeight;
  final double mainAxisExtent;

  SliverGridDelegateWithFixedCrossAxisCount toGridDelegate() =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        mainAxisExtent: mainAxisExtent,
      );
}

/// Shared storefront sort controls (`最新`, `销量`, `好评`, and `价格` toggle).
class StorefrontSortControls extends StatelessWidget {
  const StorefrontSortControls({
    super.key,
    required this.sort,
    required this.onSelectSort,
    required this.onTogglePriceSort,
    this.latestKey,
    this.salesKey,
    this.ratingKey,
    this.priceKey,
  });

  final StorefrontSort sort;
  final ValueChanged<StorefrontSort> onSelectSort;
  final VoidCallback onTogglePriceSort;
  final Key? latestKey;
  final Key? salesKey;
  final Key? ratingKey;
  final Key? priceKey;

  Widget _sortButton(
    ColorScheme scheme, {
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onPressed,
  }) {
    return TextButton(
      key: key,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 32),
        foregroundColor: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      onPressed: onPressed,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final priceSorted =
        sort == StorefrontSort.priceAsc || sort == StorefrontSort.priceDesc;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _sortButton(
          scheme,
          key: latestKey,
          label: '最新',
          selected: sort == StorefrontSort.latest,
          onPressed: () => onSelectSort(StorefrontSort.latest),
        ),
        _sortButton(
          scheme,
          key: salesKey,
          label: '销量',
          selected: sort == StorefrontSort.salesDesc,
          onPressed: () => onSelectSort(StorefrontSort.salesDesc),
        ),
        _sortButton(
          scheme,
          key: ratingKey,
          label: '好评',
          selected: sort == StorefrontSort.ratingDesc,
          onPressed: () => onSelectSort(StorefrontSort.ratingDesc),
        ),
        TextButton(
          key: priceKey,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 32),
            foregroundColor: priceSorted
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
          onPressed: onTogglePriceSort,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '价格',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: priceSorted ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              Icon(
                sort == StorefrontSort.priceAsc
                    ? Icons.arrow_upward_rounded
                    : sort == StorefrontSort.priceDesc
                    ? Icons.arrow_downward_rounded
                    : Icons.unfold_more_rounded,
                size: 14,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Box shimmer skeleton grid for initial mall catalog loading.
class StorefrontCatalogSkeletonGrid extends StatelessWidget {
  const StorefrontCatalogSkeletonGrid({
    super.key,
    required this.metrics,
    this.topPadding = 8,
    this.bottomPadding = 24,
    this.skeletonHeight = 260,
  });

  final StorefrontGridMetrics metrics;
  final double topPadding;
  final double bottomPadding;
  final double skeletonHeight;

  @override
  Widget build(BuildContext context) {
    return ShimmerSweep(
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(
          metrics.horizontalPadding,
          topPadding,
          metrics.horizontalPadding,
          bottomPadding,
        ),
        gridDelegate: metrics.toGridDelegate(),
        itemCount: metrics.columns * 2,
        itemBuilder: (_, _) =>
            SkeletonBlock(height: skeletonHeight, radius: 16),
      ),
    );
  }
}

/// Sliver skeleton grid for catalog loading inside a [CustomScrollView].
///
/// Callers should wrap the enclosing scroll view in a single [ShimmerSweep]
/// while loading so all tiles share one animation controller.
class StorefrontCatalogSkeletonSliver extends StatelessWidget {
  const StorefrontCatalogSkeletonSliver({
    super.key,
    required this.metrics,
    this.topPadding = 4,
    this.bottomPadding = 24,
    this.skeletonHeight = 240,
  });

  final StorefrontGridMetrics metrics;
  final double topPadding;
  final double bottomPadding;
  final double skeletonHeight;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        metrics.horizontalPadding,
        topPadding,
        metrics.horizontalPadding,
        bottomPadding,
      ),
      sliver: SliverGrid.builder(
        gridDelegate: metrics.toGridDelegate(),
        itemCount: metrics.columns * 2,
        itemBuilder: (_, _) =>
            SkeletonBlock(height: skeletonHeight, radius: 16),
      ),
    );
  }
}

/// Sliver grid of [StorefrontProductCard] items sized by [StorefrontGridMetrics].
class StorefrontCatalogGridSliver extends StatelessWidget {
  const StorefrontCatalogGridSliver({
    super.key,
    required this.metrics,
    required this.items,
    required this.images,
    required this.onOpenProduct,
    this.topPadding = 6,
    this.bottomPadding = 24,
    this.showMerchant = true,
  });

  final StorefrontGridMetrics metrics;
  final List<StorefrontProduct> items;
  final MediaImageCache images;
  final ValueChanged<StorefrontProduct> onOpenProduct;
  final double topPadding;
  final double bottomPadding;
  final bool showMerchant;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        metrics.horizontalPadding,
        topPadding,
        metrics.horizontalPadding,
        bottomPadding,
      ),
      sliver: SliverGrid.builder(
        gridDelegate: metrics.toGridDelegate(),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final product = items[index];
          return StorefrontProductCard(
            product: product,
            images: images,
            showMerchant: showMerchant,
            onTap: () => onOpenProduct(product),
          );
        },
      ),
    );
  }
}

/// Shared bottom pagination loading/retry footer sliver for catalog feeds.
class StorefrontCatalogFooterSliver extends StatelessWidget {
  const StorefrontCatalogFooterSliver({
    super.key,
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!loading && error == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Center(
          child: error != null
              ? TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('加载失败，点击重试'),
                )
              : const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
        ),
      ),
    );
  }
}
