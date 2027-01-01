import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

void main() {
  group('NextCommerceRepository.paymentChannels cache and coalescing', () {
    test(
      'caches results within 5-minute TTL and refreshes after expiry',
      () async {
        var now = DateTime.utc(2027, 1, 1, 12, 0, 0);
        var callCount = 0;
        final fixture = NextFixture((request) {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/commerce/payments/channels') {
            callCount++;
            return callCount == 1 ? ['ALIPAY'] : ['ALIPAY', 'WECHAT'];
          }
          throw StateError(
            'Unexpected request ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();

        final repo = NextCommerceRepository(fixture.client, clock: () => now);

        final first = await repo.paymentChannels();
        expect(first, [OnlinePaymentChannel.alipay]);
        expect(callCount, 1);

        now = now.add(const Duration(minutes: 4, seconds: 59));
        final cached = await repo.paymentChannels();
        expect(cached, [OnlinePaymentChannel.alipay]);
        expect(callCount, 1);

        now = now.add(const Duration(seconds: 1));
        final refreshed = await repo.paymentChannels();
        expect(refreshed, [
          OnlinePaymentChannel.alipay,
          OnlinePaymentChannel.wechat,
        ]);
        expect(callCount, 2);
      },
    );

    test('coalesces concurrent calls into a single HTTP request', () async {
      var callCount = 0;
      final gate = Completer<void>();
      final fixture = NextFixture((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/commerce/payments/channels') {
          callCount++;
          await gate.future;
          return ['ALIPAY', 'WECHAT'];
        }
        throw StateError('Unexpected request ${request.method} ${request.url}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();

      final repo = NextCommerceRepository(fixture.client);

      final f1 = repo.paymentChannels();
      final f2 = repo.paymentChannels();
      final f3 = repo.paymentChannels();
      gate.complete();

      final results = await Future.wait([f1, f2, f3]);
      expect(callCount, 1);
      for (final channels in results) {
        expect(channels, [
          OnlinePaymentChannel.alipay,
          OnlinePaymentChannel.wechat,
        ]);
      }
    });

    test(
      'does not cache errors and allows immediate retry after failure',
      () async {
        var callCount = 0;
        final gate = Completer<void>();
        final fixture = NextFixture((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/commerce/payments/channels') {
            callCount++;
            if (callCount == 1) {
              await gate.future;
              return http.Response(
                jsonEncode({
                  'code': 'commerce.payment.unavailable',
                  'message': '支付通道服务暂时不可用',
                }),
                503,
                headers: const {
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            return ['WECHAT'];
          }
          throw StateError(
            'Unexpected request ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();

        final repo = NextCommerceRepository(fixture.client);

        final f1 = repo.paymentChannels();
        final f2 = repo.paymentChannels();
        gate.complete();

        await expectLater(f1, throwsA(isA<ApiException>()));
        await expectLater(f2, throwsA(isA<ApiException>()));
        expect(callCount, 1);

        final retried = await repo.paymentChannels();
        expect(retried, [OnlinePaymentChannel.wechat]);
        expect(callCount, 2);
      },
    );

    test(
      'clear() invalidates cache and ignores pre-clear in-flight responses',
      () async {
        var callCount = 0;
        final firstGate = Completer<void>();
        final fixture = NextFixture((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/commerce/payments/channels') {
            final current = ++callCount;
            if (current == 1) {
              await firstGate.future;
              return ['ALIPAY'];
            }
            return ['WECHAT'];
          }
          throw StateError(
            'Unexpected request ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();

        final repo = NextCommerceRepository(fixture.client);

        final staleFuture = repo.paymentChannels();
        repo.clear();
        firstGate.complete();
        expect(await staleFuture, [OnlinePaymentChannel.alipay]);
        expect(callCount, 1);

        // Pre-clear response must not have populated the cache.
        final fresh = await repo.paymentChannels();
        expect(fresh, [OnlinePaymentChannel.wechat]);
        expect(callCount, 2);

        // Subsequent clear() invalidates the populated cache.
        repo.clear();
        final afterSecondClear = await repo.paymentChannels();
        expect(afterSecondClear, [OnlinePaymentChannel.wechat]);
        expect(callCount, 3);
      },
    );

    test(
      'invalidates cache and discards stale responses when session generation changes',
      () async {
        var callCount = 0;
        final inFlightGate = Completer<void>();
        final fixture = NextFixture((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/commerce/payments/channels') {
            final current = ++callCount;
            if (current == 1) {
              return ['ALIPAY'];
            }
            if (current == 2) {
              await inFlightGate.future;
              return ['ALIPAY'];
            }
            return ['WECHAT'];
          }
          throw StateError(
            'Unexpected request ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();

        final repo = NextCommerceRepository(fixture.client);

        // Populate cache under generation 1.
        expect(await repo.paymentChannels(), [OnlinePaymentChannel.alipay]);
        expect(callCount, 1);

        // Change session generation without calling repo.clear().
        await fixture.session.logout();
        await fixture.session.authorize();

        // Start a request under generation 3, then switch session before it completes.
        final staleRequest = repo.paymentChannels();
        await Future<void>.delayed(Duration.zero);
        expect(callCount, 2);

        await fixture.session.logout();
        await fixture.session.authorize();

        // New generation must not coalesce onto the stale in-flight future.
        final fresh = await repo.paymentChannels();
        expect(fresh, [OnlinePaymentChannel.wechat]);
        expect(callCount, 3);

        // Complete the stale request; it fails due to session change and must not poison cache.
        inFlightGate.complete();
        await expectLater(staleRequest, throwsA(isA<ApiException>()));

        // Cache for the current generation remains intact.
        expect(await repo.paymentChannels(), [OnlinePaymentChannel.wechat]);
        expect(callCount, 3);
      },
    );
  });

  group('NextCommerceRepository.categories coalescing and cache', () {
    test(
      'coalesces concurrent cold-open calls into one HTTP request',
      () async {
        var callCount = 0;
        final gate = Completer<void>();
        final fixture = NextFixture((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/commerce/storefront/categories') {
            callCount++;
            await gate.future;
            return [
              {
                'id': '1',
                'slug': 'badges',
                'displayName': '徽章',
                'description': '金属与亚克力徽章',
              },
            ];
          }
          throw StateError(
            'Unexpected request ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);

        final repo = NextCommerceRepository(fixture.client);

        final f1 = repo.categories();
        final f2 = repo.categories();
        final f3 = repo.categories();
        gate.complete();

        final results = await Future.wait([f1, f2, f3]);
        expect(callCount, 1);
        for (final categories in results) {
          expect(categories.single.id, 1);
          expect(categories.single.displayName, '徽章');
        }

        // Subsequent call hits cache.
        final cached = await repo.categories();
        expect(cached.single.id, 1);
        expect(callCount, 1);
      },
    );

    test(
      'does not poison retries on error and clears in-flight/cache in clear()',
      () async {
        var callCount = 0;
        final gate = Completer<void>();
        final fixture = NextFixture((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/commerce/storefront/categories') {
            final current = ++callCount;
            if (current == 1) {
              return http.Response(
                jsonEncode({'code': 'server.error', 'message': '加载失败'}),
                500,
                headers: const {
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            if (current == 2) {
              await gate.future;
              return [
                {'id': '2', 'slug': 'stale', 'displayName': '旧分类'},
              ];
            }
            return [
              {'id': '3', 'slug': 'fresh', 'displayName': '新分类'},
            ];
          }
          throw StateError(
            'Unexpected request ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);

        final repo = NextCommerceRepository(fixture.client);

        await expectLater(repo.categories(), throwsA(isA<ApiException>()));
        expect(callCount, 1);

        // Start a request, then clear() before it finishes.
        final preClear = repo.categories();
        repo.clear();
        gate.complete();
        expect((await preClear).single.id, 2);
        expect(callCount, 2);

        // Pre-clear response must not populate cache.
        final fresh = await repo.categories();
        expect(fresh.single.id, 3);
        expect(callCount, 3);
      },
    );
  });
}
