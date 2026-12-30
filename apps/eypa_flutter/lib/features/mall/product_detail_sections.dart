import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../platform/playback/playback_adapter.dart';
import '../playback/player_panel.dart';

class ProductPriceDisplay extends StatelessWidget {
  const ProductPriceDisplay({
    super.key,
    this.amount,
    this.points,
    required this.fallbackLabel,
    this.large = true,
  });

  final String? amount;
  final int? points;
  final String fallbackLabel;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasMoney = amount != null && amount!.isNotEmpty;
    final hasPoints = points != null;
    final mainSize = large ? 26.0 : 21.0;
    final subSize = large ? 14.0 : 12.5;

    if (!hasMoney && !hasPoints) {
      return Text(
        fallbackLabel,
        style: TextStyle(
          fontSize: large ? 18 : 16,
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
      );
    }

    final spans = <InlineSpan>[];
    if (hasMoney) {
      final dot = amount!.indexOf('.');
      final whole = dot >= 0 ? amount!.substring(0, dot) : amount!;
      final frac = dot >= 0 ? amount!.substring(dot) : '';
      spans.add(
        TextSpan(
          text: '¥',
          style: TextStyle(fontSize: subSize + 1, fontWeight: FontWeight.w800),
        ),
      );
      spans.add(
        TextSpan(
          text: whole,
          style: TextStyle(fontSize: mainSize, fontWeight: FontWeight.w800),
        ),
      );
      if (frac.isNotEmpty) {
        spans.add(
          TextSpan(
            text: frac,
            style: TextStyle(fontSize: subSize, fontWeight: FontWeight.w700),
          ),
        );
      }
    }
    if (hasMoney && hasPoints) {
      spans.add(
        TextSpan(
          text: ' / ',
          style: TextStyle(
            fontSize: subSize,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    if (hasPoints) {
      spans.add(
        TextSpan(
          text: '$points',
          style: TextStyle(
            fontSize: hasMoney ? subSize + 2 : mainSize - 1,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
      spans.add(
        TextSpan(
          text: ' 积分',
          style: TextStyle(
            fontSize: subSize - 0.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    return Text.rich(
      TextSpan(
        style: TextStyle(
          color: scheme.primary,
          height: 1.1,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        children: spans,
      ),
    );
  }
}

enum _StageMode { video, photos }

class ProductMediaStage extends StatefulWidget {
  const ProductMediaStage({
    super.key,
    required this.gallery,
    required this.videoUrl,
    required this.posterUrl,
    required this.activeSkuImageUrl,
    required this.skuRevision,
    required this.images,
    this.createPlayer,
    this.onOpenGallery,
  });

  final List<String> gallery;
  final String videoUrl;
  final String posterUrl;
  final String activeSkuImageUrl;
  final int skuRevision;
  final MediaImageCache images;
  final PlaybackAdapter Function()? createPlayer;
  final void Function(List<String> sources, int initialIndex)? onOpenGallery;

  @override
  State<ProductMediaStage> createState() => _ProductMediaStageState();
}

class _ProductMediaStageState extends State<ProductMediaStage> {
  late PageController _pageController;
  PlaybackAdapter? _player;
  _StageMode _mode = _StageMode.photos;
  int _photoIndex = 0;
  String? _skuOverrideImage;

  bool get _hasVideo =>
      widget.videoUrl.isNotEmpty && widget.createPlayer != null;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _mode = _hasVideo ? _StageMode.video : _StageMode.photos;
    if (_mode == _StageMode.video) {
      _ensurePlayer();
    }
  }

  void _ensurePlayer() {
    if (!_hasVideo) return;
    _player ??= widget.createPlayer!.call();
  }

  @override
  void didUpdateWidget(covariant ProductMediaStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      if (_hasVideo && oldWidget.videoUrl.isEmpty) {
        _ensurePlayer();
        _mode = _StageMode.video;
      } else if (!_hasVideo && _mode == _StageMode.video) {
        _mode = _StageMode.photos;
      }
    }
    if (!listEquals(oldWidget.gallery, widget.gallery)) {
      if (_photoIndex >= widget.gallery.length) {
        _photoIndex = 0;
      }
    }
    if (oldWidget.skuRevision != widget.skuRevision &&
        widget.activeSkuImageUrl.isNotEmpty) {
      _syncToSkuImage(widget.activeSkuImageUrl);
    }
  }

  void _syncToSkuImage(String skuImage) {
    if (_mode == _StageMode.video) {
      unawaited(_player?.pause());
      _mode = _StageMode.photos;
    }
    final idx = widget.gallery.indexOf(skuImage);
    if (idx >= 0) {
      _skuOverrideImage = null;
      _photoIndex = idx;
      if (_pageController.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _pageController.jumpToPage(idx);
        } else {
          unawaited(
            _pageController.animateToPage(
              idx,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
    } else {
      _skuOverrideImage = skuImage;
    }
  }

  void _selectVideoMode() {
    if (!_hasVideo) return;
    _ensurePlayer();
    setState(() => _mode = _StageMode.video);
  }

  void _selectPhotoAt(int index) {
    if (_mode == _StageMode.video) {
      unawaited(_player?.pause());
    }
    setState(() {
      _mode = _StageMode.photos;
      _skuOverrideImage = null;
      _photoIndex = index;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(index);
      }
    });
  }

  void _openLightbox(int index) {
    final callback = widget.onOpenGallery;
    if (callback == null) return;
    if (_skuOverrideImage != null) {
      final merged = <String>[
        _skuOverrideImage!,
        for (final img in widget.gallery)
          if (img != _skuOverrideImage) img,
      ];
      callback(merged, 0);
      return;
    }
    if (widget.gallery.isNotEmpty) {
      callback(widget.gallery, index.clamp(0, widget.gallery.length - 1));
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final photos = widget.gallery;
    final showVideo = _hasVideo && _mode == _StageMode.video;
    final showRail = photos.length > 1 || (_hasVideo && photos.isNotEmpty);

    if (photos.isEmpty && !_hasVideo) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ColoredBox(
            color: scheme.surfaceContainerLowest,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (showVideo && _player != null)
                  ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: PlayerPanel(
                        player: _player!,
                        source: widget.videoUrl,
                        danmakuEnabled: false,
                        poster: widget.posterUrl.isEmpty
                            ? null
                            : MediaImage(
                                source: widget.posterUrl,
                                cache: widget.images,
                                fit: BoxFit.contain,
                              ),
                      ),
                    ),
                  )
                else if (_skuOverrideImage != null)
                  InkWell(
                    onTap: () => _openLightbox(0),
                    child: MediaImage(
                      key: ValueKey('sku-preview-${_skuOverrideImage!}'),
                      source: _skuOverrideImage!,
                      cache: widget.images,
                      fit: BoxFit.contain,
                      priority: ImageLoadPriority.foreground,
                    ),
                  )
                else
                  PageView.builder(
                    controller: _pageController,
                    itemCount: photos.length,
                    onPageChanged: (next) => setState(() => _photoIndex = next),
                    itemBuilder: (context, index) => InkWell(
                      onTap: () => _openLightbox(index),
                      child: MediaImage(
                        key: ValueKey(photos[index]),
                        source: photos[index],
                        cache: widget.images,
                        fit: BoxFit.contain,
                        semanticLabel: '商品图片 ${index + 1}',
                        priority: index == _photoIndex
                            ? ImageLoadPriority.foreground
                            : ImageLoadPriority.background,
                      ),
                    ),
                  ),
                if (_hasVideo && photos.isNotEmpty)
                  Positioned(
                    top: 12,
                    left: 14,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surface.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _ModeChip(
                              label: '视频',
                              icon: Icons.play_arrow_rounded,
                              selected: showVideo,
                              onTap: _selectVideoMode,
                            ),
                            _ModeChip(
                              label: '图册',
                              icon: Icons.photo_library_outlined,
                              selected: !showVideo,
                              onTap: () => _selectPhotoAt(_photoIndex),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!showVideo && _skuOverrideImage != null)
                  Positioned(
                    left: 14,
                    bottom: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.58),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          '当前款式预览',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!showVideo && photos.isNotEmpty)
                  Positioned(
                    right: 14,
                    bottom: 12,
                    child: GestureDetector(
                      onTap: () => _openLightbox(_photoIndex),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4.5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (photos.length > 1 &&
                                  _skuOverrideImage == null) ...[
                                Text(
                                  '${_photoIndex + 1} / ${photos.length}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ],
                              const Icon(
                                Icons.fullscreen_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (showRail)
          SizedBox(
            height: 62,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
              children: [
                if (_hasVideo)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _ThumbnailTile(
                      selected: showVideo,
                      onTap: _selectVideoMode,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (widget.posterUrl.isNotEmpty)
                            MediaImage(
                              source: widget.posterUrl,
                              cache: widget.images,
                            )
                          else
                            ColoredBox(color: scheme.surfaceContainerHigh),
                          ColoredBox(
                            color: Colors.black.withValues(alpha: 0.28),
                            child: const Center(
                              child: Icon(
                                Icons.play_circle_fill_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                for (var i = 0; i < photos.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      right: i == photos.length - 1 ? 0 : 8,
                    ),
                    child: _ThumbnailTile(
                      selected:
                          !showVideo &&
                          _skuOverrideImage == null &&
                          _photoIndex == i,
                      onTap: () => _selectPhotoAt(i),
                      child: MediaImage(
                        source: photos[i],
                        cache: widget.images,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? scheme.onPrimary : scheme.onSurface,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThumbnailTile extends StatelessWidget {
  const _ThumbnailTile({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected
                ? scheme.primary
                : scheme.outlineVariant.withValues(alpha: 0.45),
            width: selected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(selected ? 1.5 : 0.5),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8.5),
            child: Opacity(opacity: selected ? 1 : 0.78, child: child),
          ),
        ),
      ),
    );
  }
}

class EvaluationItemTile extends StatelessWidget {
  const EvaluationItemTile({
    super.key,
    required this.item,
    required this.images,
    this.maxLines = 3,
    this.onGallery,
  });

  final ProductEvaluationItem item;
  final MediaImageCache images;
  final int? maxLines;
  final void Function(List<String> sources, int initialIndex)? onGallery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            UserAvatar(source: item.authorAvatar, images: images, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.authorName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (var s = 0; s < 5; s++)
              Icon(
                s < item.score ? Icons.star_rounded : Icons.star_border_rounded,
                size: 14,
                color: scheme.primary,
              ),
          ],
        ),
        if (item.skuName.isNotEmpty || item.createdAt.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            [
              if (item.skuName.isNotEmpty) '款式：${item.skuName}',
              if (item.createdAt.isNotEmpty) item.createdAt,
            ].join(' · '),
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
        if (item.content.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            item.content,
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              height: 1.42,
            ),
          ),
        ],
        if (item.imageUrls.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 66,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: item.imageUrls.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, imgIdx) => GestureDetector(
                onTap: () => onGallery?.call(item.imageUrls, imgIdx),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox.square(
                    dimension: 66,
                    child: MediaImage(
                      source: item.imageUrls[imgIdx],
                      cache: images,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (item.replyContent.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
                children: [
                  TextSpan(
                    text: '掌柜回复：',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  TextSpan(text: item.replyContent),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

Future<void> showProductOffersSheet(
  BuildContext context, {
  required StorefrontProduct product,
  required ProductSku? sku,
  required int quantity,
  required ShopOffers? offers,
  required String currentPriceLabel,
  required String? originalPriceLabel,
  required String? savedLabel,
  VoidCallback? onOpenShop,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheetContext) {
    final theme = Theme.of(sheetContext);
    final scheme = theme.colorScheme;
    final discount = product.discount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '优惠与运费说明',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sku != null)
                  Text(
                    '当前款式：${sku.displayName} × $quantity',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ProductPriceDisplay(
                      amount: sku?.priceAmount ?? product.minPriceAmount,
                      points: sku?.pricePoints ?? product.minPricePoints,
                      fallbackLabel: currentPriceLabel,
                      large: false,
                    ),
                    if (originalPriceLabel != null)
                      Text(
                        originalPriceLabel,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    if (savedLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '单件省 $savedLabel',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (discount != null) ...[
            const SizedBox(height: 12),
            _OfferRuleRow(
              badge: discount.badgeText,
              title: discount.name.isNotEmpty ? discount.name : '商品限时折扣',
              subtitle: discount.endsAt.isNotEmpty
                  ? '活动截止时间：${discount.endsAt}'
                  : '当前商品活动价已自动生效',
            ),
          ],
          if (offers != null && offers.spendTiers.isNotEmpty) ...[
            const SizedBox(height: 10),
            _OfferRuleRow(
              badge: '满减',
              title: offers.spendTiers
                  .map((t) => '满¥${t.threshold}减¥${t.discount}')
                  .join(' · '),
              subtitle: [
                '店铺现金订单结算达标自动抵扣',
                if (offers.spendDiscountEndsAt.isNotEmpty)
                  '截止 ${offers.spendDiscountEndsAt}',
              ].join(' · '),
              trailing: onOpenShop == null
                  ? null
                  : TextButton(
                      key: const ValueKey('offer-sheet-visit-shop'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 32),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        onOpenShop();
                      },
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('去凑单'),
                          Icon(Icons.chevron_right_rounded, size: 16),
                        ],
                      ),
                    ),
            ),
          ],
          if (offers != null) ...[
            const SizedBox(height: 10),
            _OfferRuleRow(
              badge: '运费',
              title: offers.shippingLabel,
              subtitle: '最终运费与实付金额以结算页订单报价为准',
            ),
          ],
        ],
      ),
    );
  },
);

class _OfferRuleRow extends StatelessWidget {
  const _OfferRuleRow({
    required this.badge,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String badge;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 1),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            badge,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 6), trailing!],
      ],
    );
  }
}

Future<void> showProductEvaluationsSheet(
  BuildContext context, {
  required CommerceRepository repository,
  required int productId,
  required ProductEvaluationSummary? summary,
  required List<ProductEvaluationItem> initialItems,
  required MediaImageCache images,
  void Function(List<String> sources, int initialIndex)? onGallery,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ProductEvaluationsSheet(
    repository: repository,
    productId: productId,
    summary: summary,
    initialItems: initialItems,
    images: images,
    onGallery: onGallery,
  ),
);

class _ProductEvaluationsSheet extends StatefulWidget {
  const _ProductEvaluationsSheet({
    required this.repository,
    required this.productId,
    required this.summary,
    required this.initialItems,
    required this.images,
    this.onGallery,
  });

  final CommerceRepository repository;
  final int productId;
  final ProductEvaluationSummary? summary;
  final List<ProductEvaluationItem> initialItems;
  final MediaImageCache images;
  final void Function(List<String> sources, int initialIndex)? onGallery;

  @override
  State<_ProductEvaluationsSheet> createState() =>
      _ProductEvaluationsSheetState();
}

class _ProductEvaluationsSheetState extends State<_ProductEvaluationsSheet> {
  final List<ProductEvaluationItem> _items = [];
  ProductEvaluationFilter _filter = ProductEvaluationFilter.all;
  int _requestSeq = 0;
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _items.addAll(widget.initialItems);
    unawaited(_loadNext(reset: true));
  }

  void _selectFilter(ProductEvaluationFilter filter) {
    if (_filter == filter) return;
    setState(() {
      _filter = filter;
      _items.clear();
      _page = 0;
      _hasMore = true;
      _error = null;
    });
    unawaited(_loadNext(reset: true));
  }

  Future<void> _loadNext({bool reset = false}) async {
    if (!reset && (_loading || !_hasMore)) return;
    final seq = ++_requestSeq;
    final filter = _filter;
    setState(() {
      _loading = true;
      _error = null;
    });
    final nextPage = reset ? 1 : _page + 1;
    try {
      final slice = await widget.repository.evaluations(
        widget.productId,
        nextPage,
        filter: filter,
      );
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(slice.items);
        _page = nextPage;
        _hasMore = slice.hasMore;
        _loading = false;
      });
    } catch (exception) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _error = formatUserError(exception, fallback: '加载商品评价失败，请稍后重试');
        _loading = false;
      });
    }
  }

  String _chipLabel(
    ProductEvaluationFilter filter,
    ProductEvaluationSummary? summary,
  ) {
    if (summary == null) return filter.label;
    return '${filter.label} (${summary.countFor(filter)})';
  }

  String get _emptyMessage => _filter == ProductEvaluationFilter.all
      ? '暂无商品评价'
      : '暂无${_filter.label}评价';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = widget.summary;
    final total = summary?.total ?? _items.length;
    final rate = summary?.positiveRatePercent;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '全部评价 ($total)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (summary?.averageScore != null) ...[
                  Icon(Icons.star_rounded, size: 16, color: scheme.primary),
                  const SizedBox(width: 2),
                  Text(
                    summary!.averageScore!.toStringAsFixed(1),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (rate != null)
                  Text(
                    '好评率 $rate%',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(
              children: [
                for (final filter in ProductEvaluationFilter.values)
                  Padding(
                    padding: EdgeInsets.only(
                      right: filter == ProductEvaluationFilter.values.last
                          ? 0
                          : 8,
                    ),
                    child: ChoiceChip(
                      key: ValueKey('evaluation-filter-${filter.apiValue}'),
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: Text(_chipLabel(filter, summary)),
                      selected: _filter == filter,
                      onSelected: (_) => _selectFilter(filter),
                    ),
                  ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          Expanded(
            child: _items.isEmpty && _error != null
                ? StatePanel(
                    message: _error!,
                    action: () => _loadNext(reset: true),
                  )
                : _items.isEmpty && !_loading
                ? StatePanel(
                    icon: Icons.rate_review_outlined,
                    message: _emptyMessage,
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.metrics.pixels >=
                          notification.metrics.maxScrollExtent - 160) {
                        unawaited(_loadNext());
                      }
                      return false;
                    },
                    child: ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                      itemCount: _items.length + (_loading ? 1 : 0),
                      separatorBuilder: (_, _) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Divider(
                          height: 1,
                          color: scheme.outlineVariant.withValues(alpha: 0.35),
                        ),
                      ),
                      itemBuilder: (context, index) {
                        if (index >= _items.length) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Center(
                              child: SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          );
                        }
                        return EvaluationItemTile(
                          item: _items[index],
                          images: widget.images,
                          maxLines: null,
                          onGallery: widget.onGallery,
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
