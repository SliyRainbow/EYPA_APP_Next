import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/network/api_client.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/repositories/commerce_repository.dart';
import 'storefront_filter_sheet.dart';
import 'storefront_product_card.dart';

class ShopfrontViewModel extends PagedListViewModel<StorefrontProduct> {
  ShopfrontViewModel(
    CommerceRepository repository, {
    required int merchantId,
    Session? session,
    StorefrontShop? initialShop,
    ShopOffers? initialOffers,
    bool demo = false,
  }) : this._(
         _ShopfrontQuery(repository, merchantId: merchantId),
         merchantId: merchantId,
         session: session,
         initialShop: initialShop,
         initialOffers: initialOffers,
         demo: demo,
       );

  ShopfrontViewModel._(
    this._query, {
    required this.merchantId,
    this.session,
    StorefrontShop? initialShop,
    ShopOffers? initialOffers,
    this.demo = false,
  }) : shop = initialShop,
       offers = initialOffers,
       super(_query.fetch, (item) => item.id);

  final _ShopfrontQuery _query;
  final int merchantId;
  final Session? session;
  final bool demo;

  CommerceRepository get repository => _query.repository;
  StorefrontSort get sort => _query.sort;
  String? get keyword => _query.keyword;
  StorefrontFilter get filter => _query.filter;
  bool get isLoggedIn => session?.isLoggedIn ?? false;

  StorefrontShop? shop;
  ShopOffers? offers;
  bool shopLoading = false;
  String? shopError;
  bool shopUnavailable = false;
  String shopUnavailableMessage = '该店铺已关闭或暂未营业';
  bool contacting = false;
  bool _closed = false;
  int _shopRev = 0;

  Future<void> initialize() async {
    await Future.wait([loadShop(), refresh()]);
  }

  Future<void> refreshAll() async {
    await Future.wait([loadShop(), refresh()]);
  }

  Future<void> loadShop() async {
    if (_closed) return;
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
      if (_closed || rev != _shopRev) return;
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
      if (_closed || rev != _shopRev) return;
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
      if (_closed || rev != _shopRev) return;
      shopError = formatUserError(e, fallback: '加载店铺信息失败，请稍后重试');
    } finally {
      if (!_closed && rev == _shopRev) {
        shopLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectSort(StorefrontSort next) {
    if (_closed || _query.sort == next) return Future.value();
    _query.sort = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> togglePriceSort() {
    final next = sort == StorefrontSort.priceAsc
        ? StorefrontSort.priceDesc
        : StorefrontSort.priceAsc;
    return selectSort(next);
  }

  Future<void> applyKeyword(String raw) {
    if (_closed) return Future.value();
    final trimmed = raw.trim();
    final next = trimmed.isEmpty ? null : trimmed;
    if (_query.keyword == next) return Future.value();
    _query.keyword = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> applyFilter(StorefrontFilter next) {
    if (_closed || _query.filter == next) return Future.value();
    _query.filter = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> resetFilters() => applyFilter(StorefrontFilter.empty);

  Future<ShopContactTarget?> contact() async {
    if (_closed || contacting || !isLoggedIn || demo || merchantId <= 0) {
      return null;
    }
    contacting = true;
    notifyListeners();
    try {
      return await repository.shopContact(merchantId);
    } finally {
      if (!_closed) {
        contacting = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

class _ShopfrontQuery {
  _ShopfrontQuery(this.repository, {required this.merchantId});
  final CommerceRepository repository;
  final int merchantId;
  String? keyword;
  StorefrontSort sort = StorefrontSort.latest;
  StorefrontFilter filter = StorefrontFilter.empty;

  Future<PageSlice<StorefrontProduct>> fetch(int page) => repository.products(
    page,
    merchantId: '$merchantId',
    keyword: keyword,
    sort: sort,
    currencyType: filter.currencyType,
    minPrice: filter.minPrice,
    maxPrice: filter.maxPrice,
    inStockOnly: filter.inStockOnly,
  );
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
  final _search = TextEditingController();
  final _scrollController = ScrollController();
  bool _searching = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    unawaited(widget.model.initialize());
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 420) {
      unawaited(widget.model.loadNext());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollController.dispose();
    _search.dispose();
    widget.model.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(widget.model.applyKeyword(value));
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _search.clear();
    unawaited(widget.model.applyKeyword(''));
    setState(() => _searching = false);
  }

  void _clearKeyword() {
    _debounce?.cancel();
    _search.clear();
    unawaited(widget.model.applyKeyword(''));
  }

  Future<void> _openFilterSheet() async {
    final result = await showStorefrontFilterSheet(
      context,
      initial: widget.model.filter,
    );
    if (!mounted || result == null) return;
    unawaited(widget.model.applyFilter(result));
  }

  Future<void> _contactSeller() async {
    final callback = widget.onContactSeller;
    final model = widget.model;
    if (callback == null || model.contacting) return;
    if (model.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!model.isLoggedIn) {
      widget.onLogin?.call();
      return;
    }
    try {
      final target = await model.contact();
      if (!mounted || target == null) return;
      final label = target.displayName.isNotEmpty
          ? target.displayName
          : (target.shopName.isNotEmpty
                ? target.shopName
                : (model.shop?.displayName ?? '店铺客服'));
      callback(target.userId, label, target.avatarUrl);
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '联系客服失败，请稍后重试')),
        ),
      );
    }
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
            titleSpacing: _searching ? 8 : null,
            title: _searching
                ? SearchBar(
                    key: const ValueKey('shopfront-search-bar'),
                    controller: _search,
                    autoFocus: true,
                    hintText: '搜索店内商品…',
                    constraints: const BoxConstraints(minHeight: 42),
                    leading: const Icon(Icons.search, size: 19),
                    onChanged: _onSearchChanged,
                    onSubmitted: model.applyKeyword,
                  )
                : Text(shopTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if (_searching)
                TextButton(onPressed: _closeSearch, child: const Text('取消'))
              else if (canSearch)
                IconButton(
                  key: const ValueKey('shopfront-search-trigger'),
                  tooltip: '搜索店内商品',
                  onPressed: () => setState(() => _searching = true),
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
              final width = constraints.maxWidth;
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final cols = width >= 960
                  ? 4
                  : width >= 640
                  ? 3
                  : (width < 340 && textScale > 1.6 ? 1 : 2);
              final horizontalPadding = width > 640 ? 20.0 : 12.0;
              final spacing = width > 640 ? 14.0 : 9.0;
              final cardWidth =
                  (width - horizontalPadding * 2 - spacing * (cols - 1)) / cols;
              // 1:1 square image + title (2 lines) + price row (merchant row hidden)
              final infoHeight =
                  78.0 + (textScale - 1.0).clamp(0.0, 1.2) * 48.0;
              final mainAxisExtent = cardWidth + infoHeight;

              return CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        10,
                        horizontalPadding,
                        8,
                      ),
                      child: _buildMerchantHeader(theme, scheme, model),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        2,
                        horizontalPadding,
                        6,
                      ),
                      child: _buildFilterToolbar(theme, scheme, model),
                    ),
                  ),
                  if (model.loading && model.items.isEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        4,
                        horizontalPadding,
                        24,
                      ),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: spacing,
                          crossAxisSpacing: spacing,
                          mainAxisExtent: mainAxisExtent,
                        ),
                        itemCount: cols * 2,
                        itemBuilder: (_, _) => const ShimmerSweep(
                          child: SkeletonBlock(height: 240, radius: 16),
                        ),
                      ),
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
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        4,
                        horizontalPadding,
                        24,
                      ),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: spacing,
                          crossAxisSpacing: spacing,
                          mainAxisExtent: mainAxisExtent,
                        ),
                        itemCount: model.items.length,
                        itemBuilder: (context, index) {
                          final product = model.items[index];
                          return StorefrontProductCard(
                            product: product,
                            images: widget.images,
                            showMerchant: false,
                            onTap: () => widget.onOpenProduct(product),
                          );
                        },
                      ),
                    ),
                    if (model.loading || model.error != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Center(
                            child: model.error != null
                                ? TextButton.icon(
                                    onPressed: model.loadNext,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('加载失败，点击重试'),
                                  )
                                : const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton() {
    return ListView(
      key: const ValueKey('shopfront-loading'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        const ShimmerSweep(child: SkeletonBlock(height: 112, radius: 18)),
        const SizedBox(height: 14),
        const ShimmerSweep(child: SkeletonBlock(height: 36, radius: 12)),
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
          itemBuilder: (_, _) =>
              const ShimmerSweep(child: SkeletonBlock(height: 240, radius: 16)),
        ),
      ],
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
                    _offerPill(
                      scheme,
                      offers.shippingLabel,
                      icon: Icons.local_shipping_outlined,
                    ),
                    for (final tier in offers.spendTiers)
                      _offerPill(
                        scheme,
                        '满¥${tier.threshold}减¥${tier.discount}',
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

  Widget _offerPill(
    ColorScheme scheme,
    String text, {
    IconData? icon,
    bool highlight = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: highlight
          ? scheme.primaryContainer.withValues(alpha: 0.72)
          : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(
            icon,
            size: 13,
            color: highlight
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: highlight
                  ? scheme.onPrimaryContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _sortButton(
    ColorScheme scheme, {
    required Key key,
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

  Widget _buildFilterToolbar(
    ThemeData theme,
    ColorScheme scheme,
    ShopfrontViewModel model,
  ) {
    final priceSorted =
        model.sort == StorefrontSort.priceAsc ||
        model.sort == StorefrontSort.priceDesc;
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
                child: Row(
                  children: [
                    _sortButton(
                      scheme,
                      key: const ValueKey('shopfront-sort-latest'),
                      label: '最新',
                      selected: model.sort == StorefrontSort.latest,
                      onPressed: () => model.selectSort(StorefrontSort.latest),
                    ),
                    _sortButton(
                      scheme,
                      key: const ValueKey('shopfront-sort-sales'),
                      label: '销量',
                      selected: model.sort == StorefrontSort.salesDesc,
                      onPressed: () =>
                          model.selectSort(StorefrontSort.salesDesc),
                    ),
                    _sortButton(
                      scheme,
                      key: const ValueKey('shopfront-sort-rating'),
                      label: '好评',
                      selected: model.sort == StorefrontSort.ratingDesc,
                      onPressed: () =>
                          model.selectSort(StorefrontSort.ratingDesc),
                    ),
                    TextButton(
                      key: const ValueKey('shopfront-sort-price'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 32),
                        foregroundColor: priceSorted
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      onPressed: model.togglePriceSort,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '价格',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: priceSorted
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          Icon(
                            model.sort == StorefrontSort.priceAsc
                                ? Icons.arrow_upward_rounded
                                : model.sort == StorefrontSort.priceDesc
                                ? Icons.arrow_downward_rounded
                                : Icons.unfold_more_rounded,
                            size: 14,
                          ),
                        ],
                      ),
                    ),
                  ],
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
