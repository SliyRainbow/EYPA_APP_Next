import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/repositories/commerce_repository.dart';

class MallViewModel extends PagedListViewModel<StorefrontProduct> {
  MallViewModel(CommerceRepository repository, {Session? session})
    : this._(_MallQuery(repository), session: session);

  MallViewModel._(this._query, {this.session})
    : super(_query.fetch, (item) => item.id);

  final _MallQuery _query;
  CommerceRepository get repository => _query.repository;
  final Session? session;

  List<ProductCategory> categories = const [];
  StorefrontDiscovery discovery = StorefrontDiscovery();
  List<String> suggestions = const [];
  int? selectedRootCategoryId;
  bool _closed = false, _metaLoaded = false;
  int _suggestRev = 0;

  int? get categoryId => _query.categoryId;
  StorefrontSort get sort => _query.sort;
  String? get keyword => _query.keyword;
  bool get isLoggedIn => session?.isLoggedIn ?? false;

  List<ProductCategory> get rootCategories =>
      categories.where((c) => c.parentId == null).toList(growable: false);

  List<ProductCategory> get activeChildCategories {
    final rootId = selectedRootCategoryId;
    if (rootId == null) return const [];
    return categories
        .where((c) => c.parentId == rootId)
        .toList(growable: false);
  }

  Future<void> initialize() async {
    await Future.wait([refresh(), loadMetadata()]);
  }

  Future<void> loadMetadata() async {
    if (_closed || _metaLoaded) return;
    _metaLoaded = true;
    try {
      final results = await Future.wait<Object>([
        repository.categories().catchError((_) => const <ProductCategory>[]),
        repository.discovery().catchError((_) => StorefrontDiscovery()),
      ]);
      if (_closed) return;
      categories = List.unmodifiable(results[0] as List<ProductCategory>);
      discovery = results[1] as StorefrontDiscovery;
      notifyListeners();
    } catch (_) {
      _metaLoaded = false;
    }
  }

  Future<void> selectRootCategory(int? rootId) {
    if (_closed) return Future.value();
    if (selectedRootCategoryId == rootId && _query.categoryId == rootId) {
      return Future.value();
    }
    selectedRootCategoryId = rootId;
    _query.categoryId = rootId;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> selectChildCategory(int? childId) {
    if (_closed) return Future.value();
    final effective = childId ?? selectedRootCategoryId;
    if (_query.categoryId == effective) return Future.value();
    _query.categoryId = effective;
    notifyListeners();
    return refresh(discard: true);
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

  Future<void> updateSuggestions(String raw) async {
    if (_closed) return;
    final trimmed = raw.trim();
    final rev = ++_suggestRev;
    if (trimmed.isEmpty) {
      if (suggestions.isNotEmpty) {
        suggestions = const [];
        notifyListeners();
      }
      return;
    }
    try {
      final loaded = await repository.searchSuggestions(trimmed);
      if (_closed || rev != _suggestRev) return;
      suggestions = List.unmodifiable(loaded);
      notifyListeners();
    } catch (_) {}
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

class _MallQuery {
  _MallQuery(this.repository);
  final CommerceRepository repository;
  int? categoryId;
  String? keyword;
  StorefrontSort sort = StorefrontSort.latest;

  Future<PageSlice<StorefrontProduct>> fetch(int page) => repository.products(
    page,
    categoryId: categoryId,
    keyword: keyword,
    sort: sort,
  );
}

class MallScreen extends StatefulWidget {
  const MallScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onOpenProduct,
    required this.onOpenCart,
    required this.onOpenOrders,
  });

  final MallViewModel model;
  final MediaImageCache images;
  final ValueChanged<StorefrontProduct> onOpenProduct;
  final VoidCallback onOpenCart;
  final VoidCallback onOpenOrders;

  @override
  State<MallScreen> createState() => _MallScreenState();
}

class _MallScreenState extends State<MallScreen> {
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
      unawaited(widget.model.updateSuggestions(value));
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _search.clear();
    unawaited(widget.model.updateSuggestions(''));
    unawaited(widget.model.applyKeyword(''));
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final model = widget.model;
        final roots = model.rootCategories;
        final children = model.activeChildCategories;
        final showPromotions =
            !_searching &&
            model.categoryId == null &&
            model.keyword == null &&
            model.discovery.promotions.isNotEmpty;

        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            titleSpacing: 16,
            title: _searching
                ? SearchBar(
                    key: const ValueKey('mall-search-bar'),
                    controller: _search,
                    autoFocus: true,
                    hintText: '搜索手办、色纸、立牌周边…',
                    constraints: const BoxConstraints(minHeight: 42),
                    leading: const Icon(Icons.search, size: 19),
                    onChanged: _onSearchChanged,
                    onSubmitted: model.applyKeyword,
                  )
                : Row(
                    children: [
                      const Text('商城'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Material(
                          color: scheme.surfaceContainerHigh.withValues(
                            alpha: 0.72,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            key: const ValueKey('mall-search-trigger'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => setState(() => _searching = true),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    size: 16,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      model.keyword ?? '搜索同人谷子、手办…',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w400,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
            actions: [
              if (_searching)
                TextButton(onPressed: _closeSearch, child: const Text('取消'))
              else ...[
                IconButton(
                  tooltip: '购物车',
                  onPressed: widget.onOpenCart,
                  icon: const Icon(Icons.shopping_cart_outlined),
                ),
                IconButton(
                  tooltip: '我的订单',
                  onPressed: widget.onOpenOrders,
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
              ],
            ],
          ),
          body: Column(
            children: [
              if (_searching && model.suggestions.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                  child: Row(
                    children: [
                      for (final tip in model.suggestions.take(6))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(tip),
                            onPressed: () {
                              _search.text = tip;
                              model.applyKeyword(tip);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              _buildFilterToolbar(theme, scheme, roots, children),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1160),
                    child: RefreshIndicator(
                      onRefresh: model.refresh,
                      child: _buildStorefrontBody(
                        context,
                        theme,
                        scheme,
                        showPromotions: showPromotions,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterToolbar(
    ThemeData theme,
    ColorScheme scheme,
    List<ProductCategory> roots,
    List<ProductCategory> children,
  ) {
    final model = widget.model;
    final priceSorted =
        model.sort == StorefrontSort.priceAsc ||
        model.sort == StorefrontSort.priceDesc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _categoryTabPill(
                        scheme,
                        label: '全部',
                        selected: model.selectedRootCategoryId == null,
                        onTap: () => model.selectRootCategory(null),
                      ),
                      for (final cat in roots)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: _categoryTabPill(
                            scheme,
                            label: cat.displayName,
                            selected: model.selectedRootCategoryId == cat.id,
                            onTap: () => model.selectRootCategory(cat.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                height: 18,
                width: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(width: 4),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                  foregroundColor: model.sort == StorefrontSort.latest
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                onPressed: () => model.selectSort(StorefrontSort.latest),
                child: Text(
                  '最新',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: model.sort == StorefrontSort.latest
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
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
        if (children.isNotEmpty)
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: const Text('全部子类'),
                      selected:
                          model.categoryId == model.selectedRootCategoryId,
                      onSelected: (_) => model.selectChildCategory(null),
                    ),
                  ),
                  for (final sub in children)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        showCheckmark: false,
                        label: Text(sub.displayName),
                        selected: model.categoryId == sub.id,
                        onSelected: (_) => model.selectChildCategory(sub.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _categoryTabPill(
    ColorScheme scheme, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? scheme.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? scheme.onPrimaryContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStorefrontBody(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme, {
    required bool showPromotions,
  }) {
    final model = widget.model;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final cols = width >= 960
            ? 4
            : width >= 640
            ? 3
            : (width < 340 && textScale > 1.6 ? 1 : 2);
        final horizontalPadding = width > 640 ? 20.0 : 10.0;
        final spacing = width > 640 ? 14.0 : 9.0;
        final cardWidth =
            (width - horizontalPadding * 2 - spacing * (cols - 1)) / cols;
        // 1:1 square image + title (2 lines) + price row + shop row
        final infoHeight = 96.0 + (textScale - 1.0).clamp(0.0, 1.2) * 56.0;
        final mainAxisExtent = cardWidth + infoHeight;

        if (model.loading && model.items.isEmpty) {
          return GridView.builder(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              8,
              horizontalPadding,
              24,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              mainAxisExtent: mainAxisExtent,
            ),
            itemCount: cols * 2,
            itemBuilder: (_, _) => const ShimmerSweep(
              child: SkeletonBlock(height: 260, radius: 16),
            ),
          );
        }

        if (model.error != null && model.items.isEmpty) {
          return StatePanel(message: model.error!, action: model.refresh);
        }

        if (model.items.isEmpty) {
          return const StatePanel(
            message: '当前没有符合条件的周边商品',
            icon: Icons.storefront_outlined,
          );
        }

        return CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (showPromotions)
              SliverToBoxAdapter(
                child: _buildPromotionsShelf(
                  theme,
                  scheme,
                  model.discovery.promotions,
                  horizontalPadding: horizontalPadding,
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                6,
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
                itemBuilder: (context, index) =>
                    _buildProductGridCard(theme, scheme, model.items[index]),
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
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPromotionsShelf(
    ThemeData theme,
    ColorScheme scheme,
    List<StorefrontProduct> promos, {
    required double horizontalPadding,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 4, horizontalPadding, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.36),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: 17,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '限时特惠',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 152,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: promos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, i) {
                    final item = promos[i];
                    return SizedBox(
                      width: 112,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => widget.onOpenProduct(item),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox.square(
                                dimension: 104,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    MediaImage(
                                      source: item.coverUrl,
                                      cache: widget.images,
                                    ),
                                    if (item.discount != null)
                                      Positioned(
                                        left: 6,
                                        top: 6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5.5,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.error,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            item.discount!.badgeText,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: scheme.onError,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              item.priceLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Xianyu / Bilibili Huiyuangou style 2-column vertical 1:1 artwork card.
  Widget _buildProductGridCard(
    ThemeData theme,
    ColorScheme scheme,
    StorefrontProduct product,
  ) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: InkWell(
          onTap: () => widget.onOpenProduct(product),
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
                      MediaImage(
                        source: product.coverUrl,
                        cache: widget.images,
                      ),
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
                      _buildTieredPriceRow(scheme, product),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          UserAvatar(
                            source: product.merchantAvatarUrl,
                            images: widget.images,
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
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTieredPriceRow(ColorScheme scheme, StorefrontProduct product) {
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
