import 'dart:async';
import 'package:flutter/foundation.dart';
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

@immutable
class ShopfrontShopState {
  const ShopfrontShopState({
    this.shop,
    this.offers,
    this.loading = false,
    this.error,
    this.unavailable = false,
    this.unavailableMessage = '该店铺已关闭或暂未营业',
  });

  final StorefrontShop? shop;
  final ShopOffers? offers;
  final bool loading;
  final String? error;
  final bool unavailable;
  final String unavailableMessage;

  @override
  bool operator ==(Object other) =>
      other is ShopfrontShopState &&
      other.shop == shop &&
      other.offers == offers &&
      other.loading == loading &&
      other.error == error &&
      other.unavailable == unavailable &&
      other.unavailableMessage == unavailableMessage;

  @override
  int get hashCode => Object.hash(
    shop,
    offers,
    loading,
    error,
    unavailable,
    unavailableMessage,
  );
}

@immutable
class ShopfrontQueryState {
  const ShopfrontQueryState({
    this.sort = StorefrontSort.latest,
    this.keyword,
    this.filter = StorefrontFilter.empty,
  });

  final StorefrontSort sort;
  final String? keyword;
  final StorefrontFilter filter;

  @override
  bool operator ==(Object other) =>
      other is ShopfrontQueryState &&
      other.sort == sort &&
      other.keyword == keyword &&
      other.filter == filter;

  @override
  int get hashCode => Object.hash(sort, keyword, filter);
}

class ShopfrontViewModel extends StorefrontCatalogViewModel {
  ShopfrontViewModel(
    super.repository, {
    required this.merchantId,
    super.session,
    StorefrontShop? initialShop,
    ShopOffers? initialOffers,
    this.demo = false,
  }) : _shopStateNotifier = ValueNotifier(
         ShopfrontShopState(shop: initialShop, offers: initialOffers),
       );

  final int merchantId;
  final bool demo;

  @override
  String? get catalogMerchantId => '$merchantId';

  final ValueNotifier<ShopfrontShopState> _shopStateNotifier;
  final ValueNotifier<bool> _contactingNotifier = ValueNotifier(false);
  final ValueNotifier<ShopfrontQueryState> _queryNotifier = ValueNotifier(
    const ShopfrontQueryState(),
  );
  int _shopRev = 0;

  ValueListenable<ShopfrontShopState> get shopStateListenable =>
      _shopStateNotifier;
  ValueListenable<bool> get contactingListenable => _contactingNotifier;
  ValueListenable<ShopfrontQueryState> get queryListenable => _queryNotifier;

  StorefrontShop? get shop => _shopStateNotifier.value.shop;
  ShopOffers? get offers => _shopStateNotifier.value.offers;
  bool get shopLoading => _shopStateNotifier.value.loading;
  String? get shopError => _shopStateNotifier.value.error;
  bool get shopUnavailable => _shopStateNotifier.value.unavailable;
  String get shopUnavailableMessage =>
      _shopStateNotifier.value.unavailableMessage;
  bool get contacting => _contactingNotifier.value;

  void _syncQuery() {
    if (isClosed) return;
    final next = ShopfrontQueryState(
      sort: sort,
      keyword: keyword,
      filter: filter,
    );
    if (_queryNotifier.value != next) {
      _queryNotifier.value = next;
    }
  }

  @override
  Future<void> selectSort(StorefrontSort next) {
    final future = super.selectSort(next);
    _syncQuery();
    return future;
  }

  @override
  Future<void> applyKeyword(String raw) {
    final future = super.applyKeyword(raw);
    _syncQuery();
    return future;
  }

  @override
  Future<void> applyFilter(StorefrontFilter next) {
    final future = super.applyFilter(next);
    _syncQuery();
    return future;
  }

  Future<void> initialize() async {
    await Future.wait([loadShop(), refresh()]);
  }

  Future<void> refreshAll() async {
    await Future.wait([loadShop(), refresh()]);
  }

  Future<void> loadShop() async {
    if (isClosed) return;
    final rev = ++_shopRev;
    var nextShop = shop;
    var nextOffers = offers;
    String? nextError;
    var nextUnavailable = false;
    var nextUnavailableMessage = shopUnavailableMessage;
    _shopStateNotifier.value = ShopfrontShopState(
      shop: nextShop,
      offers: nextOffers,
      loading: true,
      error: null,
      unavailable: false,
      unavailableMessage: nextUnavailableMessage,
    );
    try {
      final offersFuture = repository
          .shopOffers(merchantId)
          .catchError((_) => null);
      final loadedShop = await repository.getShop('$merchantId');
      final loadedOffers = await offersFuture;
      if (isClosed || rev != _shopRev) return;
      if (loadedShop == null) {
        nextUnavailable = true;
        nextUnavailableMessage = '该店铺已关闭或暂未营业';
      } else {
        nextShop = loadedShop;
        if (loadedOffers != null) {
          nextOffers = loadedOffers;
        }
      }
    } on ApiException catch (e) {
      if (isClosed || rev != _shopRev) return;
      if (e.statusCode == 404) {
        nextUnavailable = true;
        nextUnavailableMessage = '该店铺已关闭或暂未营业';
      } else if (e.statusCode == 403) {
        nextUnavailable = true;
        final msg = e.message.trim();
        nextUnavailableMessage = msg.isNotEmpty ? msg : '店铺暂不可访问';
      } else {
        nextError = formatUserError(e, fallback: '加载店铺信息失败，请稍后重试');
      }
    } catch (e) {
      if (isClosed || rev != _shopRev) return;
      nextError = formatUserError(e, fallback: '加载店铺信息失败，请稍后重试');
    } finally {
      if (!isClosed && rev == _shopRev) {
        _shopStateNotifier.value = ShopfrontShopState(
          shop: nextShop,
          offers: nextOffers,
          loading: false,
          error: nextError,
          unavailable: nextUnavailable,
          unavailableMessage: nextUnavailableMessage,
        );
      }
    }
  }

  Future<ShopContactTarget?> contact() async {
    if (isClosed || contacting || !isLoggedIn || demo || merchantId <= 0) {
      return null;
    }
    _contactingNotifier.value = true;
    try {
      return await repository.shopContact(merchantId);
    } finally {
      if (!isClosed) {
        _contactingNotifier.value = false;
      }
    }
  }

  @override
  void dispose() {
    _shopStateNotifier.dispose();
    _contactingNotifier.dispose();
    _queryNotifier.dispose();
    super.dispose();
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
    final model = widget.model;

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
            : ValueListenableBuilder<ShopfrontShopState>(
                valueListenable: model.shopStateListenable,
                builder: (context, shopState, _) {
                  final shopTitle =
                      shopState.shop != null &&
                          shopState.shop!.displayName.isNotEmpty
                      ? shopState.shop!.displayName
                      : '店铺主页';
                  return Text(
                    shopTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  );
                },
              ),
        actions: [
          if (_catalogController.searching)
            TextButton(onPressed: _closeSearch, child: const Text('取消'))
          else
            ValueListenableBuilder<ShopfrontShopState>(
              valueListenable: model.shopStateListenable,
              builder: (context, shopState, _) {
                final canSearch =
                    !shopState.unavailable &&
                    !(shopState.error != null && shopState.shop == null);
                if (!canSearch) return const SizedBox.shrink();
                return IconButton(
                  key: const ValueKey('shopfront-search-trigger'),
                  tooltip: '搜索店内商品',
                  onPressed: () => setState(_catalogController.openSearch),
                  icon: const Icon(Icons.search_rounded),
                );
              },
            ),
        ],
      ),
      body: _buildBody(context, theme, scheme, model),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    ShopfrontViewModel model,
  ) {
    return ValueListenableBuilder<ShopfrontShopState>(
      valueListenable: model.shopStateListenable,
      builder: (context, shopState, contentShell) {
        if (shopState.unavailable) {
          return StatePanel(
            key: const ValueKey('shopfront-unavailable'),
            icon: Icons.store_mall_directory_outlined,
            message: shopState.unavailableMessage,
            actionLabel: '返回',
            action: Navigator.of(context).canPop()
                ? () => Navigator.of(context).maybePop()
                : null,
          );
        }

        if (shopState.loading && shopState.shop == null) {
          return _buildLoadingSkeleton();
        }

        if (shopState.error != null && shopState.shop == null) {
          return StatePanel(
            key: const ValueKey('shopfront-error'),
            message: shopState.error!,
            action: model.refreshAll,
          );
        }

        return contentShell!;
      },
      child: _buildContentShell(theme, scheme, model),
    );
  }

  Widget _buildContentShell(
    ThemeData theme,
    ColorScheme scheme,
    ShopfrontViewModel model,
  ) {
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

              return CustomScrollView(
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
                      child: ValueListenableBuilder<ShopfrontShopState>(
                        valueListenable: model.shopStateListenable,
                        builder: (context, shopState, _) =>
                            _buildMerchantHeader(
                              theme,
                              scheme,
                              model,
                              shopState,
                            ),
                      ),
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
                      child: ValueListenableBuilder<ShopfrontQueryState>(
                        valueListenable: model.queryListenable,
                        builder: (context, query, _) =>
                            _buildFilterToolbar(theme, scheme, model, query),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: model,
                    builder: (context, _) {
                      if (model.loading && model.items.isEmpty) {
                        return ShimmerSweep(
                          child: StorefrontCatalogSkeletonSliver(
                            metrics: metrics,
                            topPadding: 4,
                            skeletonHeight: 240,
                          ),
                        );
                      }
                      if (model.error != null && model.items.isEmpty) {
                        return SliverFillRemaining(
                          hasScrollBody: false,
                          child: StatePanel(
                            key: const ValueKey('shopfront-catalog-error'),
                            message: model.error!,
                            action: model.refresh,
                          ),
                        );
                      }
                      if (model.items.isEmpty) {
                        return SliverFillRemaining(
                          hasScrollBody: false,
                          child: StatePanel(
                            key: const ValueKey('shopfront-empty'),
                            icon: Icons.storefront_outlined,
                            message: model.keyword != null
                                ? '未找到与“${model.keyword}”相关的店内商品'
                                : model.filter.isNotEmpty
                                ? '当前没有符合筛选条件的店内商品'
                                : '该店铺暂未上架商品',
                            actionLabel: model.keyword != null
                                ? '清除搜索'
                                : '重置筛选',
                            action: model.keyword != null
                                ? _clearKeyword
                                : (model.filter.isNotEmpty
                                      ? model.resetFilters
                                      : null),
                          ),
                        );
                      }
                      return StorefrontCatalogGridSliver(
                        metrics: metrics,
                        items: model.items,
                        images: widget.images,
                        onOpenProduct: widget.onOpenProduct,
                        topPadding: 4,
                        showMerchant: false,
                      );
                    },
                  ),
                  ListenableBuilder(
                    listenable: model,
                    builder: (context, _) {
                      if (model.items.isEmpty ||
                          (!model.loading && model.error == null)) {
                        return const SliverToBoxAdapter(
                          child: SizedBox.shrink(),
                        );
                      }
                      return StorefrontCatalogFooterSliver(
                        loading: model.loading,
                        error: model.error,
                        onRetry: model.loadNext,
                      );
                    },
                  ),
                ],
              );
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
    ShopfrontShopState shopState,
  ) {
    final shop = shopState.shop;
    final shopName = shop != null && shop.displayName.isNotEmpty
        ? shop.displayName
        : '官方认证店铺';
    final summary = shop != null && shop.summary.isNotEmpty
        ? shop.summary
        : '官方认证周边店铺';
    final offers = shopState.offers;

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
                    ValueListenableBuilder<bool>(
                      valueListenable: model.contactingListenable,
                      builder: (context, contacting, _) =>
                          FilledButton.tonalIcon(
                            key: const ValueKey('shopfront-contact-button'),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            onPressed: contacting ? null : _contactSeller,
                            icon: const Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 15,
                            ),
                            label: const Text('联系店主'),
                          ),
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
    ShopfrontQueryState query,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (query.keyword != null)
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
                      '搜索：${query.keyword}',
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
                  sort: query.sort,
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
              filter: query.filter,
              onPressed: _openFilterSheet,
            ),
          ],
        ),
        StorefrontActiveFilterBar(
          filter: query.filter,
          onChanged: model.applyFilter,
          onReset: model.resetFilters,
          padding: const EdgeInsets.only(top: 4),
        ),
      ],
    );
  }
}
