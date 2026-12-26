import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

class CartViewModel extends SessionViewModel {
  CartViewModel(this.repository, super.session, {required this.demo}) {
    if (isLoggedIn && !demo) unawaited(load());
  }
  final CommerceRepository repository;
  final bool demo;
  List<CartItem> items = const [];
  Set<int> selectedIds = {};
  bool loading = false, busy = false;
  String? error;

  @override
  void onIdentityChanged() {
    items = const [];
    selectedIds = {};
    loading = busy = false;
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
      if (token == revision) error = e.toString();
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
      if (token == revision) return e.toString();
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
    return null;
  }
}
