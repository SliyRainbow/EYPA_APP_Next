import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import 'storefront_catalog_view_model.dart';
import 'storefront_catalog_widgets.dart';
import 'storefront_filter_sheet.dart';

class MallViewModel extends StorefrontCatalogViewModel {
  MallViewModel(super.repository, {super.session});

  List<ProductCategory> _categories = const [];
  List<ProductCategory> _rootCategories = const [];
  List<ProductCategory> _activeChildCategories = const [];
  StorefrontDiscovery discovery = StorefrontDiscovery();
  final ValueNotifier<List<String>> _suggestionsNotifier = ValueNotifier(
    const [],
  );
  int? _selectedRootCategoryId;
  int? _categoryId;
  bool _categoriesLoaded = false;
  bool _discoveryLoaded = false;
  bool _metaLoading = false;
  int _suggestRev = 0;

  List<ProductCategory> get categories => _categories;
  int? get selectedRootCategoryId => _selectedRootCategoryId;
  int? get categoryId => _categoryId;

  ValueListenable<List<String>> get suggestionsListenable =>
      _suggestionsNotifier;
  List<String> get suggestions => _suggestionsNotifier.value;

  @override
  int? get catalogCategoryId => _categoryId;

  List<ProductCategory> get rootCategories => _rootCategories;

  List<ProductCategory> get activeChildCategories => _activeChildCategories;

  void _rebuildRootCategories() {
    final roots = _categories.where((c) => c.parentId == null).toList();
    _rootCategories = roots.isEmpty ? const [] : List.unmodifiable(roots);
  }

  void _rebuildActiveChildCategories() {
    final rootId = _selectedRootCategoryId;
    if (rootId == null) {
      _activeChildCategories = const [];
      return;
    }
    final children = _categories.where((c) => c.parentId == rootId).toList();
    _activeChildCategories = children.isEmpty
        ? const []
        : List.unmodifiable(children);
  }

  Future<void> initialize() async {
    await Future.wait([refresh(), loadMetadata()]);
  }

  Future<void> loadMetadata() async {
    if (isClosed || _metaLoading || (_categoriesLoaded && _discoveryLoaded)) {
      return;
    }
    _metaLoading = true;
    var changed = false;
    final tasks = <Future<void>>[];
    if (!_categoriesLoaded) {
      tasks.add(() async {
        try {
          final loaded = await repository.categories();
          if (isClosed) return;
          _categories = List.unmodifiable(loaded);
          _rebuildRootCategories();
          _rebuildActiveChildCategories();
          _categoriesLoaded = true;
          changed = true;
        } catch (_) {
          // Leave _categoriesLoaded false so subsequent refreshes retry.
        }
      }());
    }
    if (!_discoveryLoaded) {
      tasks.add(() async {
        try {
          final loaded = await repository.discovery();
          if (isClosed) return;
          discovery = loaded;
          _discoveryLoaded = true;
          changed = true;
        } catch (_) {
          // Leave _discoveryLoaded false so subsequent refreshes retry.
        }
      }());
    }
    try {
      await Future.wait(tasks);
    } finally {
      _metaLoading = false;
      if (!isClosed && changed) notifyListeners();
    }
  }

  Future<void> selectRootCategory(int? rootId) {
    if (isClosed) return Future.value();
    if (_selectedRootCategoryId == rootId && _categoryId == rootId) {
      return Future.value();
    }
    final rootChanged = _selectedRootCategoryId != rootId;
    _selectedRootCategoryId = rootId;
    _categoryId = rootId;
    if (rootChanged) {
      _rebuildActiveChildCategories();
    }
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> selectChildCategory(int? childId) {
    if (isClosed) return Future.value();
    final effective = childId ?? _selectedRootCategoryId;
    if (_categoryId == effective) return Future.value();
    _categoryId = effective;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> updateSuggestions(String raw) async {
    if (isClosed) return;
    final trimmed = raw.trim();
    final rev = ++_suggestRev;
    if (trimmed.isEmpty) {
      if (_suggestionsNotifier.value.isNotEmpty) {
        _suggestionsNotifier.value = const [];
      }
      return;
    }
    try {
      final loaded = await repository.searchSuggestions(trimmed);
      if (isClosed || rev != _suggestRev) return;
      _suggestionsNotifier.value = loaded.isEmpty
          ? const []
          : List.unmodifiable(loaded);
    } catch (_) {}
  }

  @override
  void dispose() {
    _suggestionsNotifier.dispose();
    super.dispose();
  }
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
  late final StorefrontSearchScrollController _catalogController;

  @override
  void initState() {
    super.initState();
    _catalogController = StorefrontSearchScrollController(
      onLoadMore: widget.model.loadNext,
      onApplyKeyword: widget.model.applyKeyword,
      onSuggestionsChanged: widget.model.updateSuggestions,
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

  Future<void> _openFilterSheet() async {
    final result = await showStorefrontFilterSheet(
      context,
      initial: widget.model.filter,
    );
    if (!mounted || result == null) return;
    unawaited(widget.model.applyFilter(result));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final model = widget.model;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: _catalogController.searching
            ? SearchBar(
                key: const ValueKey('mall-search-bar'),
                controller: _catalogController.searchController,
                autoFocus: true,
                hintText: '搜索手办、色纸、立牌周边…',
                constraints: const BoxConstraints(minHeight: 42),
                leading: const Icon(Icons.search, size: 19),
                onChanged: _catalogController.onSearchChanged,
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
                        onTap: () => setState(_catalogController.openSearch),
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
                                child: ListenableBuilder(
                                  listenable: model,
                                  builder: (context, _) => Text(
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
          if (_catalogController.searching)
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
          if (_catalogController.searching)
            ValueListenableBuilder<List<String>>(
              valueListenable: model.suggestionsListenable,
              builder: (context, suggestions, _) {
                if (suggestions.isEmpty) {
                  return const SizedBox.shrink();
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                  child: Row(
                    children: [
                      for (final tip in suggestions.take(6))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(tip),
                            onPressed: () {
                              _catalogController.searchController.text = tip;
                              model.applyKeyword(tip);
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: model,
              builder: (context, _) {
                final roots = model.rootCategories;
                final children = model.activeChildCategories;
                final showPromotions =
                    !_catalogController.searching &&
                    model.categoryId == null &&
                    model.keyword == null &&
                    model.filter.isEmpty &&
                    model.discovery.promotions.isNotEmpty;

                return Column(
                  children: [
                    _buildFilterToolbar(theme, scheme, roots, children),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1160),
                          child: RefreshIndicator(
                            onRefresh: model.initialize,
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterToolbar(
    ThemeData theme,
    ColorScheme scheme,
    List<ProductCategory> roots,
    List<ProductCategory> children,
  ) {
    final model = widget.model;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 10, 2),
          child: SizedBox(
            width: double.infinity,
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
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: StorefrontSortControls(
                    sort: model.sort,
                    onSelectSort: model.selectSort,
                    onTogglePriceSort: model.togglePriceSort,
                    latestKey: const ValueKey('mall-sort-latest'),
                    salesKey: const ValueKey('mall-sort-sales'),
                    ratingKey: const ValueKey('mall-sort-rating'),
                    priceKey: const ValueKey('mall-sort-price'),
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
                key: const ValueKey('mall-filter-button'),
                filter: model.filter,
                onPressed: _openFilterSheet,
              ),
            ],
          ),
        ),
        StorefrontActiveFilterBar(
          filter: model.filter,
          onChanged: model.applyFilter,
          onReset: model.resetFilters,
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
        final metrics = StorefrontGridMetrics.resolve(
          width: constraints.maxWidth,
          textScale: MediaQuery.textScalerOf(context).scale(1),
          narrowHorizontalPadding: 10.0,
          baseInfoHeight: 96.0,
          textScaleInfoFactor: 56.0,
        );

        if (model.loading && model.items.isEmpty) {
          return StorefrontCatalogSkeletonGrid(
            metrics: metrics,
            topPadding: 8,
            skeletonHeight: 260,
          );
        }

        if (model.error != null && model.items.isEmpty) {
          return StatePanel(message: model.error!, action: model.initialize);
        }

        if (model.items.isEmpty) {
          return StatePanel(
            message: '当前没有符合条件的周边商品',
            icon: Icons.storefront_outlined,
            actionLabel: '重置筛选',
            action: model.filter.isNotEmpty ? model.resetFilters : null,
          );
        }

        return CustomScrollView(
          controller: _catalogController.scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (showPromotions)
              SliverToBoxAdapter(
                child: _buildPromotionsShelf(
                  theme,
                  scheme,
                  model.discovery.promotions,
                  horizontalPadding: metrics.horizontalPadding,
                ),
              ),
            StorefrontCatalogGridSliver(
              metrics: metrics,
              items: model.items,
              images: widget.images,
              onOpenProduct: widget.onOpenProduct,
              topPadding: 6,
              showMerchant: true,
            ),
            if (model.loading || model.error != null)
              StorefrontCatalogFooterSliver(
                loading: model.loading,
                error: model.error,
                onRetry: model.loadNext,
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
}
