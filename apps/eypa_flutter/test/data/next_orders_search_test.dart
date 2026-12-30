import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';

void main() {
  test(
    'NextCommerceRepository.orders serializes trimmed keyword, omits blank values, and caps length at 80',
    () async {
      final recordedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/orders') {
          recordedQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered([
            {
              'id': '101',
              'orderNo': 'EYPA202612300001',
              'merchantId': '7',
              'merchantName': '夜流的小铺',
              'status': 'SHIPPED',
              'totalAmount': '68.00',
              'totalPoints': 0,
              'createdAt': '2026-12-30T10:00:00Z',
              'lines': [
                {
                  'id': '501',
                  'productId': '2',
                  'skuId': '21',
                  'productTitle': '坎特洛特同人画册精选',
                  'skuName': '精装典藏版',
                  'quantity': 2,
                  'lineTotalAmount': '68.00',
                },
              ],
            },
          ]);
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();

      final repo = NextCommerceRepository(fixture.client);

      final slice = await repo.orders(
        2,
        status: OrderStatus.shipped,
        keyword: '  画册  ',
      );
      expect(slice.items, hasLength(1));
      expect(slice.items.single.orderNo, 'EYPA202612300001');
      expect(slice.items.single.lines.single.skuId, 21);
      expect(recordedQueries.last, {
        'page': '2',
        'size': '20',
        'status': 'SHIPPED',
        'keyword': '画册',
      });

      await repo.orders(1, keyword: '');
      expect(recordedQueries.last, {'page': '1', 'size': '20'});

      await repo.orders(1, keyword: '   \t\n  ');
      expect(recordedQueries.last, {'page': '1', 'size': '20'});

      final overlong = List.filled(95, 'A').join();
      await repo.orders(1, keyword: ' $overlong ');
      expect(recordedQueries.last['keyword'], hasLength(80));
      expect(recordedQueries.last['keyword'], List.filled(80, 'A').join());
    },
  );
}
