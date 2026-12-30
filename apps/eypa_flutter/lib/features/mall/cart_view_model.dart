import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

enum CartItemAction { updateQuantity, remove }

class CartViewModel extends SessionViewModel {
  CartViewModel(this.repository, super.session, {required this.demo}) {
    if (isLoggedIn && !demo) unawaited(load());
  }
  final CommerceRepository repository;
  final bool demo;
  List<CartItem> items = const [];
  Set<int> selectedIds = {};
  bool loading = false, busy = false;
  int? busyItemId;
  CartItemAction? busyAction;
  String? error;

  List<CartItem> get availableItems =>
      items.where((item) => item.available).toList(growable: false);

  bool get allSelected {
    final available = availableItems;
    return available.isNotEmpty &&
        available.every((item) => selectedIds.contains(item.itemId));
  }

  double get selectedAmount {
    var totalCents = 0;
    for (final item in items) {
      if (!selectedIds.contains(item.itemId)) continue;
      final parsed = double.tryParse((item.priceAmount ?? '').trim());
      if (parsed != null) {
        totalCents += (parsed * 100).round() * item.quantity;
      }
    }
    return totalCents / 100.0;
  }

  bool get hasSelectedAmount => items.any(
    (item) =>
        selectedIds.contains(item.itemId) &&
        double.tryParse((item.priceAmount ?? '').trim()) != null,
  );

  int get selectedPoints {
    var total = 0;
    for (final item in items) {
      if (!selectedIds.contains(item.itemId)) continue;
      if (item.pricePoints != null) {
        total += item.pricePoints! * item.quantity;
      }
    }
    return total;
  }

  bool get hasSelectedPoints => items.any(
    (item) => selectedIds.contains(item.itemId) && item.pricePoints != null,
  );

  String get selectedSubtotalLabel {
    if (selectedIds.isEmpty) return '¥0.00';
    final parts = <String>[
      if (hasSelectedAmount) '¥${selectedAmount.toStringAsFixed(2)}',
      if (hasSelectedPoints) '$selectedPoints 积分',
    ];
    return parts.isEmpty ? '¥0.00' : parts.join(' / ');
  }

  @override
  void onIdentityChanged() {
    items = const [];
    selectedIds = {};
    loading = busy = false;
    busyItemId = null;
    busyAction = null;
    error = null;
    if (isLoggedIn && !demo) unawaited(load());
  }

  Future<void> load() async {
    if (disposed || !isLoggedIn || demo || loading || busy) return;
    final token = revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final loaded = await repository.cart();
      if (token != revision) return;
      items = loaded;
      selectedIds = {
        for (final item in loaded)
          if (item.available) item.itemId,
      };
    } catch (e) {
      if (token == revision) {
        error = formatUserError(e, fallback: '加载购物车失败，请稍后重试');
      }
    } finally {
      if (token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void select(CartItem item, bool value) {
    if (disposed ||
        busy ||
        loading ||
        !item.available ||
        !items.contains(item)) {
      return;
    }
    if (value) {
      selectedIds.add(item.itemId);
    } else {
      selectedIds.remove(item.itemId);
    }
    notifyListeners();
  }

  void toggleSelectAll(bool value) {
    if (disposed || busy || loading) return;
    if (value) {
      selectedIds = {
        for (final item in items)
          if (item.available) item.itemId,
      };
    } else {
      selectedIds = {};
    }
    notifyListeners();
  }

  Future<String?> change(CartItem item, {int? quantity}) async {
    if (disposed ||
        busy ||
        loading ||
        !isLoggedIn ||
        demo ||
        !items.contains(item)) {
      return null;
    }
    if (quantity != null &&
        (quantity < 1 || quantity > item.maxQuantity || !item.available)) {
      return null;
    }
    final token = revision;
    busy = true;
    busyItemId = item.itemId;
    busyAction = quantity == null
        ? CartItemAction.remove
        : CartItemAction.updateQuantity;
    notifyListeners();
    try {
      if (quantity == null) {
        await repository.removeCartItems([item.itemId]);
        if (token != revision) return null;
        items = items.where((row) => row.itemId != item.itemId).toList();
        selectedIds.remove(item.itemId);
      } else {
        final updated = await repository.updateCartQuantity(
          item.itemId,
          quantity,
        );
        if (token != revision) return null;
        items = [
          for (final row in items) row.itemId == item.itemId ? updated : row,
        ];
        if (!updated.available) selectedIds.remove(item.itemId);
      }
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '更新购物车失败，请稍后重试');
      }
    } finally {
      if (token == revision) {
        busy = false;
        busyItemId = null;
        busyAction = null;
        notifyListeners();
      }
    }
    return null;
  }

  Future<String?> restoreItem(CartItem item) async {
    if (disposed || busy || loading || !isLoggedIn || demo) return null;
    final token = revision;
    busy = true;
    busyItemId = item.itemId;
    busyAction = null;
    notifyListeners();
    try {
      final restored = await repository.addToCart(
        skuId: item.skuId,
        quantity: item.quantity,
      );
      if (token != revision) return null;
      final exists = items.any((row) => row.itemId == restored.itemId);
      items = exists
          ? [
              for (final row in items)
                row.itemId == restored.itemId ? restored : row,
            ]
          : [restored, ...items];
      if (restored.available) {
        selectedIds.add(restored.itemId);
      }
      return null;
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '恢复商品失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        busyItemId = null;
        busyAction = null;
        notifyListeners();
      }
    }
  }
}
