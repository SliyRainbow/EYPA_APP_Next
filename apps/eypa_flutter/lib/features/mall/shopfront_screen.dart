import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import 'storefront_catalog_view_model.dart';
import 'storefront_catalog_widgets.dart';
import 'storefront_filter_sheet.dart';
import 'storefront_seller_helpers.dart';

class ShopfrontViewModel extends StorefrontCatalogViewModel {
  ShopfrontViewModel(
    super.repository, {
    required this.merchantId,
    super.session,
    StorefrontShop? initialShop,
    ShopOffers? initialOffers,
    this.demo = false,
  }) : shop = initialShop,
       offers = initialOffers;

  final int merchantId;
  final bool demo;

  @override
  String? get catalogMerchantId => '$merchantId';

  StorefrontShop? shop;
  ShopOffers? offers;
  bool shopLoading = false;
  String? shopError;
  bool shopUnavailable = false;
  String shopUnavailableMessage = '该店铺已关闭或暂未营业';
  bool contacting = false;
  int _shopRev = 0;

  Future<void> initialize() async {
    await Future.wait([loadShop(), refresh()]);
  }

  Future<void> refreshAll() async {
    await Future.wait([loadShop(), refresh()]);
  }

  Future<void> loadShop() async {
    if (isClosed) return;
    final rev = ++_shopRev;
    shopLoading = true;
    shopError = null;
    shopUnavailable = false;
    notifyListeners();
    try {
      final offersFuture = repository
          .shopOffers(merchantId)
          .catchError((_) => null);
      final loadedShop = await repository.getShop('$merchantId');
      final loadedOffers = await offersFuture;
      if (isClosed || rev != _shopRev) return;
      if (loadedShop == null) {
        shopUnavailable = true;
        shopUnavailableMessage = '该店铺已关闭或暂未营业';
      } else {
        shop = loadedShop;
        if (loadedOffers != null) {
          offers = loadedOffers;
        }
      }
    } on ApiException catch (e) {
      if (isClosed || rev != _shopRev) return;
      if (e.statusCode == 404) {
        shopUnavailable = true;
        shopUnavailableMessage = '该店铺已关闭或暂未营业';
      } else if (e.statusCode == 403) {
        shopUnavailable = true;
        final msg = e.message.trim();
        shopUnavailableMessage = msg.isNotEmpty ? msg : '店铺暂不可访问';
      } else {
        shopError = formatUserError(e, fallback: '加载店铺信息失败，请稍后重试');
      }
    } catch (e) {
      if (isClosed || rev != _shopRev) return;
      shopError = formatUserError(e, fallback: '加载店铺信息失败，请稍后重试');
    } finally {
      if (!isClosed && rev == _shopRev) {
        shopLoading = false;
        notifyListeners();
      }
    }
  }

  Future<ShopContactTarget?> contact() async {
    if (isClosed || contacting || !isLoggedIn || demo || merchantId <= 0) {
      return null;
    }
    contacting = true;
    notifyListeners();
    try {
      return await repository.shopContact(merchantId);
    } finally {
      if (!isClosed) {
        contacting = false;
        notifyListeners();
      }
    }
  }
}

class ShopfrontScreen extends StatefulWidget {
  const ShopfrontScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onOpenProduct,
    this.onLogin,
    this.onContactSeller,
  });

  final ShopfrontViewModel model;
  final MediaImageCache images;
  final ValueChanged<StorefrontProduct> onOpenProduct;
  final VoidCallback? onLogin;
  final void Function(int userId, String name, String avatar)? onContactSeller;

  @override
  State<ShopfrontScreen> createState() => _ShopfrontScreenState();
}

class _ShopfrontScreenState extends State<ShopfrontScreen> {
  late final StorefrontSearchScrollController _catalogController;

  @override
  void initState() {
    super.initState();
    _catalogController = StorefrontSearchScrollController(
      onLoadMore: widget.model.loadNext,
      onApplyKeyword: widget.model.applyKeyword,
    );
    unawaited(widget.model.initialize());
  }

  @override
  void dispose() {
    _catalogController.dispose();
    widget.model.dispose();
    super.dispose();
  }

  void _closeSearch() {
    setState(_catalogController.closeSearch);
  }

  void _clearKeyword() {
    _catalogController.clearKeyword();
  }

  Future<void> _openFilterSheet() async {
    final result = await showStorefrontFilterSheet(
      context,
      initial: widget.model.filter,
    );
    if (!mounted || result == null) return;
    unawaited(widget.model.applyFilter(result));
  }

  Future<void> _contactSeller() {
    final model = widget.model;
    return contactStorefrontSeller(
      context: context,
      contacting: model.contacting,
      demo: model.demo,
      isLoggedIn: model.isLoggedIn,
      loadContact: model.contact,
      onContactSeller: widget.onContactSeller,
      onLogin: widget.onLogin,
      resolveLabel: (target) => target.displayName.isNotEmpty
          ? target.displayName
          : (target.shopName.isNotEmpty
                ? target.shopName
                : (model.shop?.displayName ?? '店铺客服')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final model = widget.model;
        final shopTitle =
            model.shop != null && model.shop!.displayName.isNotEmpty
            ? model.shop!.displayName
            : '店铺主页';
        final canSearch =
            !model.shopUnavailable &&
            !(model.shopError != null && model.shop == null);

        return Scaffold(
          appBar: AppBar(
            titleSpacing: _catalogController.searching ? 8 : null,
            title: _catalogController.searching
                ? SearchBar(
                    key: const ValueKey('shopfront-search-bar'),
                    controller: _catalogController.searchController,
                    autoFocus: true,
                    hintText: '搜索店内商品…',
                    constraints: const BoxConstraints(minHeight: 42),
                    leading: const Icon(Icons.search, size: 19),
                    onChanged: _catalogController.onSearchChanged,
                    onSubmitted: model.applyKeyword,
                  )
                : Text(shopTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if (_catalogController.searching)
                TextButton(onPressed: _closeSearch, child: const Text('取消'))
              else if (canSearch)
                IconButton(
                  key: const ValueKey('shopfront-search-trigger'),
                  tooltip: '搜索店内商品',
                  onPressed: () => setState(_catalogController.openSearch),
                  icon: const Icon(Icons.search_rounded),
                ),
            ],
          ),
          body: _buildBody(context, theme, scheme, model),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    ShopfrontViewModel model,
  ) {
    if (model.shopUnavailable) {
      return StatePanel(
        key: const ValueKey('shopfront-unavailable'),
        icon: Icons.store_mall_directory_outlined,
        message: model.shopUnavailableMessage,
        actionLabel: '返回',
        action: Navigator.of(context).canPop()
            ? () => Navigator.of(context).maybePop()
            : null,
      );
    }

    if (model.shopLoading && model.shop == null) {
      return _buildLoadingSkeleton();
    }

    if (model.shopError != null && model.shop == null) {
      return StatePanel(
        key: const ValueKey('shopfront-error'),
        message: model.shopError!,
        action: model.refreshAll,
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1160),
        child: RefreshIndicator(
          onRefresh: model.refreshAll,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final metrics = StorefrontGridMetrics.resolve(
                width: constraints.maxWidth,
                textScale: MediaQuery.textScalerOf(context).scale(1),
                narrowHorizontalPadding: 12.0,
                baseInfoHeight: 78.0,
                textScaleInfoFactor: 48.0,
              );

              final showCatalogSkeleton = model.loading && model.items.isEmpty;
              final scrollView = CustomScrollView(
                controller: _catalogController.scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        metrics.horizontalPadding,
                        10,
                        metrics.horizontalPadding,
                        8,
                      ),
                      child: _buildMerchantHeader(theme, scheme, model),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        metrics.horizontalPadding,
                        2,
                        metrics.horizontalPadding,
                        6,
                      ),
                      child: _buildFilterToolbar(theme, scheme, model),
                    ),
                  ),
                  if (showCatalogSkeleton)
                    StorefrontCatalogSkeletonSliver(
                      metrics: metrics,
                      topPadding: 4,
                      skeletonHeight: 240,
                    )
                  else if (model.error != null && model.items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: StatePanel(
                        key: const ValueKey('shopfront-catalog-error'),
                        message: model.error!,
                        action: model.refresh,
                      ),
                    )
                  else if (model.items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: StatePanel(
                        key: const ValueKey('shopfront-empty'),
                        icon: Icons.storefront_outlined,
                        message: model.keyword != null
                            ? '未找到与“${model.keyword}”相关的店内商品'
                            : model.filter.isNotEmpty
                            ? '当前没有符合筛选条件的店内商品'
                            : '该店铺暂未上架商品',
                        actionLabel: model.keyword != null ? '清除搜索' : '重置筛选',
                        action: model.keyword != null
                            ? _clearKeyword
                            : (model.filter.isNotEmpty
                                  ? model.resetFilters
                                  : null),
                      ),
                    )
                  else ...[
                    StorefrontCatalogGridSliver(
                      metrics: metrics,
                      items: model.items,
                      images: widget.images,
                      onOpenProduct: widget.onOpenProduct,
                      topPadding: 4,
                      showMerchant: false,
                    ),
                    if (model.loading || model.error != null)
                      StorefrontCatalogFooterSliver(
                        loading: model.loading,
                        error: model.error,
                        onRetry: model.loadNext,
                      ),
                  ],
                ],
              );
              return showCatalogSkeleton
                  ? ShimmerSweep(child: scrollView)
                  : scrollView;
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton() {
    return ShimmerSweep(
      child: ListView(
        key: const ValueKey('shopfront-loading'),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          const SkeletonBlock(height: 112, radius: 18),
          const SizedBox(height: 14),
          const SkeletonBlock(height: 36, radius: 12),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.72,
            ),
            itemCount: 4,
            itemBuilder: (_, _) => const SkeletonBlock(height: 240, radius: 16),
          ),
        ],
      ),
    );
  }

  Widget _buildMerchantHeader(
    ThemeData theme,
    ColorScheme scheme,
    ShopfrontViewModel model,
  ) {
    final shop = model.shop;
    final shopName = shop != null && shop.displayName.isNotEmpty
        ? shop.displayName
        : '官方认证店铺';
    final summary = shop != null && shop.summary.isNotEmpty
        ? shop.summary
        : '官方认证周边店铺';
    final offers = model.offers;

    return DecoratedBox(
      key: const ValueKey('shopfront-header'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        margin: EdgeInsets.zero,
        shape: AppTheme.cardShapeOf(scheme, radius: 18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UserAvatar(
                    source: shop?.avatarUrl ?? '',
                    images: widget.images,
                    size: 52,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shopName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          summary,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onContactSeller != null &&
                      model.merchantId > 0) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      key: const ValueKey('shopfront-contact-button'),
                      style: FilledButton.styleFrom(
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
                  ],
                ],
              ),
              if (offers != null) ...[
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StorefrontOfferPill(
                      text: offers.shippingLabel,
                      icon: Icons.local_shipping_outlined,
                    ),
                    for (final tier in offers.spendTiers)
                      StorefrontOfferPill(
                        text: '满¥${tier.threshold}减¥${tier.discount}',
                        highlight: true,
                      ),
                  ],
                ),
                if (offers.spendTiers.isNotEmpty &&
                    offers.spendDiscountEndsAt.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '满减活动截止：${offers.spendDiscountEndsAt}',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterToolbar(
    ThemeData theme,
    ColorScheme scheme,
    ShopfrontViewModel model,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.keyword != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '搜索：${model.keyword}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('shopfront-keyword-clear'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                    ),
                    onPressed: _clearKeyword,
                    child: const Text('清除'),
                  ),
                ],
              ),
            ),
          ),
        Text(
          '全部商品',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: StorefrontSortControls(
                  sort: model.sort,
                  onSelectSort: model.selectSort,
                  onTogglePriceSort: model.togglePriceSort,
                  latestKey: const ValueKey('shopfront-sort-latest'),
                  salesKey: const ValueKey('shopfront-sort-sales'),
                  ratingKey: const ValueKey('shopfront-sort-rating'),
                  priceKey: const ValueKey('shopfront-sort-price'),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Container(
              height: 18,
              width: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(width: 4),
            StorefrontFilterButton(
              key: const ValueKey('shopfront-filter-button'),
              filter: model.filter,
              onPressed: _openFilterSheet,
            ),
          ],
        ),
        StorefrontActiveFilterBar(
          filter: model.filter,
          onChanged: model.applyFilter,
          onReset: model.resetFilters,
          padding: const EdgeInsets.only(top: 4),
        ),
      ],
    );
  }
}
