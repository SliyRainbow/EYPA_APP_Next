import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../core/auth/session.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/debouncer.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/repositories/commerce_repository.dart';

class _CatalogFetcher {
  late Future<PageSlice<StorefrontProduct>> Function(int page) fetch;

  Future<PageSlice<StorefrontProduct>> call(int page) => fetch(page);
}

/// Shared paged catalog query, sorting, keyword search, and filter state for
/// storefront screens such as [MallViewModel] and [ShopfrontViewModel].
class StorefrontCatalogViewModel extends PagedListViewModel<StorefrontProduct> {
  StorefrontCatalogViewModel(CommerceRepository repository, {Session? session})
    : this._(_CatalogFetcher(), repository, session: session);

  StorefrontCatalogViewModel._(
    _CatalogFetcher fetcher,
    this.repository, {
    this.session,
  }) : super(fetcher.call, (item) => item.id) {
    fetcher.fetch = fetchCatalogPage;
  }

  final CommerceRepository repository;
  final Session? session;

  StorefrontSort _sort = StorefrontSort.latest;
  String? _keyword;
  StorefrontFilter _filter = StorefrontFilter.empty;
  bool _closed = false;

  StorefrontSort get sort => _sort;
  String? get keyword => _keyword;
  StorefrontFilter get filter => _filter;
  bool get isLoggedIn => session?.isLoggedIn ?? false;

  @protected
  bool get isClosed => _closed;

  @protected
  int? get catalogCategoryId => null;

  @protected
  String? get catalogMerchantId => null;

  @protected
  Future<PageSlice<StorefrontProduct>> fetchCatalogPage(int page) =>
      repository.products(
        page,
        categoryId: catalogCategoryId,
        merchantId: catalogMerchantId,
        keyword: _keyword,
        sort: _sort,
        currencyType: _filter.currencyType,
        minPrice: _filter.minPrice,
        maxPrice: _filter.maxPrice,
        inStockOnly: _filter.inStockOnly,
      );

  Future<void> selectSort(StorefrontSort next) {
    if (_closed || _sort == next) return Future.value();
    _sort = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> togglePriceSort() {
    final next = _sort == StorefrontSort.priceAsc
        ? StorefrontSort.priceDesc
        : StorefrontSort.priceAsc;
    return selectSort(next);
  }

  Future<void> applyKeyword(String raw) {
    if (_closed) return Future.value();
    final trimmed = raw.trim();
    final next = trimmed.isEmpty ? null : trimmed;
    if (_keyword == next) return Future.value();
    _keyword = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> applyFilter(StorefrontFilter next) {
    if (_closed || _filter == next) return Future.value();
    _filter = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> resetFilters() => applyFilter(StorefrontFilter.empty);

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// Manages scroll pagination triggers and debounced keyword search lifecycle
/// for storefront catalog screens.
class StorefrontSearchScrollController {
  StorefrontSearchScrollController({
    required this.onLoadMore,
    required this.onApplyKeyword,
    this.onSuggestionsChanged,
    this.loadMoreThreshold = 420.0,
    this.debounceDuration = const Duration(milliseconds: 350),
  }) {
    scrollController.addListener(_onScroll);
  }

  final Future<void> Function() onLoadMore;
  final Future<void> Function(String keyword) onApplyKeyword;
  final Future<void> Function(String keyword)? onSuggestionsChanged;
  final double loadMoreThreshold;
  final Duration debounceDuration;

  final TextEditingController searchController = TextEditingController();
  final ScrollController scrollController = ScrollController();

  late final Debouncer _debounce = Debouncer(delay: debounceDuration);
  bool _searching = false;

  bool get searching => _searching;

  void _onScroll() {
    if (!scrollController.hasClients) return;
    final pos = scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - loadMoreThreshold) {
      unawaited(onLoadMore());
    }
  }

  void openSearch() {
    _searching = true;
  }

  void onSearchChanged(String value) {
    _debounce.run(() {
      unawaited(onApplyKeyword(value));
      final suggest = onSuggestionsChanged;
      if (suggest != null) {
        unawaited(suggest(value));
      }
    });
  }

  void clearKeyword() {
    _debounce.cancel();
    searchController.clear();
    final suggest = onSuggestionsChanged;
    if (suggest != null) {
      unawaited(suggest(''));
    }
    unawaited(onApplyKeyword(''));
  }

  void closeSearch() {
    clearKeyword();
    _searching = false;
  }

  void dispose() {
    _debounce.dispose();
    scrollController.removeListener(_onScroll);
    scrollController.dispose();
    searchController.dispose();
  }
}
