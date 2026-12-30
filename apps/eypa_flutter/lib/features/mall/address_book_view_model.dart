import 'dart:async';

import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

class AddressBookViewModel extends SessionViewModel {
  AddressBookViewModel(this.repository, super.session, {this.demo = false}) {
    if (isLoggedIn && !demo) {
      unawaited(load());
    }
  }

  final CommerceRepository repository;
  final bool demo;

  List<ShippingAddress> addresses = const [];
  bool loading = false;
  bool busy = false;
  int? busyAddressId;
  String? error;

  @override
  void onIdentityChanged() {
    addresses = const [];
    loading = false;
    busy = false;
    busyAddressId = null;
    error = null;
    if (isLoggedIn && !demo) {
      unawaited(load());
    }
  }

  Future<void> load() async {
    if (disposed || !isLoggedIn || demo || loading || busy) return;
    final token = revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final loaded = await repository.addresses();
      if (token != revision) return;
      addresses = List.unmodifiable(loaded);
    } catch (e) {
      if (token == revision) {
        error = formatUserError(e, fallback: '加载收货地址失败，请稍后重试');
      }
    } finally {
      if (token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<ShippingAddress?> save(
    ShippingAddressDraft draft, {
    int? addressId,
  }) async {
    if (disposed || !isLoggedIn || demo || loading || busy) return null;
    final token = revision;
    busy = true;
    busyAddressId = addressId;
    notifyListeners();
    try {
      final saved = await repository.saveAddress(draft, addressId: addressId);
      if (token != revision) return null;
      final clearOthersDefault = saved.defaultAddress || draft.makeDefault;
      final next = <ShippingAddress>[];
      var replaced = false;
      for (final item in addresses) {
        if (item.id == saved.id) {
          next.add(saved);
          replaced = true;
        } else {
          next.add(
            clearOthersDefault && item.defaultAddress
                ? _copyDefault(item, false)
                : item,
          );
        }
      }
      if (!replaced) {
        if (saved.defaultAddress) {
          next.insert(0, saved);
        } else {
          next.add(saved);
        }
      }
      addresses = List.unmodifiable(next);
      return saved;
    } finally {
      if (token == revision) {
        busy = false;
        busyAddressId = null;
        notifyListeners();
      }
    }
  }

  Future<String?> markDefault(int addressId) async {
    if (disposed || !isLoggedIn || demo || loading || busy) return null;
    final existing = addresses
        .where((item) => item.id == addressId)
        .firstOrNull;
    if (existing == null || existing.defaultAddress) return null;
    final token = revision;
    busy = true;
    busyAddressId = addressId;
    notifyListeners();
    try {
      final updated = await repository.markAddressDefault(addressId);
      if (token != revision) return null;
      addresses = List.unmodifiable([
        for (final item in addresses)
          item.id == addressId
              ? _copyDefault(updated, true)
              : _copyDefault(item, false),
      ]);
      return null;
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '设置默认地址失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        busyAddressId = null;
        notifyListeners();
      }
    }
  }

  Future<String?> delete(int addressId) async {
    if (disposed || !isLoggedIn || demo || loading || busy) return null;
    if (!addresses.any((item) => item.id == addressId)) return null;
    final token = revision;
    busy = true;
    busyAddressId = addressId;
    notifyListeners();
    try {
      await repository.deleteAddress(addressId);
      if (token != revision) return null;
      addresses = List.unmodifiable(
        addresses.where((item) => item.id != addressId),
      );
      return null;
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '删除收货地址失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        busyAddressId = null;
        notifyListeners();
      }
    }
  }

  static ShippingAddress _copyDefault(
    ShippingAddress item,
    bool defaultAddress,
  ) => ShippingAddress(
    id: item.id,
    receiverName: item.receiverName,
    receiverPhone: item.receiverPhone,
    province: item.province,
    city: item.city,
    district: item.district,
    detail: item.detail,
    postalCode: item.postalCode,
    defaultAddress: defaultAddress,
  );
}
