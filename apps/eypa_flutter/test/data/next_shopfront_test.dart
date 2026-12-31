import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

void main() {
  test(
    'NextCommerceRepository.products serializes merchantId query parameter and omits invalid values',
    () async {
      final recordedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/products') {
          recordedQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered([
            {
              'id': '101',
              'title': '小马谷金属徽章',
              'merchantId': 7,
              'merchantName': '夜流的小铺',
              'minPriceAmount': '28.00',
              'minPricePoints': 280,
            },
          ]);
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final repo = NextCommerceRepository(fixture.client);

      final page = await repo.products(
        2,
        merchantId: ' 7 ',
        keyword: '徽章',
        sort: StorefrontSort.priceAsc,
      );
      expect(page.items.single.id, 101);
      expect(page.items.single.merchantId, 7);
      expect(recordedQueries.last, {
        'page': '2',
        'size': '20',
        'sort': 'price_asc',
        'merchantId': '7',
        'keyword': '徽章',
      });

      await repo.products(1, merchantId: '');
      expect(recordedQueries.last.containsKey('merchantId'), isFalse);

      await repo.products(1, merchantId: '0');
      expect(recordedQueries.last.containsKey('merchantId'), isFalse);

      await repo.products(1, merchantId: 'invalid');
      expect(recordedQueries.last.containsKey('merchantId'), isFalse);
    },
  );

  test(
    'NextCommerceRepository.products serializes currencyType, minPrice, maxPrice, and inStockOnly query parameters',
    () async {
      final recordedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/products') {
          recordedQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered(const []);
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final repo = NextCommerceRepository(fixture.client);

      await repo.products(
        1,
        categoryId: 3,
        merchantId: '7',
        keyword: '挂件',
        sort: StorefrontSort.priceAsc,
        currencyType: StorefrontCurrencyType.points,
        minPrice: '0',
        maxPrice: '500',
        inStockOnly: true,
      );
      expect(recordedQueries.last, {
        'page': '1',
        'size': '20',
        'sort': 'price_asc',
        'categoryId': '3',
        'merchantId': '7',
        'keyword': '挂件',
        'currencyType': 'POINTS',
        'minPrice': '0',
        'maxPrice': '500',
        'inStockOnly': 'true',
      });

      await repo.products(
        1,
        currencyType: StorefrontCurrencyType.cash,
        minPrice: ' 20.5 ',
        maxPrice: ' 100 ',
        inStockOnly: false,
      );
      expect(recordedQueries.last, {
        'page': '1',
        'size': '20',
        'sort': 'latest',
        'currencyType': 'CASH',
        'minPrice': '20.5',
        'maxPrice': '100',
      });

      await repo.products(1, minPrice: '-5', maxPrice: 'abc');
      expect(recordedQueries.last, {
        'page': '1',
        'size': '20',
        'sort': 'latest',
      });
    },
  );

  test(
    'NextCommerceRepository.products serializes sales_desc and rating_desc sort query parameters',
    () async {
      final recordedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/products') {
          recordedQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered(const []);
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final repo = NextCommerceRepository(fixture.client);

      await repo.products(1, sort: StorefrontSort.salesDesc);
      expect(recordedQueries.last['sort'], 'sales_desc');

      await repo.products(1, sort: StorefrontSort.ratingDesc);
      expect(recordedQueries.last['sort'], 'rating_desc');

      await repo.products(1, merchantId: '7', sort: StorefrontSort.salesDesc);
      expect(recordedQueries.last, {
        'page': '1',
        'size': '20',
        'sort': 'sales_desc',
        'merchantId': '7',
      });

      await repo.products(1, merchantId: '7', sort: StorefrontSort.ratingDesc);
      expect(recordedQueries.last, {
        'page': '1',
        'size': '20',
        'sort': 'rating_desc',
        'merchantId': '7',
      });

      await repo.products(1, sort: StorefrontSort.priceDesc);
      expect(recordedQueries.last['sort'], 'price_desc');
    },
  );

  test(
    'NextCommerceRepository.getShop fetches shop detail and surfaces 404 for closed shops',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/shops/7') {
          return {
            'id': '7',
            'displayName': '夜流的小铺',
            'summary': '专注小马同人亚克力与金属周边制作',
            'avatarUrl': '/api/v1/media/77/content',
          };
        }
        if (request.url.path == '/api/v1/commerce/storefront/shops/404') {
          return http.Response(
            jsonEncode({
              'code': 'commerce.shop.not_found',
              'message': '该店铺已关闭或暂未营业',
            }),
            404,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final repo = NextCommerceRepository(fixture.client);

      final shop = await repo.getShop('7');
      expect(shop, isNotNull);
      expect(shop!.id, 7);
      expect(shop.displayName, '夜流的小铺');
      expect(shop.summary, '专注小马同人亚克力与金属周边制作');
      expect(shop.avatarUrl, '/api/v1/media/77/content');

      expect(await repo.getShop(''), isNull);
      expect(await repo.getShop('0'), isNull);
      expect(await repo.getShop('abc'), isNull);

      await expectLater(
        () => repo.getShop('404'),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    },
  );
}
