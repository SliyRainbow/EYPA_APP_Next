import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

class ProductDetailViewModel extends SessionViewModel {
  ProductDetailViewModel(
    this.repository,
    StorefrontProduct summary,
    super.session, {
    required this.demo,
  }) : product = summary {
    unawaited(load());
  }
  final CommerceRepository repository;
  final bool demo;
  int _cartRevision = 0;
  int _merchantRevision = 0;
  StorefrontProduct product;
  StorefrontShop? shop;
  ShopOffers? offers;
  ProductEvaluationSummary? evalSummary;
  List<ProductEvaluationItem> evaluations = const [];
  int selectedSkuIndex = 0;
  int skuRevision = 0;
  int quantity = 1;
  int cartCount = 0;
  bool loading = true;
  bool busy = false;
  bool contacting = false;
  String? error;

  @override
  void onIdentityChanged() {
    busy = contacting = false;
    cartCount = 0;
    shop = null;
    offers = null;
    evalSummary = null;
    evaluations = const [];
    product = product.copyWith(isFavorited: false);
    unawaited(load());
  }

  Future<void> load() async {
    if (disposed) return;
    final token = ++revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final productId = product.id;
      final initialMerchantId = product.merchantId;
      final detailFuture = repository.productDetail(productId);
      unawaited(_loadIndependentExtras(productId, token));
      if (initialMerchantId > 0) {
        unawaited(_loadMerchantExtras(initialMerchantId, token));
      }
      final detail = await detailFuture;
      if (disposed || token != revision) return;
      product = detail;
      final first = detail.skus.indexWhere((s) => s.active && s.inStock);
      selectedSkuIndex = first < 0 ? 0 : first;
      quantity = 1;
      if (detail.merchantId != initialMerchantId) {
        if (detail.merchantId > 0) {
          unawaited(_loadMerchantExtras(detail.merchantId, token));
        } else {
          _merchantRevision++;
          offers = null;
          shop = null;
        }
      }
    } catch (e) {
      if (!disposed && token == revision) {
        error = formatUserError(e, fallback: '加载商品详情失败，请稍后重试');
      }
    } finally {
      if (!disposed && token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _loadIndependentExtras(int productId, int token) async {
    unawaited(refreshCartCount());
    final (summary, items) = await (
      repository
          .evaluationSummary(productId)
          .catchError((_) => const ProductEvaluationSummary()),
      repository
          .topEvaluations(productId)
          .catchError((_) => const <ProductEvaluationItem>[]),
    ).wait;
    if (disposed || token != revision) return;
    evalSummary = summary;
    evaluations = items;
    notifyListeners();
  }

  Future<void> _loadMerchantExtras(int merchantId, int token) async {
    final merchantRevision = ++_merchantRevision;
    final (offersResult, profile) = await (
      merchantId > 0
          ? repository.shopOffers(merchantId).catchError((_) => null)
          : Future<ShopOffers?>.value(),
      merchantId > 0
          ? repository.shopProfile(merchantId).catchError((_) => null)
          : Future<StorefrontShop?>.value(),
    ).wait;
    if (disposed ||
        token != revision ||
        merchantRevision != _merchantRevision) {
      return;
    }
    offers = offersResult;
    shop = profile;
    notifyListeners();
  }

  Future<void> refreshCartCount() async {
    if (disposed || !isLoggedIn || demo) return;
    final token = revision;
    final countRevision = ++_cartRevision;
    try {
      final items = await repository.cart();
      if (token != revision || countRevision != _cartRevision) return;
      cartCount = items.fold<int>(0, (sum, item) => sum + item.quantity);
      notifyListeners();
    } catch (_) {
      // Keep the last known count. A cart failure cannot block the product.
    }
  }

  Future<bool> _write(Future<void> Function(int token) operation) async {
    if (disposed || loading || busy || !isLoggedIn || demo) return false;
    final token = revision;
    busy = true;
    notifyListeners();
    try {
      await operation(token);
      return token == revision;
    } catch (_) {
      if (token == revision) rethrow;
      return false;
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<bool> favorite() => _write((token) async {
    final value = await repository.setProductFavorite(
      product.id,
      !product.isFavorited,
    );
    if (token == revision) product = product.copyWith(isFavorited: value);
  });

  Future<bool> add(ProductSku sku, int qty) {
    if (product.soldOut ||
        !product.skus.contains(sku) ||
        !sku.active ||
        !sku.inStock ||
        qty < 1 ||
        qty > sku.purchaseLimit) {
      return Future.value(false);
    }
    return _write((token) async {
      await repository.addToCart(skuId: sku.id, quantity: qty);
      if (token == revision) {
        _cartRevision++;
        cartCount += qty;
      }
    });
  }

  Future<ShopContactTarget?> contact() async {
    if (disposed || loading || contacting || !isLoggedIn || demo) return null;
    final token = revision;
    contacting = true;
    notifyListeners();
    try {
      final target = await repository.shopContact(
        product.merchantId,
        productId: product.id,
      );
      return token == revision ? target : null;
    } catch (_) {
      if (token == revision) rethrow;
      return null;
    } finally {
      if (token == revision) {
        contacting = false;
        notifyListeners();
      }
    }
  }

  void selectSku(int index) {
    if (index < 0 || index >= product.skus.length) return;
    final sku = product.skus[index];
    if (!sku.active || !sku.inStock) return;
    selectedSkuIndex = index;
    quantity = 1;
    skuRevision++;
    notifyListeners();
  }

  void changeQuantity(int next) {
    if (next < 1 ||
        selectedSkuIndex >= product.skus.length ||
        next > product.skus[selectedSkuIndex].purchaseLimit) {
      return;
    }
    quantity = next;
    notifyListeners();
  }
}
