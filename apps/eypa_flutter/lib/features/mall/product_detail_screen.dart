import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../platform/playback/playback_adapter.dart';
import '../resources/resource_body.dart';
import 'product_detail_sections.dart';
import 'product_detail_view_model.dart';
import 'shopfront_screen.dart';
import 'storefront_seller_helpers.dart';

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.repository,
    required this.summary,
    required this.session,
    required this.images,
    required this.onLogin,
    required this.onOpenCart,
    required this.onBuyNow,
    this.onBuyNowWithDisplay,
    this.createPlayer,
    this.onGallery,
    this.onContactSeller,
    this.onOpenShop,
    this.demo = false,
  });

  final CommerceRepository repository;
  final StorefrontProduct summary;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final FutureOr<void> Function() onOpenCart;
  final void Function(ProductSku sku, int quantity) onBuyNow;
  final void Function(
    ProductSku sku,
    int quantity,
    CheckoutItemDisplay displayItem,
  )?
  onBuyNowWithDisplay;
  final PlaybackAdapter Function()? createPlayer;
  final void Function(List<String> sources, int initialIndex)? onGallery;
  final void Function(int userId, String name, String avatar)? onContactSeller;
  final void Function(
    int merchantId, {
    StorefrontShop? shop,
    ShopOffers? offers,
  })?
  onOpenShop;
  final bool demo;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _evaluationsKey = GlobalKey();
  late final ProductDetailViewModel model;
  final ValueNotifier<bool> _scrolledPastStage = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    model = ProductDetailViewModel(
      widget.repository,
      widget.summary,
      widget.session,
      demo: widget.demo,
    );
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    final past =
        _scrollController.hasClients && _scrollController.offset > 280.0;
    if (past != _scrolledPastStage.value) {
      _scrolledPastStage.value = past;
    }
  }

  @override
  void dispose() {
    model.dispose();
    _scrolledPastStage.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  ProductSku? get _activeSku =>
      model.selectedSkuIndex >= 0 &&
          model.selectedSkuIndex < model.product.skus.length
      ? model.product.skus[model.selectedSkuIndex]
      : null;

  void _scrollToEvaluations() {
    final targetContext = _evaluationsKey.currentContext;
    if (targetContext == null) return;
    unawaited(
      Scrollable.ensureVisible(
        targetContext,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _openCart() async {
    if (!mounted) return;
    final owner = widget.session.generation;
    await widget.onOpenCart();
    if (mounted && owner == widget.session.generation) {
      await model.refreshCartCount();
    }
  }

  Future<void> _toggleFavorite() async {
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!widget.session.isLoggedIn) {
      widget.onLogin();
      return;
    }
    try {
      await model.favorite();
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '更新收藏状态失败，请稍后重试')),
        ),
      );
    }
  }

  Future<void> _addToCart([ProductSku? targetSku, int? targetQty]) async {
    final sku = targetSku ?? _activeSku;
    final qty = targetQty ?? model.quantity;
    if (sku == null || !sku.inStock) return;
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!widget.session.isLoggedIn) {
      widget.onLogin();
      return;
    }
    try {
      final added = await model.add(sku, qty);
      if (!mounted || !added) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('已加入购物车'),
          action: SnackBarAction(label: '去购物车', onPressed: _openCart),
        ),
      );
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '加入购物车失败，请稍后重试')),
        ),
      );
    }
  }

  void _buyNow([ProductSku? targetSku, int? targetQty]) {
    final sku = targetSku ?? _activeSku;
    final qty = targetQty ?? model.quantity;
    if (sku == null ||
        !sku.active ||
        qty < 1 ||
        qty > sku.purchaseLimit ||
        !sku.inStock ||
        model.product.soldOut ||
        !model.product.skus.contains(sku) ||
        model.loading) {
      return;
    }
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!widget.session.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final onBuyNowWithDisplay = widget.onBuyNowWithDisplay;
    if (onBuyNowWithDisplay != null) {
      final product = model.product;
      onBuyNowWithDisplay(
        sku,
        qty,
        CheckoutItemDisplay(
          merchantId: product.merchantId,
          merchantName: product.merchantName,
          skuId: sku.id,
          productTitle: product.title,
          skuName: sku.displayName,
          coverImageUrl: sku.imageUrl.isNotEmpty
              ? sku.imageUrl
              : product.coverUrl,
          quantity: qty,
          unitPriceAmount: sku.priceAmount,
          unitPricePoints: sku.pricePoints,
        ),
      );
      return;
    }
    widget.onBuyNow(sku, qty);
  }

  void _openShop() {
    final merchantId = model.product.merchantId;
    if (merchantId <= 0) return;
    final initialShop =
        model.shop ??
        StorefrontShop(
          id: merchantId,
          displayName: model.product.merchantName,
          avatarUrl: model.product.merchantAvatarUrl,
        );
    final callback = widget.onOpenShop;
    if (callback != null) {
      callback(merchantId, shop: initialShop, offers: model.offers);
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (routeContext) => ShopfrontScreen(
            model: ShopfrontViewModel(
              widget.repository,
              merchantId: merchantId,
              session: widget.session,
              initialShop: initialShop,
              initialOffers: model.offers,
              demo: widget.demo,
            ),
            images: widget.images,
            onLogin: widget.onLogin,
            onContactSeller: widget.onContactSeller,
            onOpenProduct: (product) => Navigator.of(routeContext).push<void>(
              MaterialPageRoute(
                builder: (_) => ProductDetailScreen(
                  repository: widget.repository,
                  summary: product,
                  session: widget.session,
                  images: widget.images,
                  createPlayer: widget.createPlayer,
                  onLogin: widget.onLogin,
                  onOpenCart: widget.onOpenCart,
                  onBuyNow: widget.onBuyNow,
                  onBuyNowWithDisplay: widget.onBuyNowWithDisplay,
                  onGallery: widget.onGallery,
                  onContactSeller: widget.onContactSeller,
                  onOpenShop: widget.onOpenShop,
                  demo: widget.demo,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _contactSeller() => contactStorefrontSeller(
    context: context,
    contacting: model.contacting,
    demo: widget.demo,
    isLoggedIn: widget.session.isLoggedIn,
    loadContact: model.contact,
    onContactSeller: widget.onContactSeller,
    onLogin: widget.onLogin,
  );

  String _skuPriceText(ProductSku? sku) {
    if (sku == null) return model.product.priceLabel;
    final parts = <String>[
      if (sku.priceAmount != null) '¥${sku.priceAmount}',
      if (sku.pricePoints != null) '${sku.pricePoints} 积分',
    ];
    return parts.isEmpty ? model.product.priceLabel : parts.join(' / ');
  }

  String? _skuOriginalPriceText(ProductSku? sku) {
    final origAmount = sku != null
        ? sku.effectiveOriginalAmount
        : model.product.originalAmount;
    final origPoints = sku != null
        ? sku.effectiveOriginalPoints
        : model.product.originalPoints;
    final parts = <String>[
      if (origAmount != null && origAmount.isNotEmpty) '¥$origAmount',
      if (origPoints != null && origPoints > 0) '$origPoints 积分',
    ];
    return parts.isEmpty ? null : parts.join(' / ');
  }

  String? _skuSavedText(ProductSku? sku) {
    if (sku == null) return null;
    final parts = <String>[
      if (sku.savedAmount != null) '¥${sku.savedAmount}',
      if (sku.savedPoints != null) '${sku.savedPoints} 积分',
    ];
    return parts.isEmpty ? null : parts.join(' / ');
  }

  String _stockStatusText(ProductSku? sku) {
    if (model.product.soldOut || (sku != null && !sku.inStock)) return '当前已售罄';
    if (sku == null) return '';
    if (sku.stockQuantity != null) return '库存 ${sku.stockQuantity} 件';
    return '现货充足';
  }

  Future<void> _openSkuSheet() async {
    if (model.loading || model.product.skus.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final currentSku = _activeSku;
          final previewUrl =
              currentSku != null && currentSku.imageUrl.isNotEmpty
              ? currentSku.imageUrl
              : model.product.coverUrl;
          final origText = _skuOriginalPriceText(currentSku);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    GestureDetector(
                      onTap: previewUrl.isEmpty
                          ? null
                          : () => widget.onGallery?.call([previewUrl], 0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox.square(
                          dimension: 82,
                          child: previewUrl.isEmpty
                              ? ColoredBox(
                                  color: scheme.surfaceContainerHighest,
                                )
                              : MediaImage(
                                  source: previewUrl,
                                  cache: widget.images,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ProductPriceDisplay(
                                amount:
                                    currentSku?.priceAmount ??
                                    model.product.minPriceAmount,
                                points:
                                    currentSku?.pricePoints ??
                                    model.product.minPricePoints,
                                fallbackLabel: _skuPriceText(currentSku),
                                large: false,
                              ),
                              if (origText != null)
                                Text(
                                  origText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            currentSku == null
                                ? '请选择款式规格'
                                : '${_stockStatusText(currentSku)} · 已选「${currentSku.displayName}」',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  '款式规格',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < model.product.skus.length; i++)
                          _buildSkuOptionTile(
                            scheme,
                            model.product.skus[i],
                            selected: model.selectedSkuIndex == i,
                            onTap: () {
                              model.selectSku(i);
                              setSheetState(() {});
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                if (currentSku != null && currentSku.inStock) ...[
                  const SizedBox(height: 16),
                  _buildQuantityRow(
                    theme,
                    scheme,
                    currentSku,
                    onChanged: (next) {
                      model.changeQuantity(next);
                      setSheetState(() {});
                    },
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed:
                            currentSku == null ||
                                !currentSku.inStock ||
                                model.busy
                            ? null
                            : () {
                                Navigator.pop(sheetContext);
                                unawaited(
                                  _addToCart(currentSku, model.quantity),
                                );
                              },
                        child: const Text('加入购物车'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed:
                            currentSku == null ||
                                !currentSku.inStock ||
                                model.busy
                            ? null
                            : () {
                                Navigator.pop(sheetContext);
                                _buyNow(currentSku, model.quantity);
                              },
                        child: Text(
                          currentSku != null && !currentSku.inStock
                              ? '已售罄'
                              : '立即购买',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _card(
    ColorScheme scheme, {
    required Widget child,
    Key? key,
    bool clip = false,
  }) => DecoratedBox(
    key: key,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      boxShadow: AppTheme.cardShadowOf(scheme),
    ),
    child: Card(
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: child,
    ),
  );

  List<String> _galleryUrls() => model.product.imageUrls.isNotEmpty
      ? model.product.imageUrls
      : (model.product.coverUrl.isNotEmpty
            ? [model.product.coverUrl]
            : const <String>[]);

  String _posterUrl([List<String>? gallery]) {
    if (model.product.coverUrl.isNotEmpty) return model.product.coverUrl;
    final resolved = gallery ?? _galleryUrls();
    return resolved.isNotEmpty ? resolved.first : '';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: ValueListenableBuilder<bool>(
          valueListenable: _scrolledPastStage,
          builder: (context, scrolledPastStage, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: scrolledPastStage
                ? _SelectListenableBuilder<(String, String)>(
                    key: const ValueKey('product-appbar-compact'),
                    listenable: model,
                    selector: () => (_posterUrl(), model.product.title),
                    builder: (context, header) {
                      final (poster, title) = header;
                      final theme = Theme.of(context);
                      return Row(
                        children: [
                          if (poster.isNotEmpty) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: SizedBox.square(
                                dimension: 28,
                                child: MediaImage(
                                  source: poster,
                                  cache: widget.images,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                          ],
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  )
                : const Align(
                    key: ValueKey('product-appbar-default'),
                    alignment: Alignment.centerLeft,
                    child: Text('商品详情'),
                  ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: model,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.only(bottom: 28),
              children: [
                _SelectListenableBuilder<
                  (List<String>, String, String, String, int)
                >(
                  listenable: model,
                  selector: () {
                    final gallery = _galleryUrls();
                    return (
                      gallery,
                      model.product.videoUrl,
                      _posterUrl(gallery),
                      _activeSku?.imageUrl ?? '',
                      model.skuRevision,
                    );
                  },
                  equals: (a, b) =>
                      listEquals(a.$1, b.$1) &&
                      a.$2 == b.$2 &&
                      a.$3 == b.$3 &&
                      a.$4 == b.$4 &&
                      a.$5 == b.$5,
                  builder: (context, media) {
                    final (
                      gallery,
                      videoUrl,
                      poster,
                      activeSkuImageUrl,
                      skuRevision,
                    ) = media;
                    if (gallery.isEmpty && videoUrl.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return ProductMediaStage(
                      gallery: gallery,
                      videoUrl: videoUrl,
                      posterUrl: poster,
                      activeSkuImageUrl: activeSkuImageUrl,
                      skuRevision: skuRevision,
                      images: widget.images,
                      createPlayer: widget.createPlayer,
                      onOpenGallery: widget.onGallery,
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListenableBuilder(
                        listenable: model,
                        builder: (context, _) {
                          final theme = Theme.of(context);
                          return _buildHeaderCard(
                            theme,
                            theme.colorScheme,
                            _activeSku,
                          );
                        },
                      ),
                      ListenableBuilder(
                        listenable: model,
                        builder: (context, _) {
                          if (model.product.skus.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          final theme = Theme.of(context);
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _buildSkuCard(
                              theme,
                              theme.colorScheme,
                              _activeSku,
                            ),
                          );
                        },
                      ),
                      _SelectListenableBuilder<
                        (
                          int,
                          ProductEvaluationSummary?,
                          List<ProductEvaluationItem>,
                        )
                      >(
                        listenable: model,
                        selector: () => (
                          model.product.id,
                          model.evalSummary,
                          model.evaluations,
                        ),
                        equals: (a, b) =>
                            a.$1 == b.$1 &&
                            a.$2 == b.$2 &&
                            listEquals(a.$3, b.$3),
                        builder: (context, evalState) {
                          final (_, evalSummary, evaluations) = evalState;
                          if ((evalSummary?.total ?? 0) <= 0 &&
                              evaluations.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          final theme = Theme.of(context);
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _buildEvaluationsCard(
                              theme,
                              theme.colorScheme,
                            ),
                          );
                        },
                      ),
                      _SelectListenableBuilder<
                        (int, String, String, StorefrontShop?, bool)
                      >(
                        listenable: model,
                        selector: () => (
                          model.product.merchantId,
                          model.product.merchantName,
                          model.product.merchantAvatarUrl,
                          model.shop,
                          model.contacting,
                        ),
                        builder: (context, merchantState) {
                          if (merchantState.$2.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          final theme = Theme.of(context);
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _buildMerchantCard(theme, theme.colorScheme),
                          );
                        },
                      ),
                      _SelectListenableBuilder<List<ProductAttribute>>(
                        listenable: model,
                        selector: () => model.product.attributes,
                        equals: listEquals,
                        builder: (context, attributes) {
                          if (attributes.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          final theme = Theme.of(context);
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _buildAttributesCard(
                              theme,
                              theme.colorScheme,
                            ),
                          );
                        },
                      ),
                      _SelectListenableBuilder<String?>(
                        listenable: model,
                        selector: () =>
                            !model.loading &&
                                model.product.descriptionHtml.trim().isNotEmpty
                            ? model.product.descriptionHtml
                            : null,
                        builder: (context, descriptionHtml) {
                          if (descriptionHtml == null) {
                            return const SizedBox.shrink();
                          }
                          final theme = Theme.of(context);
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _card(
                              theme.colorScheme,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '图文详情',
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 12),
                                    ResourceBody(
                                      content: descriptionHtml,
                                      images: widget.images,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        builder: (context, content) => model.error != null
            ? StatePanel(message: model.error!, action: model.load)
            : content!,
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final theme = Theme.of(context);
          return _buildBottomBar(theme, theme.colorScheme, _activeSku);
        },
      ),
    );
  }

  Widget _buildHeaderCard(
    ThemeData theme,
    ColorScheme scheme,
    ProductSku? sku,
  ) {
    final discount = model.product.discount;
    final origText = _skuOriginalPriceText(sku);
    final savedText = _skuSavedText(sku);
    final offers = model.offers;
    final hasOfferSheet =
        discount != null || savedText != null || offers != null;
    final summary = model.evalSummary;
    final hasScore = (summary?.total ?? 0) > 0 && summary?.averageScore != null;

    return _card(
      scheme,
      clip: discount != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (discount != null)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    scheme.primary,
                    Color.lerp(scheme.primary, scheme.tertiary, 0.42)!,
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 8.5,
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.onPrimary.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        discount.badgeText,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        discount.name.isNotEmpty ? discount.name : '限时特惠活动价',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                    Text(
                      discount.endsAt.isNotEmpty
                          ? '截止 ${discount.endsAt}'
                          : '活动进行中',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onPrimary.withValues(alpha: 0.9),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ProductPriceDisplay(
                            amount:
                                sku?.priceAmount ??
                                model.product.minPriceAmount,
                            points:
                                sku?.pricePoints ??
                                model.product.minPricePoints,
                            fallbackLabel: _skuPriceText(sku),
                          ),
                          if (origText != null)
                            Text(
                              origText,
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.78,
                                ),
                                decoration: TextDecoration.lineThrough,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (hasScore)
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: _scrollToEvaluations,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.5,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh.withValues(
                              alpha: 0.75,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.star_rounded,
                                size: 14,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                summary!.averageScore!.toStringAsFixed(1),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                if (hasOfferSheet) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showProductOffersSheet(
                      context,
                      product: model.product,
                      sku: sku,
                      quantity: model.quantity,
                      offers: offers,
                      currentPriceLabel: _skuPriceText(sku),
                      originalPriceLabel: origText,
                      savedLabel: savedText,
                      onOpenShop: model.product.merchantId > 0
                          ? _openShop
                          : null,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 5,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (savedText != null)
                                  StorefrontOfferPill(
                                    text: '已省 $savedText',
                                    highlight: true,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    borderRadius: 6,
                                    iconSize: 12.5,
                                    iconSpacing: 3.5,
                                  ),
                                if (offers != null)
                                  StorefrontOfferPill(
                                    text: offers.shippingLabel,
                                    icon: Icons.local_shipping_outlined,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    borderRadius: 6,
                                    iconSize: 12.5,
                                    iconSpacing: 3.5,
                                  ),
                                if (offers != null)
                                  for (final tier in offers.spendTiers.take(2))
                                    StorefrontOfferPill(
                                      text:
                                          '满¥${tier.threshold}减¥${tier.discount}',
                                      highlight: true,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      borderRadius: 6,
                                      iconSize: 12.5,
                                      iconSpacing: 3.5,
                                    ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 17,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (model.product.soldOut) ...[
                      Container(
                        margin: const EdgeInsets.only(top: 3, right: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '已售罄',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                    Expanded(
                      child: Text(
                        model.product.title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 18.5,
                          fontWeight: FontWeight.w700,
                          height: 1.34,
                        ),
                      ),
                    ),
                  ],
                ),
                if (model.product.subtitle.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    model.product.subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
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

  Widget _buildSkuCard(ThemeData theme, ColorScheme scheme, ProductSku? sku) {
    final stockText = _stockStatusText(sku);
    return _card(
      scheme,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _openSkuSheet,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Text(
                      '款式规格',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (stockText.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        stockText,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sku == null
                            ? '请选择款式'
                            : '已选「${sku.displayName}」× ${model.quantity}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < model.product.skus.length; i++)
                  _buildSkuOptionTile(
                    scheme,
                    model.product.skus[i],
                    selected: model.selectedSkuIndex == i,
                    onTap: () => model.selectSku(i),
                  ),
              ],
            ),
            if (sku != null && sku.inStock && !model.product.soldOut) ...[
              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 10),
              _buildQuantityRow(
                theme,
                scheme,
                sku,
                onChanged: (next) => model.changeQuantity(next),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSkuOptionTile(
    ColorScheme scheme,
    ProductSku item, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final available = item.active && item.inStock;
    final activeSelected = selected && available;
    final hasThumb = item.imageUrl.isNotEmpty;

    return Material(
      color: activeSelected
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : available
          ? scheme.surfaceContainerLow
          : scheme.surfaceContainerHighest.withValues(alpha: 0.32),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: available ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: EdgeInsets.fromLTRB(hasThumb ? 5 : 11, 5, 11, 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: activeSelected
                  ? scheme.primary
                  : available
                  ? scheme.outlineVariant.withValues(alpha: 0.6)
                  : scheme.outlineVariant.withValues(alpha: 0.35),
              width: activeSelected ? 1.6 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasThumb) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: SizedBox.square(
                    dimension: 28,
                    child: Opacity(
                      opacity: available ? 1 : 0.48,
                      child: MediaImage(
                        source: item.imageUrl,
                        cache: widget.images,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  item.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: activeSelected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: activeSelected
                        ? scheme.primary
                        : available
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant.withValues(alpha: 0.62),
                  ),
                ),
              ),
              if (!available) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    '售罄',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ] else if (activeSelected) ...[
                const SizedBox(width: 5),
                Icon(
                  Icons.check_circle_rounded,
                  size: 15,
                  color: scheme.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuantityRow(
    ThemeData theme,
    ColorScheme scheme,
    ProductSku sku, {
    required ValueChanged<int> onChanged,
  }) => Row(
    children: [
      Text(
        '购买数量',
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      if (sku.stockQuantity != null && sku.stockQuantity! <= 10) ...[
        const SizedBox(width: 8),
        Text(
          '仅剩 ${sku.stockQuantity} 件',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: scheme.error,
          ),
        ),
      ],
      const Spacer(),
      Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 30),
              padding: EdgeInsets.zero,
              onPressed: model.quantity <= 1
                  ? null
                  : () => onChanged(model.quantity - 1),
              icon: const Icon(Icons.remove_rounded, size: 16),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Text(
                '${model.quantity}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 30),
              padding: EdgeInsets.zero,
              onPressed: model.quantity >= sku.purchaseLimit
                  ? null
                  : () => onChanged(model.quantity + 1),
              icon: const Icon(Icons.add_rounded, size: 16),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _buildEvaluationsCard(ThemeData theme, ColorScheme scheme) {
    final summary = model.evalSummary;
    final total = summary?.total ?? model.evaluations.length;
    final rate = summary?.positiveRatePercent;
    final hasMore = total > model.evaluations.length;

    return _card(
      scheme,
      key: _evaluationsKey,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: total <= 0
                  ? null
                  : () => showProductEvaluationsSheet(
                      context,
                      repository: widget.repository,
                      productId: model.product.id,
                      summary: summary,
                      initialItems: model.evaluations,
                      images: widget.images,
                      onGallery: widget.onGallery,
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '买家评价 ($total)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (rate != null)
                      Text(
                        '好评率 $rate%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    if (hasMore) ...[
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            for (var i = 0; i < model.evaluations.length; i++) ...[
              const SizedBox(height: 12),
              if (i > 0)
                Divider(
                  height: 16,
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              EvaluationItemTile(
                item: model.evaluations[i],
                images: widget.images,
                onGallery: widget.onGallery,
              ),
            ],
            if (hasMore) ...[
              const SizedBox(height: 12),
              Center(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: () => showProductEvaluationsSheet(
                    context,
                    repository: widget.repository,
                    productId: model.product.id,
                    summary: summary,
                    initialItems: model.evaluations,
                    images: widget.images,
                    onGallery: widget.onGallery,
                  ),
                  child: Text('查看全部 $total 条评价'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMerchantCard(ThemeData theme, ColorScheme scheme) {
    final shopName = model.shop != null && model.shop!.displayName.isNotEmpty
        ? model.shop!.displayName
        : model.product.merchantName;
    final shopAvatar = model.shop != null && model.shop!.avatarUrl.isNotEmpty
        ? model.shop!.avatarUrl
        : model.product.merchantAvatarUrl;
    final shopSubtitle = model.shop != null && model.shop!.summary.isNotEmpty
        ? model.shop!.summary
        : '官方认证周边店铺';
    final canOpenShop = model.product.merchantId > 0;
    final canContact =
        widget.onContactSeller != null && model.product.merchantId > 0;

    return _card(
      scheme,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              key: const ValueKey('merchant-card-header'),
              borderRadius: BorderRadius.circular(10),
              onTap: canOpenShop ? _openShop : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    UserAvatar(
                      source: shopAvatar,
                      images: widget.images,
                      size: 42,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shopName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2.5),
                          Text(
                            shopSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (canOpenShop) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (canContact || canOpenShop) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (canContact)
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: model.contacting ? null : _contactSeller,
                        icon: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 15,
                        ),
                        label: const Text('联系店主'),
                      ),
                    ),
                  if (canContact && canOpenShop) const SizedBox(width: 10),
                  if (canOpenShop)
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('merchant-card-visit-shop'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _openShop,
                        icon: const Icon(Icons.storefront_outlined, size: 15),
                        label: const Text('进店逛逛'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAttributesCard(ThemeData theme, ColorScheme scheme) {
    return _card(
      scheme,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '商品参数',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            for (final attr in model.product.attributes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        attr.name,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        attr.value,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(ThemeData theme, ColorScheme scheme, ProductSku? sku) {
    final canPurchase =
        sku != null && sku.active && sku.inStock && !model.product.soldOut;
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(
            top: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 14, 9),
          child: Row(
            children: [
              if (widget.onContactSeller != null &&
                  model.product.merchantId > 0)
                _BottomActionIcon(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: '客服',
                  tooltip: '联系店主',
                  onTap: model.contacting ? null : _contactSeller,
                ),
              _BottomActionIcon(
                icon: model.product.isFavorited
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                iconColor: model.product.isFavorited ? scheme.error : null,
                label: model.product.isFavorited ? '已收藏' : '收藏',
                tooltip: model.product.isFavorited ? '取消收藏' : '收藏商品',
                onTap: model.loading || model.busy ? null : _toggleFavorite,
              ),
              _BottomActionIcon(
                icon: Icons.shopping_cart_outlined,
                label: '购物车',
                tooltip: '打开购物车',
                badgeCount: model.cartCount,
                onTap: _openCart,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: model.loading || model.busy || !canPurchase
                      ? null
                      : () => _addToCart(sku, model.quantity),
                  child: const Text(
                    '加入购物车',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: model.loading || model.busy || !canPurchase
                      ? null
                      : () => _buyNow(sku, model.quantity),
                  child: Text(
                    !canPurchase && (model.product.soldOut || sku != null)
                        ? '已售罄'
                        : '立即购买',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectListenableBuilder<T> extends StatefulWidget {
  const _SelectListenableBuilder({
    super.key,
    required this.listenable,
    required this.selector,
    required this.builder,
    this.equals,
  });

  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T value) builder;
  final bool Function(T previous, T next)? equals;

  @override
  State<_SelectListenableBuilder<T>> createState() =>
      _SelectListenableBuilderState<T>();
}

class _SelectListenableBuilderState<T>
    extends State<_SelectListenableBuilder<T>> {
  late T _value;

  @override
  void initState() {
    super.initState();
    _value = widget.selector();
    widget.listenable.addListener(_handleChange);
  }

  @override
  void didUpdateWidget(covariant _SelectListenableBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_handleChange);
      widget.listenable.addListener(_handleChange);
    }
    _value = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_handleChange);
    super.dispose();
  }

  void _handleChange() {
    final next = widget.selector();
    final same = widget.equals != null
        ? widget.equals!(_value, next)
        : _value == next;
    if (!same) {
      setState(() => _value = next);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

class _BottomActionIcon extends StatelessWidget {
  const _BottomActionIcon({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? iconColor;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconWidget = Icon(
      icon,
      size: 20,
      color: iconColor ?? scheme.onSurfaceVariant,
    );
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              badgeCount > 0
                  ? Badge.count(count: badgeCount, child: iconWidget)
                  : iconWidget,
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: iconColor ?? scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
