import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/data/next/next_user_center_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/features/mall/checkout_view_model.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:eypa/domain/models/purchase_rejected.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

const _quote = OrderQuote(
  merchantId: 1,
  cashPayable: true,
  pointsPayable: false,
  totalAmount: '12.00',
);
const _receipt = {
  'id': '9',
  'orderNo': 'order-9',
  'merchantId': '1',
  'status': 'PENDING_PAYMENT',
};

class _Orders extends DemoCommerceRepository {
  _Orders(this.status);
  final OrderStatus status;
  final actions = <String>[];
  final delayedAddresses = Completer<List<ShippingAddress>>();

  @override
  Future<List<ShippingAddress>> addresses() => delayedAddresses.future;

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async => [_quote];

  ShopOrder _order(int id, OrderStatus status) => ShopOrder(
    id: id,
    orderNo: 'test-$id',
    merchantId: 1,
    status: status,
    lines: const [
      ShopOrderLine(
        id: 1,
        productTitle: '样例',
        skuName: '小',
        unitPriceAmount: '12.00',
        unitPricePoints: 12,
      ),
    ],
  );

  @override
  Future<ShopOrder> orderDetail(int orderId) async => _order(orderId, status);
  @override
  Future<ShopOrder> payOrderWithWallet(
    int orderId, {
    required bool usePoints,
  }) async {
    actions.add('$orderId-${usePoints ? 'points' : 'balance'}');
    return _order(orderId, OrderStatus.paid);
  }

  @override
  Future<ShopOrder> cancelOrder(int orderId) async {
    actions.add('$orderId-cancel');
    return _order(orderId, OrderStatus.cancelled);
  }

  @override
  Future<ShopOrder> confirmReceipt(int orderId) async {
    actions.add('$orderId-confirm');
    return _order(orderId, OrderStatus.fulfilled);
  }
}

void main() {
  for (final (label, action) in [
    ('取消订单', 'cancel'),
    ('余额支付', 'balance'),
    ('积分支付', 'points'),
    ('确认收货', 'confirm'),
    ('刷新状态', 'refresh'),
  ]) {
    testWidgets('order detail dispatches $label only for an eligible order', (
      tester,
    ) async {
      final status = switch (action) {
        'confirm' => OrderStatus.shipped,
        'refresh' => OrderStatus.unknown,
        _ => OrderStatus.pendingPayment,
      };
      final repository = _Orders(status);
      final d = testDependencies(commerce: repository);
      addTearDown(d.dispose);
      await d.session.authorize();
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repository,
            orderId: 9,
            session: d.session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final text in ['取消订单', '积分支付', '余额支付']) {
        expect(
          find.text(text),
          status == OrderStatus.pendingPayment ? findsOneWidget : findsNothing,
        );
      }
      expect(
        find.text('确认收货'),
        status == OrderStatus.shipped ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      if (action == 'refresh') {
        expect(repository.actions, isEmpty);
      } else {
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(repository.actions, isEmpty);
        final confirmButtonLabel = switch (action) {
          'cancel' => '确认取消',
          'balance' || 'points' => '确认支付',
          'confirm' => '确认收货',
          _ => label,
        };
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, confirmButtonLabel),
          ),
        );
        await tester.pumpAndSettle();
        expect(repository.actions, ['9-$action']);
        expect(find.text(label), findsNothing);
      }
      await d.session.logout();
      await tester.pumpAndSettle();
      expect(find.textContaining('test-9'), findsNothing);
    });
  }

  test(
    'late addresses cannot populate an old checkout after account change',
    () async {
      final repo = _Orders(OrderStatus.pendingPayment);
      final d = testDependencies(commerce: repo);
      addTearDown(d.dispose);
      await d.session.authorize();
      final vm = CheckoutViewModel(repo, d.session, cartItemIds: [1]);
      addTearDown(vm.dispose);
      await d.session.logout();
      await d.session.authorize();
      repo.delayedAddresses.complete([
        const ShippingAddress(
          id: 1,
          receiverName: 'sample',
          receiverPhone: '-',
          province: '-',
          city: '-',
          detail: '-',
        ),
      ]);
      await pumpEventQueue();
      expect(vm.addresses, isEmpty);
      expect(vm.quotes, isEmpty);
      expect(vm.editable, isFalse);
      expect(await vm.submit(), isNull);
    },
  );

  test(
    'checkout retains an ambiguous operation across screens and rotates on success or account change',
    () async {
      var count = 0;
      final f = NextFixture((_) {
        count++;
        if (count == 1 || count == 4) throw TimeoutException('response lost');
        return [_receipt];
      });
      addTearDown(f.dispose);
      await f.session.authorize();
      Future<List<CheckoutReceipt>> buy() =>
          NextCommerceRepository(f.client).checkout(
            items: [(skuId: 1, quantity: 1)],
            addressId: 1,
            quotes: const [_quote],
          );
      await expectLater(buy(), throwsA(isA<ApiException>()));
      expect((await buy()).single.id, 9);
      await buy();
      await expectLater(buy(), throwsA(isA<ApiException>()));
      await f.session.logout();
      await f.session.authorize();
      await buy();
      final keys = f.requests
          .map((r) => r.headers['Idempotency-Key']!)
          .toList();
      expect(keys[0], keys[1]);
      expect(keys.toSet(), hasLength(4));
    },
  );

  test(
    'duplicate in-flight checkout is suppressed, incomplete receipt keeps the key',
    () async {
      final gate = Completer<Object>();
      final f = NextFixture((_) => gate.future);
      addTearDown(f.dispose);
      await f.session.authorize();
      final repo = NextCommerceRepository(f.client);
      Future<List<CheckoutReceipt>> buy(int id) => repo.checkout(
        items: [(skuId: 1, quantity: 1)],
        addressId: id,
        quotes: const [_quote],
      );
      final first = buy(1);
      await expectLater(buy(1), throwsA(isA<ApiException>()));
      gate.complete([]);
      await expectLater(first, throwsA(isA<ApiException>()));
      await expectLater(buy(2), throwsA(isA<ApiException>()));
      await expectLater(buy(1), throwsA(isA<ApiException>()));
      final keys = f.requests
          .map((r) => r.headers['Idempotency-Key']!)
          .toList();
      expect(keys, hasLength(3));
      expect(keys[0], keys[2]);
      expect(keys[1], isNot(keys[0]));
    },
  );

  for (final pass in [true, false]) {
    test(
      '${pass ? 'pass' : 'decoration'} purchase reuses the key until a receipt arrives',
      () async {
        var count = 0;
        final f = NextFixture((_) {
          if (count++ == 0) throw TimeoutException('response lost');
          return {
            'purchaseNo': 'test',
            if (pass) 'planId': '1' else 'itemId': '1',
            'paymentMethod': 'POINTS',
            'paidPoints': 12,
          };
        });
        addTearDown(f.dispose);
        await f.session.authorize();
        final repo = NextUserCenterRepository(f.client);
        Future<WalletPurchaseReceipt> buy() => pass
            ? repo.purchasePass(
                planId: 1,
                method: WalletPaymentMethod.points,
                confirmedPrice: '12',
                acceptShorterPass: false,
                ageAttested: false,
              )
            : repo.purchaseDecoration(
                itemId: 1,
                method: WalletPaymentMethod.points,
                confirmedPrice: '12',
              );
        await expectLater(buy(), throwsA(isA<ApiException>()));
        await buy();
        await buy();
        final keys = f.requests
            .map((r) => r.headers['Idempotency-Key']!)
            .toList();
        expect(keys[0], keys[1]);
        expect(keys[1], isNot(keys[2]));
      },
    );
  }

  test(
    'invalid success response keeps the key but an explicit price change requires reconfirmation',
    () async {
      var calls = 0;
      final f = NextFixture((_) {
        calls++;
        if (calls == 1) return http.Response('{}', 200);
        if (calls == 2) {
          return http.Response('{"code":"commerce.order.price_changed"}', 409);
        }
        return [_receipt];
      });
      addTearDown(f.dispose);
      await f.session.authorize();
      final repo = NextCommerceRepository(f.client);
      Future<List<CheckoutReceipt>> buy() => repo.checkout(
        items: [(skuId: 1, quantity: 1)],
        addressId: 1,
        quotes: const [_quote],
      );
      await expectLater(buy(), throwsA(isA<ApiException>()));
      await expectLater(buy(), throwsA(isA<PurchaseRejected>()));
      expect((await buy()).single.id, 9);
      final keys = f.requests
          .map((r) => r.headers['Idempotency-Key']!)
          .toList();
      expect(keys[0], keys[1]);
      expect(keys[1], isNot(keys[2]));
    },
  );
}
