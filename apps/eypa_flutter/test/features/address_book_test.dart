import 'dart:async';

import 'package:eypa/app/app_router.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/features/mall/address_book_screen.dart';
import 'package:eypa/features/mall/address_book_view_model.dart';
import 'package:eypa/features/mall/cart_checkout_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _AddressCommerce extends DemoCommerceRepository {
  _AddressCommerce(List<ShippingAddress> seed) : _items = List.of(seed);

  final List<ShippingAddress> _items;
  int _nextId = 100;
  bool failLoadOnce = false;
  final savedCalls = <({int? addressId, ShippingAddressDraft draft})>[];
  final defaultCalls = <int>[];
  final deletedCalls = <int>[];
  Completer<List<ShippingAddress>>? delayedLoad;

  @override
  Future<List<ShippingAddress>> addresses() async {
    if (delayedLoad != null) {
      return delayedLoad!.future;
    }
    if (failLoadOnce) {
      failLoadOnce = false;
      throw const ApiException('地址列表加载失败');
    }
    return List.unmodifiable(_items);
  }

  @override
  Future<ShippingAddress> saveAddress(
    ShippingAddressDraft draft, {
    int? addressId,
  }) async {
    savedCalls.add((addressId: addressId, draft: draft));
    final id = addressId ?? _nextId++;
    final saved = ShippingAddress(
      id: id,
      receiverName: draft.receiverName,
      receiverPhone: draft.receiverPhone,
      province: draft.province,
      city: draft.city,
      district: draft.district,
      detail: draft.detail,
      postalCode: draft.postalCode,
      defaultAddress: draft.makeDefault,
    );
    if (draft.makeDefault) {
      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        if (item.defaultAddress && item.id != id) {
          _items[i] = ShippingAddress(
            id: item.id,
            receiverName: item.receiverName,
            receiverPhone: item.receiverPhone,
            province: item.province,
            city: item.city,
            district: item.district,
            detail: item.detail,
            postalCode: item.postalCode,
            defaultAddress: false,
          );
        }
      }
    }
    final index = _items.indexWhere((a) => a.id == id);
    if (index >= 0) {
      _items[index] = saved;
    } else {
      _items.add(saved);
    }
    return saved;
  }

  @override
  Future<ShippingAddress> markAddressDefault(int addressId) async {
    defaultCalls.add(addressId);
    ShippingAddress? updated;
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      final next = ShippingAddress(
        id: item.id,
        receiverName: item.receiverName,
        receiverPhone: item.receiverPhone,
        province: item.province,
        city: item.city,
        district: item.district,
        detail: item.detail,
        postalCode: item.postalCode,
        defaultAddress: item.id == addressId,
      );
      _items[i] = next;
      if (item.id == addressId) updated = next;
    }
    return updated!;
  }

  @override
  Future<void> deleteAddress(int addressId) async {
    deletedCalls.add(addressId);
    _items.removeWhere((a) => a.id == addressId);
  }

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async => const [
    OrderQuote(
      merchantId: 1,
      cashPayable: true,
      pointsPayable: false,
      goodsAmount: '25.00',
      totalAmount: '25.00',
    ),
  ];
}

const _addr1 = ShippingAddress(
  id: 1,
  receiverName: '林晚',
  receiverPhone: '13800138000',
  province: '浙江省',
  city: '杭州市',
  district: '西湖区',
  detail: '文三路 259 号 803 室',
  defaultAddress: true,
);

const _addr2 = ShippingAddress(
  id: 2,
  receiverName: '陈明',
  receiverPhone: '13688882210',
  province: '北京市',
  city: '北京市',
  district: '海淀区',
  detail: '中关村南大街 5 号',
  defaultAddress: false,
);

void main() {
  testWidgets(
    'AddressBookScreen supports create, edit, set-default, and confirmed delete',
    (tester) async {
      final repo = _AddressCommerce([_addr1, _addr2]);
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AddressBookScreen(
            repository: repo,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Displays both addresses with default badge on the first one.
      expect(find.text('林晚 · 13800138000'), findsOneWidget);
      expect(find.text('陈明 · 13688882210'), findsOneWidget);
      expect(find.text('默认'), findsOneWidget);
      expect(find.text('默认地址'), findsOneWidget);
      expect(find.text('设为默认'), findsOneWidget);

      // Set second address as default.
      await tester.tap(find.text('设为默认'));
      await tester.pumpAndSettle();
      expect(repo.defaultCalls, [2]);
      expect(find.text('默认'), findsOneWidget);
      expect(find.text('默认地址'), findsOneWidget);
      expect(find.text('设为默认'), findsOneWidget);

      // Edit first address: sheet opens pre-populated with existing fields.
      await tester.tap(find.text('编辑').first);
      await tester.pumpAndSettle();
      expect(find.text('编辑收货地址'), findsOneWidget);
      expect(find.text('林晚'), findsOneWidget);
      expect(find.text('13800138000'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, '收货人姓名'), '林晚改');
      await tester.tap(find.text('保存地址'));
      await tester.pumpAndSettle();
      expect(repo.savedCalls.last.addressId, 1);
      expect(repo.savedCalls.last.draft.receiverName, '林晚改');
      expect(find.text('林晚改 · 13800138000'), findsOneWidget);

      // Delete flow: cancel does not call deleteAddress; confirm deletes card.
      await tester.tap(find.text('删除').first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.deletedCalls, isEmpty);

      await tester.tap(find.text('删除').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('删除'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.deletedCalls, [1]);
      expect(find.text('林晚改 · 13800138000'), findsNothing);

      // Create new address via bottom button.
      await tester.tap(find.text('新增收货地址'));
      await tester.pumpAndSettle();
      expect(find.text('新增收货地址'), findsAtLeastNWidgets(1));
      await tester.enterText(find.widgetWithText(TextField, '收货人姓名'), '苏青');
      await tester.enterText(
        find.widgetWithText(TextField, '手机号码'),
        '13912345678',
      );
      await tester.enterText(find.widgetWithText(TextField, '省份/直辖市'), '上海市');
      await tester.enterText(find.widgetWithText(TextField, '城市'), '上海市');
      await tester.enterText(
        find.widgetWithText(TextField, '详细街道门牌地址'),
        '张江路 88 号',
      );
      await tester.tap(find.text('保存地址'));
      await tester.pumpAndSettle();
      expect(repo.savedCalls.last.addressId, isNull);
      expect(find.text('苏青 · 13912345678'), findsOneWidget);
    },
  );

  testWidgets(
    'AddressBookScreen renders retryable error state and empty state CTA',
    (tester) async {
      final repo = _AddressCommerce(const [])..failLoadOnce = true;
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AddressBookScreen(
            repository: repo,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('地址列表加载失败'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(find.text('暂无收货地址'), findsOneWidget);
      expect(find.text('新增收货地址'), findsOneWidget);
    },
  );

  test(
    'AddressBookViewModel discards stale address load after session change',
    () async {
      final repo = _AddressCommerce(const [])
        ..delayedLoad = Completer<List<ShippingAddress>>();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      final vm = AddressBookViewModel(repo, deps.session);
      addTearDown(vm.dispose);

      await deps.session.logout();
      repo.delayedLoad!.complete([_addr1]);
      await pumpEventQueue();

      expect(vm.addresses, isEmpty);
      expect(vm.loading, isFalse);
    },
  );

  testWidgets(
    'CheckoutScreen refreshes addresses on return from AddressBookScreen and falls back selection after deletion',
    (tester) async {
      final repo = _AddressCommerce([_addr1, _addr2]);
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CheckoutScreen(
            repository: repo,
            session: deps.session,
            items: const [(skuId: 1, quantity: 1)],
            onOrderCreated: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('林晚 · 13800138000'), findsOneWidget);
      expect(find.text('管理地址'), findsOneWidget);

      // Push AddressBookScreen via 管理地址 and delete the selected default address (_addr1).
      await tester.tap(find.text('管理地址'));
      await tester.pumpAndSettle();
      expect(find.byType(AddressBookScreen), findsOneWidget);

      await tester.tap(find.text('删除').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('删除'),
        ),
      );
      await tester.pumpAndSettle();

      // Return to CheckoutScreen and verify refresh + fallback selection to _addr2.
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(find.text('林晚 · 13800138000'), findsNothing);
      expect(find.text('陈明 · 13688882210'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    },
  );

  testWidgets(
    'ProfileScreen quick-services grid opens AddressBookScreen via 收货地址',
    (tester) async {
      final repo = _AddressCommerce([_addr1]);
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      final router = AppRouter(deps);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(builder: (context) => router.profileView(context)),
        ),
      );
      await tester.pumpAndSettle();

      final entry = find.text('收货地址');
      await tester.ensureVisible(entry);
      expect(entry, findsOneWidget);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(AddressBookScreen), findsOneWidget);
      expect(find.text('林晚 · 13800138000'), findsOneWidget);
    },
  );
}
