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

  List<CartItem> _availableItems = const [];
  bool _allSelected = false;
  double _selectedAmount = 0;
  bool _hasSelectedAmount = false;
  int _selectedPoints = 0;
  bool _hasSelectedPoints = false;
  String _selectedSubtotalLabel = '¥0.00';

  List<CartItem> get availableItems => _availableItems;

  bool get allSelected => _allSelected;

  double get selectedAmount => _selectedAmount;

  bool get hasSelectedAmount => _hasSelectedAmount;

  int get selectedPoints => _selectedPoints;

  bool get hasSelectedPoints => _hasSelectedPoints;

  String get selectedSubtotalLabel => _selectedSubtotalLabel;

  void _recomputeSelectionSummary({bool itemsChanged = false}) {
    final available = itemsChanged ? <CartItem>[] : null;
    var allAvailableSelected = true;
    var totalCents = 0;
    var hasAmount = false;
    var totalPoints = 0;
    var hasPoints = false;

    for (final item in items) {
      final isSelected = selectedIds.contains(item.itemId);
      if (item.available) {
        available?.add(item);
        if (!isSelected) {
          allAvailableSelected = false;
        }
      }
      if (isSelected) {
        final parsed = double.tryParse((item.priceAmount ?? '').trim());
        if (parsed != null) {
          hasAmount = true;
          totalCents += (parsed * 100).round() * item.quantity;
        }
        if (item.pricePoints != null) {
          hasPoints = true;
          totalPoints += item.pricePoints! * item.quantity;
        }
      }
    }

    if (itemsChanged) {
      _availableItems = available!.isEmpty
          ? const []
          : List<CartItem>.unmodifiable(available);
    }
    _allSelected = _availableItems.isNotEmpty && allAvailableSelected;
    _selectedAmount = totalCents / 100.0;
    _hasSelectedAmount = hasAmount;
    _selectedPoints = totalPoints;
    _hasSelectedPoints = hasPoints;

    if (selectedIds.isEmpty) {
      _selectedSubtotalLabel = '¥0.00';
    } else {
      final parts = <String>[
        if (hasAmount) '¥${_selectedAmount.toStringAsFixed(2)}',
        if (hasPoints) '$totalPoints 积分',
      ];
      _selectedSubtotalLabel = parts.isEmpty ? '¥0.00' : parts.join(' / ');
    }
  }

  @override
  void onIdentityChanged() {
    items = const [];
    selectedIds = {};
    _recomputeSelectionSummary(itemsChanged: true);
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
      _recomputeSelectionSummary(itemsChanged: true);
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
    final changed = value
        ? selectedIds.add(item.itemId)
        : selectedIds.remove(item.itemId);
    if (!changed) return;
    _recomputeSelectionSummary();
    notifyListeners();
  }

  void toggleSelectAll(bool value) {
    if (disposed || busy || loading) return;
    if (value) {
      selectedIds = {for (final item in _availableItems) item.itemId};
    } else {
      selectedIds = {};
    }
    _recomputeSelectionSummary();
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
        _recomputeSelectionSummary(itemsChanged: true);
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
        _recomputeSelectionSummary(itemsChanged: true);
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
      _recomputeSelectionSummary(itemsChanged: true);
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
