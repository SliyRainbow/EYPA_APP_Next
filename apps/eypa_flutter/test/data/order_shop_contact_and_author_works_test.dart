import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';

void main() {
  test(
    'NextCommerceRepository.shopContact forwards optional orderId and decodes ContactOrder while staying backward-compatible',
    () async {
      final queries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/shops/11/contact') {
          queries.add(Map<String, String>.from(request.url.queryParameters));
          final orderId = request.url.queryParameters['orderId'];
          return {
            'shop': {
              'merchantId': 11,
              'displayName': '星尘周边店',
              'avatarUrl': 'https://cdn.example/shop.png',
            },
            'userId': '21',
            'displayName': '星尘店主',
            'avatarUrl': 'https://cdn.example/owner.png',
            'product': null,
            'order': orderId == null
                ? null
                : {
                    'id': orderId,
                    'orderNo': 'ORD202611200001',
                    'status': 'SHIPPED',
                    'coverUrl': 'https://cdn.example/order-cover.png',
                    'summaryTitle': '星尘立牌 等 2 件商品',
                  },
          };
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('buyer', 'pw');
      final repo = NextCommerceRepository(fixture.client);

      final withOrder = await repo.shopContact(11, orderId: 305);
      expect(withOrder, isNotNull);
      expect(withOrder!.userId, 21);
      expect(withOrder.displayName, '星尘店主');
      expect(withOrder.shopName, '星尘周边店');
      expect(withOrder.order, isNotNull);
      expect(withOrder.order!.id, 305);
      expect(withOrder.order!.orderNo, 'ORD202611200001');
      expect(withOrder.order!.status, OrderStatus.shipped);
      expect(withOrder.order!.coverUrl, 'https://cdn.example/order-cover.png');
      expect(withOrder.order!.summaryTitle, '星尘立牌 等 2 件商品');

      final prePurchase = await repo.shopContact(11, productId: 88);
      expect(prePurchase, isNotNull);
      expect(prePurchase!.userId, 21);
      expect(prePurchase.order, isNull);

      expect(queries, [
        {'orderId': '305'},
        {'productId': '88'},
      ]);
    },
  );

  test(
    'NextResourceRepository.authorPosts forwards sort and trimmed/capped keyword query params',
    () async {
      final queries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/content/authors/42/articles') {
          queries.add(Map<String, String>.from(request.url.queryParameters));
          return {'content': <Object>[], 'last': true};
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      final repo = NextResourceRepository(fixture.client);

      await repo.authorPosts(42, 1);
      await repo.authorPosts(42, 1, sort: AuthorWorkSort.views);
      await repo.authorPosts(
        42,
        2,
        type: ResourceKind.music,
        sort: AuthorWorkSort.likes,
        keyword: '  Starlight  ',
      );
      await repo.authorPosts(42, 1, keyword: '   ');
      final longKeyword = 'k' * 130;
      await repo.authorPosts(42, 1, keyword: longKeyword);

      expect(queries, [
        {'page': '1', 'size': '20'},
        {'page': '1', 'size': '20', 'sort': 'VIEWS'},
        {
          'page': '2',
          'size': '20',
          'type': 'MUSIC',
          'sort': 'LIKES',
          'keyword': 'Starlight',
        },
        {'page': '1', 'size': '20'},
        {'page': '1', 'size': '20', 'keyword': 'k' * 100},
      ]);
    },
  );

  test(
    'DemoResourceRepository.authorPosts filters by title/tag keyword and sorts by views and likes',
    () async {
      final repo = DemoResourceRepository();
      final authorId = DemoResourceRepository.resources.first.authorId;
      final byViews = await repo.authorPosts(
        authorId,
        1,
        sort: AuthorWorkSort.views,
      );
      for (var i = 1; i < byViews.items.length; i++) {
        expect(byViews.items[i - 1].views >= byViews.items[i].views, isTrue);
      }

      final byLikes = await repo.authorPosts(
        authorId,
        1,
        sort: AuthorWorkSort.likes,
      );
      for (var i = 1; i < byLikes.items.length; i++) {
        expect(byLikes.items[i - 1].likes >= byLikes.items[i].likes, isTrue);
      }

      final firstTitle = DemoResourceRepository.resources
          .firstWhere((r) => r.authorId == authorId)
          .title;
      final query = firstTitle.substring(0, firstTitle.length >= 2 ? 2 : 1);
      final searched = await repo.authorPosts(authorId, 1, keyword: query);
      expect(searched.items, isNotEmpty);
      expect(searched.items.any((item) => item.title.contains(query)), isTrue);
    },
  );
}
