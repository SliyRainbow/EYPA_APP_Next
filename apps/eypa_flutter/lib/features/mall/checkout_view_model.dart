import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/purchase_rejected.dart';
import '../../domain/repositories/commerce_repository.dart';

class CheckoutViewModel extends SessionViewModel {
  CheckoutViewModel(
    this.repository,
    super.session, {
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) : items = items == null ? null : List.unmodifiable(items),
       cartItemIds = cartItemIds == null
           ? null
           : List.unmodifiable(cartItemIds) {
    if (isLoggedIn) {
      unawaited(load());
    } else {
      onIdentityChanged();
    }
  }
  final CommerceRepository repository;
  final List<({int skuId, int quantity})>? items;
  final List<int>? cartItemIds;
  List<OrderQuote> quotes = const [];
  List<ShippingAddress> addresses = const [];
  int? selectedAddressId;
  bool loading = false, submitting = false, invalid = false, uncertain = false;
  String? error;
  bool completed = false;
  bool get editable =>
      !disposed &&
      !invalid &&
      isLoggedIn &&
      !submitting &&
      !completed &&
      !uncertain &&
      !loading;

  @override
  void onIdentityChanged() {
    // Never transfer the old buyer's cart IDs or confirmation to a new session.
    invalid = true;
    quotes = const [];
    addresses = const [];
    selectedAddressId = null;
    loading = submitting = uncertain = false;
    error = '登录状态已改变，请返回后重新结算';
  }

  Future<void> load() async {
    if (!editable) return;
    final token = revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final (offers, locations) = await (
        repository.quoteOrders(items: items, cartItemIds: cartItemIds),
        repository.addresses(),
      ).wait;
      if (token != revision) return;
      quotes = List.unmodifiable(offers);
      addresses = List.unmodifiable(locations);
      selectedAddressId =
          (addresses.where((a) => a.defaultAddress).firstOrNull ??
                  addresses.firstOrNull)
              ?.id;
      if (quotes.isEmpty) error = '暂无可结算的商品';
    } catch (e) {
      if (token == revision) error = e.toString();
    } finally {
      if (token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void selectAddress(int id) {
    if (!editable || !addresses.any((a) => a.id == id)) return;
    selectedAddressId = id;
    error = null;
    notifyListeners();
  }

  Future<ShippingAddress?> add(ShippingAddressDraft draft) async {
    if (!editable) return null;
    final token = revision;
    final saved = await repository.saveAddress(draft);
    if (token != revision || !editable) return null;
    addresses = [saved, ...addresses];
    selectAddress(saved.id);
    return saved;
  }

  Future<void> refreshAddresses() async {
    if (!editable) return;
    final token = revision;
    try {
      final locations = await repository.addresses();
      if (token != revision || !editable) return;
      addresses = List.unmodifiable(locations);
      final currentId = selectedAddressId;
      if (currentId == null || !addresses.any((a) => a.id == currentId)) {
        selectedAddressId =
            (addresses.where((a) => a.defaultAddress).firstOrNull ??
                    addresses.firstOrNull)
                ?.id;
      }
      notifyListeners();
    } catch (_) {
      /* Preserve existing checkout state if address refresh fails transiently. */
    }
  }

  Future<List<CheckoutReceipt>?> submit() async {
    if (disposed ||
        invalid ||
        !isLoggedIn ||
        submitting ||
        completed ||
        loading ||
        quotes.isEmpty) {
      return null;
    }
    if (selectedAddressId == null) {
      error = '请先添加并选择收货地址';
      notifyListeners();
      return null;
    }
    final token = revision;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final results = await repository.checkout(
        items: items,
        cartItemIds: cartItemIds,
        addressId: selectedAddressId,
        quotes: quotes,
      );
      if (token != revision) return null;
      if (results.isEmpty) {
        uncertain = true;
        error = '未收到订单回执，请先核对我的订单';
        return null;
      }
      completed = true;
      return List.unmodifiable(results);
    } on PurchaseRejected catch (e) {
      if (token == revision) {
        uncertain = false;
        quotes = const [];
        error = e.message;
      }
      return null;
    } catch (_) {
      if (token == revision) {
        uncertain = true;
        error = '订单结果尚未确认，请先查看我的订单。若没有找到订单，可按原信息重试。';
      }
      return null;
    } finally {
      if (token == revision) {
        submitting = false;
        notifyListeners();
      }
    }
  }
}
