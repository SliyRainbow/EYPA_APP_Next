import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _SearchReorderCommerce extends DemoCommerceRepository {
  _SearchReorderCommerce(this.seedOrders);

  final List<ShopOrder> seedOrders;
  final recordedOrderCalls =
      <({int page, OrderStatus? status, String? keyword})>[];
  final addedCartCalls = <({int skuId, int quantity})>[];
  final failingSkuIds = <int>{};
  Completer<CartItem>? addToCartGate;

  @override
  Future<PageSlice<ShopOrder>> orders(
    int page, {
    OrderStatus? status,
    String? keyword,
  }) async {
    recordedOrderCalls.add((page: page, status: status, keyword: keyword));
    if (page > 1) return PageSlice(const [], false);
    final query = (keyword?.trim() ?? '').toLowerCase();
    final filtered = seedOrders
        .where((order) {
          if (status != null && order.status != status) return false;
          if (query.isEmpty) return true;
          return order.orderNo.toLowerCase().contains(query) ||
              order.merchantName.toLowerCase().contains(query) ||
              order.lines.any(
                (line) =>
                    line.productTitle.toLowerCase().contains(query) ||
                    line.skuName.toLowerCase().contains(query),
              );
        })
        .toList(growable: false);
    return PageSlice(filtered, false);
  }

  @override
  Future<ShopOrder> orderDetail(int orderId) async =>
      seedOrders.firstWhere((order) => order.id == orderId);

  @override
  Future<CartItem> addToCart({
    required int skuId,
    required int quantity,
  }) async {
    addedCartCalls.add((skuId: skuId, quantity: quantity));
    if (addToCartGate != null) {
      return addToCartGate!.future;
    }
    if (failingSkuIds.contains(skuId)) {
      throw const ApiException('商品已下架或暂不可购买');
    }
    return CartItem(
      itemId: 900 + skuId,
      skuId: skuId,
      productId: 10,
      productTitle: '商品 $skuId',
      skuName: '默认规格',
      priceAmount: '28.00',
      pricePoints: 280,
      quantity: quantity,
      maxQuantity: 10,
      available: true,
    );
  }
}

List<ShopOrder> _sampleOrders() => [
  ShopOrder(
    id: 201,
    orderNo: 'EYPA202612300201',
    merchantId: 1,
    merchantName: 'EYPA 周边工坊',
    status: OrderStatus.shipped,
    totalAmount: '96.00',
    createdAt: '2026-12-30 10:00',
    lines: const [
      ShopOrderLine(
        id: 1,
        productId: 2,
        skuId: 21,
        productTitle: '坎特洛特同人画册精选',
        skuName: '精装典藏版',
        quantity: 2,
        lineTotalAmount: '68.00',
      ),
      ShopOrderLine(
        id: 2,
        productId: 3,
        skuId: 22,
        productTitle: '已下架限定挂件',
        skuName: '限定款',
        quantity: 1,
        lineTotalAmount: '28.00',
      ),
      ShopOrderLine(
        id: 3,
        productId: 4,
        skuId: null,
        productTitle: '历史赠品卡',
        skuName: '无 SKU',
        quantity: 1,
        lineTotalAmount: '0.00',
      ),
    ],
  ),
  ShopOrder(
    id: 202,
    orderNo: 'EYPA202612300202',
    merchantId: 2,
    merchantName: '云中城小铺',
    status: OrderStatus.fulfilled,
    totalAmount: '28.00',
    createdAt: '2026-12-29 18:00',
    lines: const [
      ShopOrderLine(
        id: 4,
        productId: 5,
        skuId: 31,
        productTitle: '小马谷纪念徽章套装',
        skuName: '暮光闪闪款',
        quantity: 1,
        lineTotalAmount: '28.00',
      ),
    ],
  ),
];

void main() {
  testWidgets(
    'OrdersScreen search bar filters with status, resets to page 1, shows empty state, and clears cleanly',
    (tester) async {
      final commerce = _SearchReorderCommerce(_sampleOrders());
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrdersScreen(
            repository: commerce,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenOrder: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('坎特洛特同人画册精选'), findsOneWidget);
      expect(find.textContaining('小马谷纪念徽章套装'), findsOneWidget);
      expect(commerce.recordedOrderCalls.last, (
        page: 1,
        status: null,
        keyword: null,
      ));

      // Search by keyword.
      await tester.enterText(
        find.byKey(const ValueKey('orders-search-input')),
        '  画册  ',
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('orders-search-clear')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('orders-search-submit')));
      await tester.pumpAndSettle();

      expect(commerce.recordedOrderCalls.last, (
        page: 1,
        status: null,
        keyword: '画册',
      ));
      expect(find.textContaining('坎特洛特同人画册精选'), findsOneWidget);
      expect(find.textContaining('小马谷纪念徽章套装'), findsNothing);

      // Combine with status filter that matches zero orders -> empty state.
      await tester.tap(find.widgetWithText(ChoiceChip, '已完成'));
      await tester.pumpAndSettle();

      expect(commerce.recordedOrderCalls.last, (
        page: 1,
        status: OrderStatus.fulfilled,
        keyword: '画册',
      ));
      expect(find.text('未找到与“画册”相关的订单'), findsOneWidget);

      // Clear search resets keyword and reloads page 1 with active status filter.
      await tester.tap(find.byKey(const ValueKey('orders-search-clear')));
      await tester.pumpAndSettle();

      expect(commerce.recordedOrderCalls.last, (
        page: 1,
        status: OrderStatus.fulfilled,
        keyword: null,
      ));
      expect(find.textContaining('小马谷纪念徽章套装'), findsOneWidget);

      // Max length is enforced at 80 characters.
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('orders-search-input')),
      );
      expect(field.maxLength, 80);
    },
  );

  testWidgets(
    'OrdersScreen Buy Again handles partial failures, disables button in flight, and opens cart from snackbar',
    (tester) async {
      final commerce = _SearchReorderCommerce(_sampleOrders())
        ..failingSkuIds.add(22);
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      var cartOpened = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrdersScreen(
            repository: commerce,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenOrder: (_) async {},
            onOpenCart: () {
              cartOpened++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Test in-flight disabled state on order 202 first.
      final gate = Completer<CartItem>();
      commerce.addToCartGate = gate;
      final btn202 = find.byKey(const ValueKey('order-buy-again-202'));
      await tester.tap(btn202);
      await tester.pump();

      expect(tester.widget<OutlinedButton>(btn202).onPressed, isNull);
      expect(commerce.addedCartCalls, hasLength(1));

      // Second tap while disabled does nothing.
      await tester.tap(btn202, warnIfMissed: false);
      await tester.pump();
      expect(commerce.addedCartCalls, hasLength(1));

      gate.complete(
        const CartItem(
          itemId: 931,
          skuId: 31,
          productId: 5,
          productTitle: '小马谷纪念徽章套装',
          skuName: '暮光闪闪款',
          priceAmount: '28.00',
          pricePoints: 280,
          quantity: 1,
          maxQuantity: 10,
          available: true,
        ),
      );
      commerce.addToCartGate = null;
      await tester.pumpAndSettle();

      expect(find.text('已将 1 件商品加入购物车'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(btn202).onPressed, isNotNull);

      // Now trigger Buy Again on order 201 (1 valid SKU, 1 failing SKU, 1 null skuId).
      commerce.addedCartCalls.clear();
      await tester.tap(find.byKey(const ValueKey('order-buy-again-201')));
      await tester.pumpAndSettle();

      expect(commerce.addedCartCalls, [
        (skuId: 21, quantity: 2),
        (skuId: 22, quantity: 1),
      ]);
      expect(find.text('已将 1 件商品加入购物车，2 件商品暂不可购买已跳过'), findsOneWidget);
      expect(find.text('去购物车'), findsOneWidget);

      await tester.tap(find.text('去购物车'));
      await tester.pumpAndSettle();
      expect(cartOpened, 1);
    },
  );

  testWidgets(
    'OrderDetailScreen Buy Again handles partial failure, disables while in flight, and links to cart',
    (tester) async {
      final commerce = _SearchReorderCommerce(_sampleOrders())
        ..failingSkuIds.add(22);
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      var cartOpened = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 201,
            session: deps.session,
            onOpenCart: () {
              cartOpened++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final buyAgainButton = find.byKey(
        const ValueKey('order-detail-buy-again-201'),
      );
      expect(buyAgainButton, findsOneWidget);

      await tester.scrollUntilVisible(buyAgainButton, 200);
      await tester.tap(buyAgainButton);
      await tester.pumpAndSettle();

      expect(commerce.addedCartCalls, [
        (skuId: 21, quantity: 2),
        (skuId: 22, quantity: 1),
      ]);
      expect(find.text('已将 1 件商品加入购物车，2 件商品暂不可购买已跳过'), findsOneWidget);
      await tester.tap(find.text('去购物车'));
      await tester.pumpAndSettle();
      expect(cartOpened, 1);
    },
  );
}
