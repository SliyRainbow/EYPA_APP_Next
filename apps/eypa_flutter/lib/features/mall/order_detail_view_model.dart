import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

enum OrderAction { cancel, payPoints, payBalance, confirm }

class OrderDetailViewModel extends SessionViewModel {
  OrderDetailViewModel(
    this.repository,
    this.orderId,
    super.session, {
    this.demo = false,
  }) {
    if (demo || isLoggedIn) {
      unawaited(load());
    } else {
      onIdentityChanged();
    }
  }
  final CommerceRepository repository;
  final int orderId;
  final bool demo;
  ShopOrder? order;
  List<AfterSaleClaim> claims = const [];
  bool loading = false, busy = false, invalid = false;
  String? error;

  AfterSaleClaim? get activeClaim {
    for (final claim in claims) {
      if (claim.status.isOpen) return claim;
    }
    return null;
  }

  AfterSaleClaim? get latestClaim => claims.isEmpty ? null : claims.first;

  bool get canApplyAfterSale =>
      order != null && order!.canRequestAfterSale && activeClaim == null;

  @override
  void onIdentityChanged() {
    if (demo) return;
    invalid = true;
    order = null;
    claims = const [];
    loading = busy = false;
    error = '登录状态已改变，请返回订单列表';
  }

  Future<void> load() async {
    if (disposed || invalid || (!demo && !isLoggedIn) || loading || busy) {
      return;
    }
    final token = revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await repository.orderDetail(orderId);
      List<AfterSaleClaim> loadedClaims = const [];
      try {
        loadedClaims = await repository.orderAfterSales(orderId);
      } catch (_) {}
      if (token == revision) {
        order = result;
        claims = loadedClaims;
      }
    } catch (e) {
      if (token == revision) error = e.toString();
    } finally {
      if (token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<String?> perform(OrderAction action) async {
    final current = order;
    if (disposed ||
        invalid ||
        busy ||
        loading ||
        !isLoggedIn ||
        current == null) {
      return null;
    }
    final allowed = switch (action) {
      OrderAction.cancel => current.canCancel,
      OrderAction.payPoints => current.canPay && current.isPointsPayable,
      OrderAction.payBalance => current.canPay && current.isCashPayable,
      OrderAction.confirm => current.canConfirmReceipt,
    };
    if (!allowed) return null;
    final token = revision;
    busy = true;
    notifyListeners();
    try {
      final result = await switch (action) {
        OrderAction.cancel => repository.cancelOrder(orderId),
        OrderAction.confirm => repository.confirmReceipt(orderId),
        OrderAction.payPoints ||
        OrderAction.payBalance => repository.payOrderWithWallet(
          orderId,
          usePoints: action == OrderAction.payPoints,
        ),
      };
      if (token != revision) return null;
      order = result;
      return switch (action) {
        OrderAction.cancel => '订单已取消',
        OrderAction.confirm => '已确认收货',
        OrderAction.payPoints => '积分支付成功',
        OrderAction.payBalance => '余额支付成功',
      };
    } catch (e) {
      if (token == revision) {
        error = '$e，请刷新核对订单状态';
        order = null;
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }
}
