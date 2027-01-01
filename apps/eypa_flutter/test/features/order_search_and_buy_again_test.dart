import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/paged_list.dart';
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
  Duration? addToCartDelay;
  bool usePerCallGates = false;
  final perCallGates = <({int skuId, int quantity, Completer<void> gate})>[];
  int inFlightAddToCart = 0;
  int peakInFlightAddToCart = 0;
  final inFlightBySku = <int, int>{};
  final peakInFlightBySku = <int, int>{};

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
    inFlightAddToCart++;
    if (inFlightAddToCart > peakInFlightAddToCart) {
      peakInFlightAddToCart = inFlightAddToCart;
    }
    final skuInFlight = (inFlightBySku[skuId] ?? 0) + 1;
    inFlightBySku[skuId] = skuInFlight;
    final prevPeakSku = peakInFlightBySku[skuId] ?? 0;
    if (skuInFlight > prevPeakSku) {
      peakInFlightBySku[skuId] = skuInFlight;
    }
    try {
      if (addToCartGate != null) {
        return await addToCartGate!.future;
      }
      if (usePerCallGates) {
        final gate = Completer<void>();
        perCallGates.add((skuId: skuId, quantity: quantity, gate: gate));
        await gate.future;
      }
      if (addToCartDelay != null) {
        await Future<void>.delayed(addToCartDelay!);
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
    } finally {
      inFlightAddToCart--;
      inFlightBySku[skuId] = (inFlightBySku[skuId] ?? 1) - 1;
    }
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
    'OrdersScreen search input toggles clear button without rebuilding Scaffold, PagedList, or order cards',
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

      final searchField = find.byKey(const ValueKey('orders-search-input'));
      final clearButton = find.byKey(const ValueKey('orders-search-clear'));
      final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
      final pagedListBefore = tester.widget<PagedList<ShopOrder>>(
        find.byType(PagedList<ShopOrder>),
      );
      final cardsBefore = tester.widgetList<Card>(find.byType(Card)).toList();
      final initialCalls = commerce.recordedOrderCalls.length;

      expect(cardsBefore, hasLength(2));
      expect(clearButton, findsNothing);

      void expectNoOuterOrListRebuild() {
        expect(
          identical(
            tester.widget<Scaffold>(find.byType(Scaffold)),
            scaffoldBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PagedList<ShopOrder>>(
              find.byType(PagedList<ShopOrder>),
            ),
            pagedListBefore,
          ),
          isTrue,
        );
        final cardsNow = tester.widgetList<Card>(find.byType(Card)).toList();
        expect(cardsNow, hasLength(cardsBefore.length));
        for (var i = 0; i < cardsBefore.length; i++) {
          expect(identical(cardsNow[i], cardsBefore[i]), isTrue);
        }
        expect(commerce.recordedOrderCalls, hasLength(initialCalls));
      }

      // Typing intermediate keystrokes shows clear icon without rebuilding list.
      await tester.enterText(searchField, '画');
      await tester.pump();
      expect(clearButton, findsOneWidget);
      expectNoOuterOrListRebuild();

      await tester.enterText(searchField, '画册');
      await tester.pump();
      expect(clearButton, findsOneWidget);
      expectNoOuterOrListRebuild();

      // IME composition update shows clear icon without rebuilding list.
      final controller = tester.widget<TextField>(searchField).controller!;
      controller.value = const TextEditingValue(
        text: '画册',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.pump();
      expect(clearButton, findsOneWidget);
      expectNoOuterOrListRebuild();

      // Tapping clear on unsubmitted text hides clear icon without rebuilding list.
      await tester.tap(clearButton);
      await tester.pump();
      expect(clearButton, findsNothing);
      expect(controller.text, isEmpty);
      expectNoOuterOrListRebuild();

      // Programmatic paste and backspacing to empty toggle clear icon without rebuilding list.
      controller.value = const TextEditingValue(
        text: 'EYPA202612300201',
        selection: TextSelection.collapsed(offset: 16),
      );
      await tester.pump();
      expect(clearButton, findsOneWidget);
      expectNoOuterOrListRebuild();

      await tester.enterText(searchField, '');
      await tester.pump();
      expect(clearButton, findsNothing);
      expectNoOuterOrListRebuild();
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

  testWidgets(
    'OrdersScreen Buy Again runs up to 4 concurrent addToCart calls for 6 valid SKUs',
    (tester) async {
      final sixSkuOrder = ShopOrder(
        id: 301,
        orderNo: 'EYPA202612300301',
        merchantId: 1,
        merchantName: 'EYPA 周边工坊',
        status: OrderStatus.fulfilled,
        totalAmount: '168.00',
        createdAt: '2026-12-30 12:00',
        lines: List<ShopOrderLine>.generate(
          6,
          (index) => ShopOrderLine(
            id: 100 + index,
            productId: 10 + index,
            skuId: 101 + index,
            productTitle: '并发测试商品 ${index + 1}',
            skuName: '标准版',
            quantity: index + 1,
            lineTotalAmount: '28.00',
          ),
        ),
      );
      final commerce = _SearchReorderCommerce([sixSkuOrder])
        ..usePerCallGates = true;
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

      final buyAgainBtn = find.byKey(const ValueKey('order-buy-again-301'));
      await tester.tap(buyAgainBtn);
      await tester.pump();

      // Bounded worker pool starts exactly 4 calls immediately (not 1, not 6).
      expect(commerce.inFlightAddToCart, 4);
      expect(commerce.peakInFlightAddToCart, 4);
      expect(commerce.perCallGates.map((entry) => entry.skuId).toList(), [
        101,
        102,
        103,
        104,
      ]);
      expect(tester.widget<OutlinedButton>(buyAgainBtn).onPressed, isNull);

      // Complete the first 4 calls; remaining 2 SKUs should dispatch immediately.
      for (var i = 0; i < 4; i++) {
        commerce.perCallGates[i].gate.complete();
      }
      await tester.pump();

      expect(commerce.inFlightAddToCart, 2);
      expect(commerce.peakInFlightAddToCart, 4);
      expect(commerce.perCallGates.map((entry) => entry.skuId).toList(), [
        101,
        102,
        103,
        104,
        105,
        106,
      ]);

      // Complete the remaining 2 calls.
      commerce.perCallGates[4].gate.complete();
      commerce.perCallGates[5].gate.complete();
      await tester.pumpAndSettle();

      expect(commerce.inFlightAddToCart, 0);
      expect(commerce.peakInFlightAddToCart, 4);
      expect(find.text('已将 6 件商品加入购物车'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(buyAgainBtn).onPressed, isNotNull);
    },
  );

  testWidgets(
    'OrdersScreen Buy Again serializes duplicate SKUs, clamps quantities, and counts partial failures accurately',
    (tester) async {
      final mixedOrder = ShopOrder(
        id: 302,
        orderNo: 'EYPA202612300302',
        merchantId: 1,
        merchantName: 'EYPA 周边工坊',
        status: OrderStatus.fulfilled,
        totalAmount: '120.00',
        createdAt: '2026-12-30 13:00',
        lines: const [
          ShopOrderLine(
            id: 201,
            productId: 21,
            skuId: 51,
            productTitle: '重复 SKU 商品',
            skuName: 'A款',
            quantity: 2,
            lineTotalAmount: '40.00',
          ),
          ShopOrderLine(
            id: 202,
            productId: 22,
            skuId: 52,
            productTitle: '下架失败商品',
            skuName: 'B款',
            quantity: 1,
            lineTotalAmount: '20.00',
          ),
          ShopOrderLine(
            id: 203,
            productId: 23,
            skuId: null,
            productTitle: '无 SKU 赠品',
            skuName: '赠品',
            quantity: 1,
            lineTotalAmount: '0.00',
          ),
          ShopOrderLine(
            id: 204,
            productId: 21,
            skuId: 51,
            productTitle: '重复 SKU 商品',
            skuName: 'A款',
            quantity: 0,
            lineTotalAmount: '20.00',
          ),
          ShopOrderLine(
            id: 205,
            productId: 24,
            skuId: 53,
            productTitle: '并发正常商品',
            skuName: 'C款',
            quantity: 3,
            lineTotalAmount: '40.00',
          ),
        ],
      );
      final commerce = _SearchReorderCommerce([mixedOrder])
        ..failingSkuIds.add(52)
        ..usePerCallGates = true;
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

      await tester.tap(find.byKey(const ValueKey('order-buy-again-302')));
      await tester.pump();

      // 3 distinct valid SKUs (51, 52, 53) run concurrently, while the second
      // line for skuId 51 waits until the first skuId 51 call completes.
      expect(commerce.inFlightAddToCart, 3);
      expect(commerce.inFlightBySku[51], 1);
      expect(commerce.peakInFlightBySku[51], 1);
      expect(
        commerce.perCallGates
            .map((entry) => (skuId: entry.skuId, quantity: entry.quantity))
            .toList(),
        [
          (skuId: 51, quantity: 2),
          (skuId: 52, quantity: 1),
          (skuId: 53, quantity: 3),
        ],
      );

      // Complete failing sku 52 and normal sku 53 first; second sku 51 must still wait.
      commerce.perCallGates[1].gate.complete();
      commerce.perCallGates[2].gate.complete();
      await tester.pump();

      expect(commerce.perCallGates, hasLength(3));
      expect(commerce.inFlightBySku[51], 1);

      // Complete first sku 51 call -> second sku 51 call dispatches with clamped quantity 1.
      commerce.perCallGates[0].gate.complete();
      await tester.pump();

      expect(commerce.perCallGates, hasLength(4));
      expect(commerce.perCallGates[3].skuId, 51);
      expect(commerce.perCallGates[3].quantity, 1);
      expect(commerce.peakInFlightBySku[51], 1);

      commerce.perCallGates[3].gate.complete();
      await tester.pumpAndSettle();

      expect(commerce.peakInFlightBySku[51], 1);
      expect(find.text('已将 3 件商品加入购物车，2 件商品暂不可购买已跳过'), findsOneWidget);
    },
  );

  testWidgets(
    'OrdersScreen Buy Again completes 6 SKUs with 50ms latency in 2 round trips (100ms)',
    (tester) async {
      final sixSkuOrder = ShopOrder(
        id: 303,
        orderNo: 'EYPA202612300303',
        merchantId: 1,
        merchantName: 'EYPA 周边工坊',
        status: OrderStatus.fulfilled,
        totalAmount: '168.00',
        createdAt: '2026-12-30 14:00',
        lines: List<ShopOrderLine>.generate(
          6,
          (index) => ShopOrderLine(
            id: 300 + index,
            productId: 30 + index,
            skuId: 201 + index,
            productTitle: '耗时测试商品 ${index + 1}',
            skuName: '标准版',
            quantity: 1,
            lineTotalAmount: '28.00',
          ),
        ),
      );
      final commerce = _SearchReorderCommerce([sixSkuOrder])
        ..addToCartDelay = const Duration(milliseconds: 50);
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

      final buyAgainBtn = find.byKey(const ValueKey('order-buy-again-303'));
      await tester.tap(buyAgainBtn);
      await tester.pump();

      // After 1 round trip (50ms), wave 1 (4 SKUs) finishes and wave 2 (2 SKUs) is in flight.
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('已将 6 件商品加入购物车'), findsNothing);
      expect(tester.widget<OutlinedButton>(buyAgainBtn).onPressed, isNull);

      // After 2 round trips (100ms total), all 6 SKUs finish (vs 300ms serially).
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(commerce.peakInFlightAddToCart, 4);
      expect(find.text('已将 6 件商品加入购物车'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(buyAgainBtn).onPressed, isNotNull);
    },
  );
}
