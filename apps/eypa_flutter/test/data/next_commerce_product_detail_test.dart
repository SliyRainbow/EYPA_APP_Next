import 'dart:async';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

Map<String, Object?> _productPayload(int id) => {
  'id': '$id',
  'title': 'FoE系列挂件',
  'coverUrl': '/api/v1/media/801/content',
  'imageUrls': ['/api/v1/media/801/content'],
  'merchantId': 7,
  'merchantName': '夜流的小铺',
  'minPricePoints': 2000,
  'skus': [
    {
      'id': 11,
      'displayName': 'PP小型挂饰',
      'pricePoints': 2000,
      'stockQuantity': 6,
      'acceptsPoints': true,
      'active': true,
    },
  ],
};

void main() {
  test(
    'productDetail dispatches product and favorite requests concurrently for signed-in users',
    () async {
      final productStarted = Completer<void>();
      final favoriteStarted = Completer<void>();
      final releaseProduct = Completer<void>();
      final releaseFavorite = Completer<void>();

      final fixture = NextFixture((request) async {
        if (request.url.path == '/api/v1/commerce/storefront/products/902') {
          productStarted.complete();
          await releaseProduct.future;
          return _productPayload(902);
        }
        if (request.url.path == '/api/v1/commerce/favorites/contains') {
          expect(request.url.queryParameters['productIds'], '902');
          favoriteStarted.complete();
          await releaseFavorite.future;
          return [902];
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      await fixture.session.login('first', 'secret');
      final commerce = NextCommerceRepository(fixture.client);

      final detailFuture = commerce.productDetail(902);

      // Both requests must be in flight before either response completes.
      await Future.wait([productStarted.future, favoriteStarted.future]);

      releaseFavorite.complete();
      releaseProduct.complete();

      final detail = await detailFuture;
      expect(detail.id, 902);
      expect(detail.isFavorited, isTrue);
    },
  );

  test(
    'productDetail completes in roughly one simulated RTT for signed-in users',
    () async {
      const rtt = Duration(milliseconds: 120);
      final fixture = NextFixture((request) async {
        await Future<void>.delayed(rtt);
        if (request.url.path == '/api/v1/commerce/storefront/products/902') {
          return _productPayload(902);
        }
        if (request.url.path == '/api/v1/commerce/favorites/contains') {
          return [902];
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      await fixture.session.login('first', 'secret');
      final commerce = NextCommerceRepository(fixture.client);

      final watch = Stopwatch()..start();
      final detail = await commerce.productDetail(902);
      watch.stop();

      expect(detail.id, 902);
      expect(detail.isFavorited, isTrue);
      expect(watch.elapsedMilliseconds, lessThan(210));
    },
  );

  test('productDetail skips favorite request when logged out', () async {
    final fixture = NextFixture((request) {
      if (request.url.path == '/api/v1/commerce/storefront/products/902') {
        return _productPayload(902);
      }
      throw StateError('Unexpected ${request.method} ${request.url.path}');
    });
    addTearDown(fixture.dispose);

    final commerce = NextCommerceRepository(fixture.client);
    final detail = await commerce.productDetail(902);

    expect(detail.id, 902);
    expect(detail.isFavorited, isFalse);
    expect(
      fixture.requests.map((r) => r.url.path),
      equals(['/api/v1/commerce/storefront/products/902']),
    );
  });

  test(
    'productDetail isolates favorite failure and still resolves with favorited false',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/products/902') {
          return _productPayload(902);
        }
        if (request.url.path == '/api/v1/commerce/favorites/contains') {
          return http.Response(
            '{"message":"favorite service unavailable"}',
            500,
          );
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      await fixture.session.login('first', 'secret');
      final commerce = NextCommerceRepository(fixture.client);

      final detail = await commerce.productDetail(902);
      expect(detail.id, 902);
      expect(detail.isFavorited, isFalse);
    },
  );

  test(
    'productDetail throws immediately on primary failure without leaking unhandled favorite error',
    () async {
      final favoriteStarted = Completer<void>();
      final failFavorite = Completer<void>();
      final unhandledErrors = <Object>[];

      await runZonedGuarded(
        () async {
          final fixture = NextFixture((request) async {
            if (request.url.path ==
                '/api/v1/commerce/storefront/products/902') {
              return http.Response('{"message":"product not found"}', 404);
            }
            if (request.url.path == '/api/v1/commerce/favorites/contains') {
              favoriteStarted.complete();
              await failFavorite.future;
              return http.Response('{"message":"favorite failed"}', 500);
            }
            throw StateError(
              'Unexpected ${request.method} ${request.url.path}',
            );
          });
          addTearDown(fixture.dispose);

          await fixture.session.login('first', 'secret');
          final commerce = NextCommerceRepository(fixture.client);

          // Primary request fails while favorite request is still pending.
          await expectLater(
            commerce.productDetail(902),
            throwsA(isA<ApiException>()),
          );

          await favoriteStarted.future;
          failFavorite.complete();
          // Pump microtasks/timers so any leaked async error would surface in the zone.
          await Future<void>.delayed(const Duration(milliseconds: 20));
        },
        (error, _) {
          unhandledErrors.add(error);
        },
      );

      expect(unhandledErrors, isEmpty);
    },
  );

  test(
    'productDetail discards favorite result when user logs out mid-flight',
    () async {
      final productStarted = Completer<void>();
      final favoriteStarted = Completer<void>();
      final releaseProduct = Completer<void>();
      final releaseFavorite = Completer<void>();

      final fixture = NextFixture((request) async {
        if (request.url.path == '/api/v1/commerce/storefront/products/902') {
          productStarted.complete();
          await releaseProduct.future;
          return _productPayload(902);
        }
        if (request.url.path == '/api/v1/commerce/favorites/contains') {
          favoriteStarted.complete();
          await releaseFavorite.future;
          return [902];
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      await fixture.session.login('first', 'secret');
      final commerce = NextCommerceRepository(fixture.client);

      final detailFuture = commerce.productDetail(902);
      await Future.wait([productStarted.future, favoriteStarted.future]);

      releaseProduct.complete();
      await Future<void>.delayed(Duration.zero);
      await fixture.session.logout();
      releaseFavorite.complete();

      final detail = await detailFuture;
      expect(detail.id, 902);
      expect(detail.isFavorited, isFalse);
    },
  );

  test(
    'productDetail discards favorite result when user switches account mid-flight',
    () async {
      final productStarted = Completer<void>();
      final favoriteStarted = Completer<void>();
      final releaseProduct = Completer<void>();
      final releaseFavorite = Completer<void>();

      final fixture = NextFixture((request) async {
        if (request.url.path == '/api/v1/commerce/storefront/products/902') {
          productStarted.complete();
          await releaseProduct.future;
          return _productPayload(902);
        }
        if (request.url.path == '/api/v1/commerce/favorites/contains') {
          favoriteStarted.complete();
          await releaseFavorite.future;
          return [902];
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      await fixture.session.login('first', 'secret');
      final commerce = NextCommerceRepository(fixture.client);

      final detailFuture = commerce.productDetail(902);
      await Future.wait([productStarted.future, favoriteStarted.future]);

      releaseProduct.complete();
      await Future<void>.delayed(Duration.zero);
      await fixture.session.logout();
      await fixture.session.login('second', 'secret');
      releaseFavorite.complete();

      final detail = await detailFuture;
      expect(detail.id, 902);
      expect(detail.isFavorited, isFalse);
    },
  );
}
