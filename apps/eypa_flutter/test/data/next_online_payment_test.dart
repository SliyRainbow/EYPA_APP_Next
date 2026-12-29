import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'NextCommerceRepository decodes online payment channels, initiates CASH order payment, and syncs status',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/commerce/payments/channels') {
          return ['ALIPAY', 'WECHAT', 'ALIPAY', 'UNKNOWN'];
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/commerce/orders/12/pay') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {
            'method': 'CASH',
            'channel': 'ALIPAY',
            'returnTarget': 'eypa://payment/return',
          });
          return {
            'order': {
              'id': '12',
              'orderNo': 'ORD-12',
              'merchantId': '1',
              'merchantName': 'EYPA 周边工坊',
              'status': 'PENDING_PAYMENT',
              'totalAmount': '39.90',
              'lines': [
                {
                  'id': '1',
                  'productTitle': '限定立牌',
                  'skuName': '默认',
                  'unitPriceAmount': '39.90',
                  'quantity': 1,
                  'lineTotalAmount': '39.90',
                },
              ],
            },
            'payment': {
              'action': 'https://pay.example.com/submit',
              'method': 'POST',
              'fields': {'out_trade_no': 'ORD-12-abc'},
            },
            'launchUrl':
                'https://eqmemory.cn/api/v1/commerce/payments/launch/ticket_123',
          };
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/commerce/orders/12/payment/sync') {
          return {
            'id': '12',
            'orderNo': 'ORD-12',
            'merchantId': '1',
            'merchantName': 'EYPA 周边工坊',
            'status': 'PAID',
            'totalAmount': '39.90',
            'lines': [
              {
                'id': '1',
                'productTitle': '限定立牌',
                'skuName': '默认',
                'unitPriceAmount': '39.90',
                'quantity': 1,
                'lineTotalAmount': '39.90',
              },
            ],
          };
        }
        throw StateError('Unexpected request ${request.method} ${request.url}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();

      final repo = NextCommerceRepository(fixture.client);
      final channels = await repo.paymentChannels();
      expect(channels, [
        OnlinePaymentChannel.alipay,
        OnlinePaymentChannel.wechat,
      ]);

      final initiated = await repo.payOrderOnline(
        12,
        channel: OnlinePaymentChannel.alipay,
        returnTarget: 'eypa://payment/return',
      );
      expect(initiated.order.id, 12);
      expect(initiated.order.status, OrderStatus.pendingPayment);
      expect(
        initiated.launchUrl,
        'https://eqmemory.cn/api/v1/commerce/payments/launch/ticket_123',
      );

      final synced = await repo.syncOrderPayment(12);
      expect(synced.id, 12);
      expect(synced.status, OrderStatus.paid);
    },
  );

  test(
    'NextCommerceRepository initiates and syncs wallet balance recharges',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/commerce/payments/recharges') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {
            'amount': '50.00',
            'channel': 'WECHAT',
            'returnTarget': 'eypa-dev://payment/return',
          });
          return {
            'payNo': 'RCH-2026-001',
            'amount': 50.0,
            'payment': {
              'action': 'https://pay.example.com/submit',
              'method': 'POST',
              'fields': {'out_trade_no': 'RCH-2026-001'},
            },
            'launchUrl':
                'https://eqmemory.cn/api/v1/commerce/payments/launch/rch_ticket',
          };
        }
        if (request.method == 'POST' &&
            request.url.path ==
                '/api/v1/commerce/payments/recharges/RCH-2026-001/sync') {
          return {
            'payNo': 'RCH-2026-001',
            'status': 'PAID',
            'amount': '50.00',
            'paidAt': '2026-12-29T10:00:00Z',
          };
        }
        throw StateError('Unexpected request ${request.method} ${request.url}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();

      final repo = NextCommerceRepository(fixture.client);
      final initiation = await repo.initiateWalletRecharge(
        amount: '50.00',
        channel: OnlinePaymentChannel.wechat,
        returnTarget: 'eypa-dev://payment/return',
      );
      expect(initiation.payNo, 'RCH-2026-001');
      expect(initiation.amount, '50.00');
      expect(
        initiation.launchUrl,
        'https://eqmemory.cn/api/v1/commerce/payments/launch/rch_ticket',
      );

      final result = await repo.syncWalletRecharge('RCH-2026-001');
      expect(result.payNo, 'RCH-2026-001');
      expect(result.status, WalletRechargeStatus.paid);
      expect(result.status.isPaid, isTrue);
      expect(result.amount, '50.00');
      expect(result.paidAt, '2026-12-29T10:00:00Z');
    },
  );

  test(
    'NextCommerceRepository rejects recharge initiation when payNo is missing',
    () async {
      final fixture = NextFixture((request) => {'amount': '10.00'});
      addTearDown(fixture.dispose);
      await fixture.session.authorize();

      final repo = NextCommerceRepository(fixture.client);
      await expectLater(
        repo.initiateWalletRecharge(
          amount: '10.00',
          channel: OnlinePaymentChannel.alipay,
        ),
        throwsA(isA<ApiException>()),
      );
    },
  );
}
