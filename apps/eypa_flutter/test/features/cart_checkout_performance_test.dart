import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/purchase_rejected.dart';
import 'package:eypa/features/mall/cart_checkout_screen.dart';
import 'package:eypa/features/mall/cart_view_model.dart';
import 'package:eypa/features/mall/checkout_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _PerfCartCommerce extends DemoCommerceRepository {
  _PerfCartCommerce(List<CartItem> seed) : _items = List.of(seed);

  final List<CartItem> _items;

  @override
  Future<List<CartItem>> cart() async => List.unmodifiable(_items);

  @override
  Future<CartItem> updateCartQuantity(int itemId, int quantity) async {
    final idx = _items.indexWhere((i) => i.itemId == itemId);
    final old = _items[idx];
    final updated = CartItem(
      itemId: old.itemId,
      skuId: old.skuId,
      productId: old.productId,
      productTitle: old.productTitle,
      skuName: old.skuName,
      priceAmount: old.priceAmount,
      pricePoints: old.pricePoints,
      quantity: quantity,
      maxQuantity: old.maxQuantity,
      available: old.available,
    );
    _items[idx] = updated;
    return updated;
  }

  @override
  Future<void> removeCartItems(List<int> itemIds) async {
    _items.removeWhere((item) => itemIds.contains(item.itemId));
  }

  @override
  Future<CartItem> addToCart({
    required int skuId,
    required int quantity,
  }) async {
    final restored = CartItem(
      itemId: 901,
      skuId: skuId,
      productId: 90,
      productTitle: '恢复商品',
      skuName: '标准版',
      priceAmount: '15.00',
      pricePoints: 50,
      quantity: quantity,
      maxQuantity: 10,
      available: true,
    );
    _items.insert(0, restored);
    return restored;
  }
}

class _PerfCheckoutCommerce extends DemoCommerceRepository {
  _PerfCheckoutCommerce({required this.quotes, required this.seedAddresses});

  List<OrderQuote> quotes;
  List<ShippingAddress> seedAddresses;
  bool rejectOnCheckout = false;

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async => quotes;

  @override
  Future<List<ShippingAddress>> addresses() async =>
      List.unmodifiable(seedAddresses);

  @override
  Future<List<CheckoutReceipt>> checkout({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    int? addressId,
    List<OrderQuote>? quotes,
  }) async {
    if (rejectOnCheckout) {
      throw const PurchaseRejected('库存不足');
    }
    return const [
      CheckoutReceipt(
        id: 1,
        orderNo: 'ORD-1',
        merchantId: 101,
        status: OrderStatus.pendingPayment,
        totalAmount: '120.00',
      ),
    ];
  }
}

void main() {
  group('CartViewModel derived summary caching', () {
    test(
      'caches availableItems identity across reads and selection toggles, and invalidates on item mutations',
      () async {
        const item1 = CartItem(
          itemId: 1,
          skuId: 11,
          productId: 101,
          productTitle: '商品一',
          priceAmount: '25.00',
          pricePoints: 100,
          quantity: 2,
          maxQuantity: 10,
          available: true,
        );
        const item2 = CartItem(
          itemId: 2,
          skuId: 22,
          productId: 102,
          productTitle: '商品二',
          priceAmount: '10.50',
          quantity: 1,
          maxQuantity: 10,
          available: true,
        );
        const unavailable = CartItem(
          itemId: 3,
          skuId: 33,
          productId: 103,
          productTitle: '已下架商品',
          priceAmount: '99.00',
          quantity: 1,
          available: false,
        );

        final repo = _PerfCartCommerce(const [item1, item2, unavailable]);
        final deps = testDependencies(commerce: repo);
        addTearDown(deps.dispose);
        await deps.session.authorize();

        final vm = CartViewModel(repo, deps.session, demo: false);
        addTearDown(vm.dispose);
        await pumpEventQueue();

        final availableAfterLoad = vm.availableItems;
        expect(availableAfterLoad.map((e) => e.itemId), [1, 2]);
        expect(identical(vm.availableItems, availableAfterLoad), isTrue);
        expect(vm.allSelected, isTrue);
        expect(vm.selectedAmount, closeTo(60.50, 0.001));
        expect(vm.selectedPoints, 200);
        expect(vm.selectedSubtotalLabel, '¥60.50 / 200 积分');

        // No-op select does not notify listeners.
        var notifications = 0;
        vm.addListener(() => notifications++);
        vm.select(vm.items.first, true);
        expect(notifications, 0);

        // Deselecting an item updates summary while keeping availableItems cached.
        vm.select(vm.items.first, false);
        expect(notifications, 1);
        expect(identical(vm.availableItems, availableAfterLoad), isTrue);
        expect(vm.allSelected, isFalse);
        expect(vm.selectedAmount, closeTo(10.50, 0.001));
        expect(vm.hasSelectedAmount, isTrue);
        expect(vm.selectedPoints, 0);
        expect(vm.hasSelectedPoints, isFalse);
        expect(vm.selectedSubtotalLabel, '¥10.50');

        // toggleSelectAll keeps availableItems cached and updates summary.
        vm.toggleSelectAll(true);
        expect(identical(vm.availableItems, availableAfterLoad), isTrue);
        expect(vm.allSelected, isTrue);
        expect(vm.selectedSubtotalLabel, '¥60.50 / 200 积分');

        // Updating item quantity invalidates availableItems and recomputes summary.
        await vm.change(vm.items.first, quantity: 3);
        final availableAfterQty = vm.availableItems;
        expect(identical(availableAfterQty, availableAfterLoad), isFalse);
        expect(identical(vm.availableItems, availableAfterQty), isTrue);
        expect(vm.selectedAmount, closeTo(85.50, 0.001));
        expect(vm.selectedPoints, 300);
        expect(vm.selectedSubtotalLabel, '¥85.50 / 300 积分');

        // Removing an item invalidates availableItems and updates summary.
        final removedItem = vm.items.first;
        await vm.change(removedItem);
        final availableAfterRemove = vm.availableItems;
        expect(identical(availableAfterRemove, availableAfterQty), isFalse);
        expect(availableAfterRemove.map((e) => e.itemId), [2]);
        expect(vm.selectedSubtotalLabel, '¥10.50');

        // Restoring an item invalidates availableItems and updates summary.
        await vm.restoreItem(removedItem);
        expect(identical(vm.availableItems, availableAfterRemove), isFalse);
        expect(vm.availableItems.map((e) => e.itemId), [901, 2]);
        expect(vm.allSelected, isTrue);
      },
    );
  });

  group('CheckoutViewModel derived cache identity & invalidation', () {
    const addr1 = ShippingAddress(
      id: 1,
      receiverName: '林晚',
      receiverPhone: '13800138000',
      province: '上海市',
      city: '上海市',
      district: '浦东新区',
      detail: '科苑路 88 号',
      defaultAddress: true,
    );
    const addr2 = ShippingAddress(
      id: 2,
      receiverName: '陈明',
      receiverPhone: '13688882210',
      province: '北京市',
      city: '北京市',
      district: '海淀区',
      detail: '中关村大街 1 号',
    );
    const quoteA = OrderQuote(
      merchantId: 101,
      cashPayable: true,
      pointsPayable: false,
      goodsAmount: '120.00',
      shippingAmount: '0.00',
      totalAmount: '120.00',
      lines: [
        OrderQuoteLine(skuId: 1001, unitPriceAmount: '60.00', quantity: 2),
      ],
    );
    const quoteB = OrderQuote(
      merchantId: 202,
      cashPayable: false,
      pointsPayable: true,
      goodsPoints: 300,
      shippingPoints: 20,
      totalPoints: 320,
      lines: [OrderQuoteLine(skuId: 2001, unitPricePoints: 300, quantity: 1)],
    );

    test(
      'preserves merchantGroups and combinedGrandTotal identity across address changes and invalidates on quote updates',
      () async {
        final repo = _PerfCheckoutCommerce(
          quotes: const [quoteA, quoteB],
          seedAddresses: const [addr1, addr2],
        );
        final deps = testDependencies(commerce: repo);
        addTearDown(deps.dispose);
        await deps.session.authorize();

        final vm = CheckoutViewModel(
          repo,
          deps.session,
          cartItemIds: const [1, 2],
          displayItems: const [
            CheckoutItemDisplay(
              merchantId: 101,
              merchantName: '官方小店',
              skuId: 1001,
              productTitle: '亚克力立牌',
              quantity: 2,
            ),
            CheckoutItemDisplay(
              merchantId: 202,
              merchantName: '星云文创',
              skuId: 2001,
              productTitle: '帆布袋',
              quantity: 1,
            ),
          ],
        );
        addTearDown(vm.dispose);
        await pumpEventQueue();

        final groups1 = vm.merchantGroups;
        final total1 = vm.combinedGrandTotal;
        expect(identical(vm.merchantGroups, groups1), isTrue);
        expect(identical(vm.combinedGrandTotal, total1), isTrue);
        expect(total1.formatted, '¥120.00 / 320 积分');

        // Address selection and refresh do not invalidate quote-derived caches.
        vm.selectAddress(addr2.id);
        expect(identical(vm.merchantGroups, groups1), isTrue);
        expect(identical(vm.combinedGrandTotal, total1), isTrue);

        await vm.refreshAddresses();
        expect(identical(vm.merchantGroups, groups1), isTrue);
        expect(identical(vm.combinedGrandTotal, total1), isTrue);

        // Reloading with updated quotes invalidates both caches.
        repo.quotes = const [quoteA];
        await vm.load();
        final groups2 = vm.merchantGroups;
        final total2 = vm.combinedGrandTotal;
        expect(identical(groups2, groups1), isFalse);
        expect(identical(total2, total1), isFalse);
        expect(identical(vm.merchantGroups, groups2), isTrue);
        expect(identical(vm.combinedGrandTotal, total2), isTrue);
        expect(groups2, hasLength(1));
        expect(total2.formatted, '¥120.00');

        // PurchaseRejected clears quotes and invalidates both caches.
        repo.rejectOnCheckout = true;
        await vm.submit();
        expect(vm.merchantGroups, isEmpty);
        expect(identical(vm.merchantGroups, groups2), isFalse);
        expect(identical(vm.combinedGrandTotal, total2), isFalse);
        expect(vm.combinedGrandTotal.cashPayable, isFalse);
        expect(vm.combinedGrandTotal.pointsPayable, isFalse);
      },
    );
  });

  group('CartScreen & CheckoutScreen scoped rebuilds', () {
    testWidgets(
      'CartScreen checkbox toggle updates toggled checkbox and bottom bar without rebuilding AppBar, ListView, or sibling item',
      (tester) async {
        final repo = _PerfCartCommerce(const [
          CartItem(
            itemId: 1,
            skuId: 11,
            productId: 101,
            productTitle: '商品甲',
            priceAmount: '20.00',
            quantity: 1,
            maxQuantity: 10,
            available: true,
          ),
          CartItem(
            itemId: 2,
            skuId: 22,
            productId: 102,
            productTitle: '商品乙',
            priceAmount: '30.00',
            quantity: 2,
            maxQuantity: 10,
            available: true,
          ),
        ]);
        final deps = testDependencies(commerce: repo);
        addTearDown(deps.dispose);
        await deps.session.authorize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: CartScreen(
              repository: repo,
              session: deps.session,
              images: deps.images,
              onLogin: () {},
              onCheckoutCart: (_) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('¥80.00'), findsOneWidget);
        expect(find.text('去结算 (2)'), findsOneWidget);

        final appBarBefore = tester.widget<AppBar>(find.byType(AppBar));
        final listViewBefore = tester.widget<ListView>(find.byType(ListView));
        final siblingItemFinder = find.byKey(const ValueKey('cart-item-2'));
        final siblingCardBefore = tester.widget<Card>(
          find.descendant(of: siblingItemFinder, matching: find.byType(Card)),
        );
        final siblingCheckboxBefore = tester.widget<Checkbox>(
          find.descendant(
            of: siblingItemFinder,
            matching: find.byType(Checkbox),
          ),
        );

        // Toggle item 1 checkbox off.
        final item1CheckboxFinder = find.descendant(
          of: find.byKey(const ValueKey('cart-item-1')),
          matching: find.byType(Checkbox),
        );
        await tester.tap(item1CheckboxFinder);
        await tester.pumpAndSettle();

        expect(find.text('¥60.00'), findsOneWidget);
        expect(find.text('去结算 (1)'), findsOneWidget);
        expect(tester.widget<Checkbox>(item1CheckboxFinder).value, isFalse);

        // AppBar, ListView, and sibling item's Card & Checkbox were not rebuilt.
        expect(
          identical(tester.widget<AppBar>(find.byType(AppBar)), appBarBefore),
          isTrue,
        );
        expect(
          identical(
            tester.widget<ListView>(find.byType(ListView)),
            listViewBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<Card>(
              find.descendant(
                of: siblingItemFinder,
                matching: find.byType(Card),
              ),
            ),
            siblingCardBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<Checkbox>(
              find.descendant(
                of: siblingItemFinder,
                matching: find.byType(Checkbox),
              ),
            ),
            siblingCheckboxBefore,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'CheckoutScreen uses CustomScrollView with SliverList and isolates merchant cards and summary bar from address selection',
      (tester) async {
        const addr1 = ShippingAddress(
          id: 1,
          receiverName: '林晚',
          receiverPhone: '13800138000',
          province: '上海市',
          city: '上海市',
          district: '浦东新区',
          detail: '科苑路 88 号',
          defaultAddress: true,
        );
        const addr2 = ShippingAddress(
          id: 2,
          receiverName: '陈明',
          receiverPhone: '13688882210',
          province: '北京市',
          city: '北京市',
          district: '海淀区',
          detail: '中关村大街 1 号',
        );
        const quote = OrderQuote(
          merchantId: 101,
          cashPayable: true,
          pointsPayable: false,
          goodsAmount: '120.00',
          shippingAmount: '0.00',
          totalAmount: '120.00',
          lines: [
            OrderQuoteLine(skuId: 1001, unitPriceAmount: '60.00', quantity: 2),
          ],
        );

        final repo = _PerfCheckoutCommerce(
          quotes: const [quote],
          seedAddresses: const [addr1, addr2],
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
              cartItemIds: const [1],
              displayItems: const [
                CheckoutItemDisplay(
                  merchantId: 101,
                  merchantName: '官方小店',
                  skuId: 1001,
                  productTitle: '亚克力立牌',
                  quantity: 2,
                ),
              ],
              onOrderCreated: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CustomScrollView), findsOneWidget);
        expect(find.byType(SliverList), findsOneWidget);

        final appBarBefore = tester.widget<AppBar>(find.byType(AppBar));
        final merchantFinder = find.byKey(
          const ValueKey('checkout-merchant-101'),
        );
        final merchantPaddingBefore = tester.widget<Padding>(merchantFinder);
        final summaryBarFinder = find.byKey(
          const ValueKey('checkout-summary-bar'),
        );
        final summaryBarBefore = tester.widget<DecoratedBox>(summaryBarFinder);

        // Select the second address.
        await tester.tap(find.text('陈明 · 13688882210'));
        await tester.pumpAndSettle();

        // Address selection updated.
        final addr2Tile = find.ancestor(
          of: find.text('陈明 · 13688882210'),
          matching: find.byType(ListTile),
        );
        expect(
          find.descendant(
            of: addr2Tile,
            matching: find.byIcon(Icons.radio_button_checked),
          ),
          findsOneWidget,
        );

        // AppBar, merchant quote card, and sticky summary bottom bar did not rebuild.
        expect(
          identical(tester.widget<AppBar>(find.byType(AppBar)), appBarBefore),
          isTrue,
        );
        expect(
          identical(
            tester.widget<Padding>(merchantFinder),
            merchantPaddingBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<DecoratedBox>(summaryBarFinder),
            summaryBarBefore,
          ),
          isTrue,
        );
      },
    );
  });
}
