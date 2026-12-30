import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/mall/after_sale_apply_screen.dart';
import 'package:eypa/features/mall/cart_checkout_screen.dart';
import 'package:eypa/features/mall/checkout_view_model.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

class _MultiMerchantCheckoutCommerce extends DemoCommerceRepository {
  _MultiMerchantCheckoutCommerce({
    required this.seedQuotes,
    this.seedOrders = const [],
  });

  static const _defaultAddresses = [
    ShippingAddress(
      id: 1,
      receiverName: '林小夏',
      receiverPhone: '13800006210',
      province: '上海市',
      city: '上海市',
      district: '浦东新区',
      detail: '张江高科技园区科苑路 88 号',
      defaultAddress: true,
    ),
  ];

  final List<OrderQuote> seedQuotes;
  final List<ShopOrder> seedOrders;

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async => seedQuotes;

  @override
  Future<List<ShippingAddress>> addresses() async => _defaultAddresses;

  @override
  Future<PageSlice<ShopOrder>> orders(
    int page, {
    OrderStatus? status,
    String? keyword,
  }) async => PageSlice(page == 1 ? seedOrders : const [], false);

  @override
  Future<ShopOrder> orderDetail(int orderId) async =>
      seedOrders.firstWhere((o) => o.id == orderId);
}

void main() {
  test(
    'NextCommerceRepository decodes OrderQuote lines and free-shipping thresholds',
    () async {
      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/commerce/orders/quote');
        return [
          {
            'merchantId': '101',
            'cashPayable': true,
            'pointsPayable': false,
            'goodsAmount': '165.00',
            'goodsPoints': 0,
            'discountAmount': '15.00',
            'shippingAmount': '0.00',
            'shippingPoints': 0,
            'totalAmount': '150.00',
            'totalPoints': 0,
            'freeShippingOverAmount': '99.00',
            'freeShippingOverPoints': null,
            'lines': [
              {
                'skuId': '1001',
                'unitPriceAmount': '68.00',
                'unitPricePoints': null,
                'quantity': 2,
              },
              {
                'skuId': '1002',
                'unitPriceAmount': '29.00',
                'unitPricePoints': null,
                'quantity': 1,
              },
            ],
          },
          {
            'merchantId': '202',
            'cashPayable': false,
            'pointsPayable': true,
            'goodsAmount': '0.00',
            'goodsPoints': 320,
            'discountAmount': '0.00',
            'shippingAmount': '0.00',
            'shippingPoints': 20,
            'totalAmount': '0.00',
            'totalPoints': 340,
            'freeShippingOverAmount': null,
            'freeShippingOverPoints': 500,
            'lines': [
              {
                'skuId': '2001',
                'unitPriceAmount': null,
                'unitPricePoints': 320,
                'quantity': 1,
              },
            ],
          },
        ];
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();

      final quotes = await NextCommerceRepository(
        fixture.client,
      ).quoteOrders(cartItemIds: const [1, 2, 3]);

      expect(quotes, hasLength(2));
      expect(quotes[0].merchantId, 101);
      expect(quotes[0].freeShippingOverAmount, '99.00');
      expect(quotes[0].freeShippingOverPoints, isNull);
      expect(quotes[0].lines, hasLength(2));
      expect(quotes[0].lines[0].skuId, 1001);
      expect(quotes[0].lines[0].unitPriceAmount, '68.00');
      expect(quotes[0].lines[0].unitPricePoints, isNull);
      expect(quotes[0].lines[0].quantity, 2);

      expect(quotes[1].merchantId, 202);
      expect(quotes[1].cashPayable, isFalse);
      expect(quotes[1].pointsPayable, isTrue);
      expect(quotes[1].shippingPoints, 20);
      expect(quotes[1].freeShippingOverPoints, 500);
      expect(quotes[1].lines.single.skuId, 2001);
      expect(quotes[1].lines.single.unitPriceAmount, isNull);
      expect(quotes[1].lines.single.unitPricePoints, 320);
    },
  );

  test(
    'CheckoutViewModel overlays authoritative quote line prices, computes grand total, and falls back when metadata is absent',
    () async {
      const cashQuote = OrderQuote(
        merchantId: 101,
        cashPayable: true,
        pointsPayable: false,
        goodsAmount: '165.00',
        discountAmount: '15.00',
        shippingAmount: '0.00',
        totalAmount: '150.00',
        freeShippingOverAmount: '99.00',
        lines: [
          OrderQuoteLine(skuId: 1001, unitPriceAmount: '68.00', quantity: 2),
          OrderQuoteLine(skuId: 1002, unitPriceAmount: '29.00', quantity: 1),
        ],
      );
      const pointsQuote = OrderQuote(
        merchantId: 202,
        cashPayable: false,
        pointsPayable: true,
        goodsPoints: 320,
        shippingPoints: 20,
        totalPoints: 340,
        freeShippingOverPoints: 500,
        lines: [OrderQuoteLine(skuId: 2001, unitPricePoints: 320, quantity: 1)],
      );

      final repo = _MultiMerchantCheckoutCommerce(
        seedQuotes: const [cashQuote, pointsQuote],
      );
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      // Metadata carries stale cart price (¥99.00); quote.lines (¥68.00) must win.
      final vm = CheckoutViewModel(
        repo,
        deps.session,
        cartItemIds: const [1, 2, 3],
        displayItems: const [
          CheckoutItemDisplay(
            merchantId: 101,
            merchantName: '官方小店',
            skuId: 1001,
            productTitle: '限定亚克力立牌',
            skuName: '暮色款 · 标准版',
            quantity: 2,
            unitPriceAmount: '99.00',
          ),
          CheckoutItemDisplay(
            merchantId: 202,
            merchantName: '星云文创馆',
            skuId: 2001,
            productTitle: '社区纪念帆布袋',
            skuName: '米白色',
            quantity: 1,
            unitPricePoints: 400,
          ),
        ],
      );
      addTearDown(vm.dispose);
      await pumpEventQueue();

      final groups = vm.merchantGroups;
      expect(groups, hasLength(2));
      expect(groups[0].merchantName, '官方小店');
      expect(groups[0].freeShippingNotice, '已满 ¥99.00，享包邮');
      expect(groups[0].lines[0].productTitle, '限定亚克力立牌');
      expect(groups[0].lines[0].unitPriceAmount, '68.00');
      // Missing metadata for SKU 1002 falls back cleanly to SKU label.
      expect(groups[0].lines[1].productTitle, '商品规格 #1002');
      expect(groups[0].lines[1].unitPriceAmount, '29.00');

      expect(groups[1].merchantName, '星云文创馆');
      expect(groups[1].freeShippingNotice, '满 500 积分包邮，还差 180 积分');
      expect(groups[1].lines.single.productTitle, '社区纪念帆布袋');
      expect(groups[1].lines.single.unitPricePoints, 320);

      expect(vm.combinedGrandTotal.formatted, '¥150.00 / 340 积分');
    },
  );

  testWidgets(
    'CheckoutScreen renders merchant cards, item rows, free-shipping hints, points shipping without ¥0.00, and combined grand total',
    (tester) async {
      const cashQuote = OrderQuote(
        merchantId: 101,
        cashPayable: true,
        pointsPayable: false,
        goodsAmount: '165.00',
        discountAmount: '15.00',
        shippingAmount: '0.00',
        totalAmount: '150.00',
        freeShippingOverAmount: '99.00',
        lines: [
          OrderQuoteLine(skuId: 1001, unitPriceAmount: '68.00', quantity: 2),
          OrderQuoteLine(skuId: 1002, unitPriceAmount: '29.00', quantity: 1),
        ],
      );
      const pointsQuote = OrderQuote(
        merchantId: 202,
        cashPayable: false,
        pointsPayable: true,
        goodsAmount: '0.00',
        goodsPoints: 320,
        shippingAmount: '0.00',
        shippingPoints: 20,
        totalAmount: '0.00',
        totalPoints: 340,
        lines: [OrderQuoteLine(skuId: 2001, unitPricePoints: 320, quantity: 1)],
      );

      final repo = _MultiMerchantCheckoutCommerce(
        seedQuotes: const [cashQuote, pointsQuote],
      );
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CheckoutScreen(
            repository: repo,
            session: deps.session,
            images: deps.images,
            cartItemIds: const [1, 2, 3],
            displayItems: const [
              CheckoutItemDisplay(
                merchantId: 101,
                merchantName: '官方小店',
                skuId: 1001,
                productTitle: '限定亚克力立牌',
                skuName: '暮色款 · 标准版',
                quantity: 2,
              ),
              CheckoutItemDisplay(
                merchantId: 101,
                merchantName: '官方小店',
                skuId: 1002,
                productTitle: '定制徽章套装',
                skuName: '三枚装',
                quantity: 1,
              ),
              CheckoutItemDisplay(
                merchantId: 202,
                merchantName: '星云文创馆',
                skuId: 2001,
                productTitle: '社区纪念帆布袋',
                skuName: '米白色',
                quantity: 1,
              ),
            ],
            onOrderCreated: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('官方小店'), findsOneWidget);
      expect(find.text('限定亚克力立牌'), findsOneWidget);
      expect(find.text('暮色款 · 标准版'), findsOneWidget);
      expect(find.text('¥68.00'), findsOneWidget);
      expect(find.text('×2'), findsOneWidget);
      expect(find.text('定制徽章套装'), findsOneWidget);
      expect(find.text('已满 ¥99.00，享包邮'), findsOneWidget);
      expect(find.text('-¥15.00'), findsOneWidget);
      expect(find.text('包邮 (¥0.00)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('星云文创馆'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('星云文创馆'), findsOneWidget);
      expect(find.text('社区纪念帆布袋'), findsOneWidget);
      expect(find.text('320 积分'), findsWidgets);
      expect(find.text('20 积分'), findsOneWidget);
      expect(find.text('340 积分'), findsOneWidget);
      expect(find.textContaining('¥0.00 / 340'), findsNothing);

      expect(find.text('合并应付'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('checkout-grand-total')),
        findsOneWidget,
      );
      expect(find.text('¥150.00 / 340 积分'), findsOneWidget);
      expect(find.text('提交订单'), findsOneWidget);
    },
  );

  testWidgets(
    'Points-only CheckoutScreen, OrdersScreen, OrderDetailScreen, CheckoutResultsScreen, and AfterSaleApplyScreen omit ¥0.00',
    (tester) async {
      final pointsOrder = ShopOrder(
        id: 77,
        orderNo: 'PTS-77',
        merchantId: 202,
        merchantName: '星云文创馆',
        status: OrderStatus.paid,
        totalAmount: '0.00',
        totalPoints: 340,
        shippingAmount: '0.00',
        shippingPoints: 20,
        createdAt: '2026-12-29',
        lines: const [
          ShopOrderLine(
            id: 1,
            productTitle: '社区纪念帆布袋',
            skuName: '米白色',
            unitPricePoints: 320,
            quantity: 1,
            lineTotalPoints: 320,
          ),
        ],
      );
      const pointsQuote = OrderQuote(
        merchantId: 202,
        cashPayable: false,
        pointsPayable: true,
        goodsAmount: '0.00',
        goodsPoints: 320,
        shippingAmount: '0.00',
        shippingPoints: 20,
        totalAmount: '0.00',
        totalPoints: 340,
        lines: [OrderQuoteLine(skuId: 2001, unitPricePoints: 320, quantity: 1)],
      );
      final repo = _MultiMerchantCheckoutCommerce(
        seedQuotes: const [pointsQuote],
        seedOrders: [pointsOrder],
      );
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      // 1. Points-only CheckoutScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CheckoutScreen(
            repository: repo,
            session: deps.session,
            items: const [(skuId: 2001, quantity: 1)],
            onOrderCreated: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('¥0.00'), findsNothing);
      expect(find.text('340 积分'), findsWidgets);

      // 2. OrdersScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrdersScreen(
            repository: repo,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenOrder: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('合计 340 积分'), findsOneWidget);
      expect(find.textContaining('¥0.00'), findsNothing);

      // 3. OrderDetailScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            repository: repo,
            orderId: 77,
            session: deps.session,
            images: deps.images,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('合计：340 积分'), findsOneWidget);
      expect(find.textContaining('¥0.00'), findsNothing);

      // 4. CheckoutResultsScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CheckoutResultsScreen(
            receipts: const [
              CheckoutReceipt(
                id: 77,
                orderNo: 'PTS-77',
                merchantId: 202,
                status: OrderStatus.pendingPayment,
                totalAmount: '0.00',
                totalPoints: 340,
                cashPayable: false,
                pointsPayable: true,
              ),
            ],
            session: deps.session,
            generation: deps.session.generation,
            onOpen: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('340 积分'), findsOneWidget);
      expect(find.textContaining('¥0.00'), findsNothing);

      // 5. AfterSaleApplyScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AfterSaleApplyScreen(
            repository: repo,
            order: pointsOrder,
            session: deps.session,
            imagePicker: deps.imagePicker,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('整单退款金额：340 积分'), findsOneWidget);
      expect(find.textContaining('¥0.00'), findsNothing);
    },
  );
}
