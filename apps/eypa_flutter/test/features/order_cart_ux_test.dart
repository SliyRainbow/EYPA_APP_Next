import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/mall/cart_checkout_screen.dart';
import 'package:eypa/features/mall/cart_view_model.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/platform/oauth/oauth_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _TestProfileRepo extends DemoProfileRepository {
  _TestProfileRepo({required this.balance, required this.points});

  final String balance;
  final String points;

  @override
  Future<UserProfile> getMyProfile() async =>
      UserProfile(1, 'buyer', '', '', '', points: points, balance: balance);
}

class _TestOrderCommerce extends DemoCommerceRepository {
  _TestOrderCommerce({this.totalAmount = '50.00', this.totalPoints = 500});

  OrderStatus status = OrderStatus.pendingPayment;
  final String totalAmount;
  final int totalPoints;
  final actions = <String>[];
  Completer<ShopOrder>? payBalanceGate;

  ShopOrder _order(int id, OrderStatus currentStatus) => ShopOrder(
    id: id,
    orderNo: 'ORD-$id',
    merchantId: 1,
    merchantName: 'EYPA 周边工坊',
    status: currentStatus,
    totalAmount: totalAmount,
    totalPoints: totalPoints,
    lines: const [
      ShopOrderLine(
        id: 1,
        productTitle: '限定徽章',
        skuName: '暮光款',
        unitPriceAmount: '50.00',
        unitPricePoints: 500,
      ),
    ],
  );

  @override
  Future<ShopOrder> orderDetail(int orderId) async => _order(orderId, status);

  @override
  Future<ShopOrder> cancelOrder(int orderId) async {
    actions.add('cancel');
    status = OrderStatus.cancelled;
    return _order(orderId, status);
  }

  @override
  Future<ShopOrder> payOrderWithWallet(
    int orderId, {
    required bool usePoints,
  }) async {
    actions.add(usePoints ? 'payPoints' : 'payBalance');
    if (!usePoints && payBalanceGate != null) {
      return payBalanceGate!.future;
    }
    status = OrderStatus.paid;
    return _order(orderId, status);
  }

  @override
  Future<ShopOrder> confirmReceipt(int orderId) async {
    actions.add('confirm');
    status = OrderStatus.fulfilled;
    return _order(orderId, status);
  }
}

class _FakeOAuthLauncher implements OAuthLauncher {
  final openedUrls = <Uri>[];
  Object? openError;

  @override
  Future<Uri> callbackUri() async => Uri.parse('eypa://oauth/callback');

  @override
  Future<Uri> paymentReturnUri() async => Uri.parse('eypa://payment/return');

  @override
  Future<void> openBrowser(Uri url) async {
    if (openError != null) throw openError!;
    openedUrls.add(url);
  }

  @override
  Stream<Uri> get callbacks => const Stream<Uri>.empty();

  @override
  Stream<Uri> get paymentCallbacks => const Stream<Uri>.empty();

  @override
  void dispose() {}
}

class _TrackingNavOrderCommerce extends DemoCommerceRepository {
  _TrackingNavOrderCommerce({this.detailOrder, this.ordersByStatus = const {}});

  final ShopOrder? detailOrder;
  final Map<OrderStatus?, List<ShopOrder>> ordersByStatus;
  final queriedStatuses = <OrderStatus?>[];

  @override
  Future<PageSlice<ShopOrder>> orders(
    int page, {
    OrderStatus? status,
    String? keyword,
  }) async {
    queriedStatuses.add(status);
    if (page > 1) return PageSlice(const [], false);
    return PageSlice(ordersByStatus[status] ?? const [], false);
  }

  @override
  Future<ShopOrder> orderDetail(int orderId) async => detailOrder!;
}

class _TestCartCommerce extends DemoCommerceRepository {
  _TestCartCommerce(List<CartItem> seed) : _items = List.of(seed);

  final List<CartItem> _items;
  final removedIds = <List<int>>[];
  final addedCalls = <({int skuId, int quantity})>[];
  Completer<CartItem>? quantityGate;

  @override
  Future<List<CartItem>> cart() async => List.unmodifiable(_items);

  @override
  Future<CartItem> updateCartQuantity(int itemId, int quantity) async {
    if (quantityGate != null) return quantityGate!.future;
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
    removedIds.add(List.of(itemIds));
    _items.removeWhere((item) => itemIds.contains(item.itemId));
  }

  @override
  Future<CartItem> addToCart({
    required int skuId,
    required int quantity,
  }) async {
    addedCalls.add((skuId: skuId, quantity: quantity));
    final restored = CartItem(
      itemId: 501,
      skuId: skuId,
      productId: 10,
      productTitle: '暮光徽章',
      skuName: '标准版',
      priceAmount: '19.90',
      pricePoints: 100,
      quantity: quantity,
      maxQuantity: 10,
      available: true,
    );
    _items.insert(0, restored);
    return restored;
  }
}

void main() {
  testWidgets(
    'OrderDetailScreen shows confirmation dialog with balance/points preview and insufficient-funds notice, and cancels cleanly',
    (tester) async {
      final commerce = _TestOrderCommerce(
        totalAmount: '50.00',
        totalPoints: 500,
      );
      final profiles = _TestProfileRepo(balance: '12.50', points: '120');
      final deps = testDependencies(commerce: commerce, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 7,
            session: deps.session,
            profiles: profiles,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Balance payment dialog shows payable amount, current balance, and insufficient-funds notice.
      await tester.tap(find.text('余额支付'));
      await tester.pumpAndSettle();
      expect(find.text('确认余额支付'), findsOneWidget);
      expect(find.text('应付金额：¥50.00'), findsOneWidget);
      expect(find.text('当前钱包余额：¥12.50'), findsOneWidget);
      expect(find.textContaining('当前余额不足'), findsOneWidget);

      // Dismissing does not invoke repository.
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(commerce.actions, isEmpty);

      // Points payment dialog shows payable points, current points, and insufficient-points notice.
      await tester.tap(find.text('积分支付'));
      await tester.pumpAndSettle();
      expect(find.text('确认积分支付'), findsOneWidget);
      expect(find.text('应付积分：500 积分'), findsOneWidget);
      expect(find.text('当前可用积分：120 积分'), findsOneWidget);
      expect(find.textContaining('当前积分不足'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(commerce.actions, isEmpty);
    },
  );

  testWidgets(
    'OrderDetailScreen shows inline spinner only on the active button while disabling sibling buttons',
    (tester) async {
      final gate = Completer<ShopOrder>();
      final commerce = _TestOrderCommerce()..payBalanceGate = gate;
      final profiles = _TestProfileRepo(balance: '200.00', points: '1000');
      final deps = testDependencies(commerce: commerce, profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 8,
            session: deps.session,
            profiles: profiles,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('余额支付'));
      await tester.pumpAndSettle();
      expect(find.textContaining('当前余额不足'), findsNothing);

      await tester.tap(find.text('确认支付'));
      await tester.pump();

      // Active button (余额支付) shows a single inline spinner; sibling buttons are disabled.
      final balanceButton = find.ancestor(
        of: find.text('余额支付'),
        matching: find.byType(FilledButton),
      );
      final pointsButton = find.ancestor(
        of: find.text('积分支付'),
        matching: find.byType(FilledButton),
      );
      final cancelButton = find.ancestor(
        of: find.text('取消订单'),
        matching: find.byType(OutlinedButton),
      );

      expect(
        find.descendant(
          of: balanceButton,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: pointsButton,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      expect(tester.widget<FilledButton>(pointsButton).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(cancelButton).onPressed, isNull);

      gate.complete(
        ShopOrder(
          id: 8,
          orderNo: 'ORD-8',
          merchantId: 1,
          status: OrderStatus.paid,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('余额支付成功'), findsOneWidget);
    },
  );

  test(
    'CartViewModel computes select-all and selected subtotals accurately',
    () async {
      final commerce = _TestCartCommerce(const [
        CartItem(
          itemId: 1,
          skuId: 11,
          productId: 10,
          productTitle: '商品A',
          priceAmount: '19.90',
          pricePoints: 100,
          quantity: 2,
          available: true,
        ),
        CartItem(
          itemId: 2,
          skuId: 22,
          productId: 20,
          productTitle: '商品B',
          priceAmount: '10.10',
          quantity: 1,
          available: true,
        ),
        CartItem(
          itemId: 3,
          skuId: 33,
          productId: 30,
          productTitle: '已下架商品',
          priceAmount: '99.00',
          quantity: 1,
          available: false,
        ),
      ]);
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      final vm = CartViewModel(commerce, deps.session, demo: false);
      addTearDown(vm.dispose);
      await pumpEventQueue();

      expect(vm.allSelected, isTrue);
      expect(vm.selectedIds, {1, 2});
      expect(vm.selectedAmount, closeTo(49.90, 0.001));
      expect(vm.selectedPoints, 200);
      expect(vm.selectedSubtotalLabel, '¥49.90 / 200 积分');

      vm.toggleSelectAll(false);
      expect(vm.allSelected, isFalse);
      expect(vm.selectedIds, isEmpty);
      expect(vm.selectedAmount, 0);
      expect(vm.selectedPoints, 0);
      expect(vm.selectedSubtotalLabel, '¥0.00');

      vm.toggleSelectAll(true);
      expect(vm.allSelected, isTrue);
      expect(vm.selectedIds, {1, 2});
    },
  );

  testWidgets(
    'CartScreen supports select-all, live subtotal, product navigation, delete undo, unavailable confirm, and inline spinner',
    (tester) async {
      final commerce = _TestCartCommerce(const [
        CartItem(
          itemId: 1,
          skuId: 11,
          productId: 10,
          productTitle: '暮光徽章',
          skuName: '标准版',
          priceAmount: '19.90',
          pricePoints: 100,
          quantity: 1,
          maxQuantity: 10,
          available: true,
        ),
        CartItem(
          itemId: 2,
          skuId: 22,
          productId: 20,
          productTitle: '绝版挂件',
          skuName: '限量',
          priceAmount: '30.00',
          quantity: 1,
          available: false,
          unavailableReason: '已下架',
        ),
      ]);
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      StorefrontProduct? openedProduct;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CartScreen(
            repository: commerce,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onCheckoutCart: (_) async {},
            onOpenProduct: (p) => openedProduct = p,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Summary bar shows 全选 and initial subtotal.
      expect(find.text('全选'), findsOneWidget);
      expect(find.text('¥19.90 / 100 积分'), findsAtLeastNWidgets(1));

      // Tapping item card navigates to ProductDetailScreen via onOpenProduct.
      await tester.tap(find.text('暮光徽章'));
      await tester.pumpAndSettle();
      expect(openedProduct?.id, 10);
      expect(openedProduct?.title, '暮光徽章');

      // Quantity update shows inline spinner while in flight and updates subtotal on completion.
      final qtyGate = Completer<CartItem>();
      commerce.quantityGate = qtyGate;
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      qtyGate.complete(
        const CartItem(
          itemId: 1,
          skuId: 11,
          productId: 10,
          productTitle: '暮光徽章',
          skuName: '标准版',
          priceAmount: '19.90',
          pricePoints: 100,
          quantity: 2,
          maxQuantity: 10,
          available: true,
        ),
      );
      commerce.quantityGate = null;
      await tester.pumpAndSettle();
      expect(find.text('¥39.80 / 200 积分'), findsOneWidget);

      // Select-all toggle unselects all and resets subtotal to ¥0.00.
      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('¥0.00'), findsOneWidget);
      expect(find.text('去结算 (0)'), findsOneWidget);

      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('去结算 (1)'), findsOneWidget);

      // Deleting available item shows Undo SnackBar and restores via addToCart.
      await tester.tap(find.byTooltip('删除').first);
      await tester.pumpAndSettle();
      expect(commerce.removedIds.last, [1]);
      expect(find.text('已移除「暮光徽章」'), findsOneWidget);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(commerce.addedCalls, hasLength(1));
      expect(commerce.addedCalls.single.skuId, 11);
      expect(commerce.addedCalls.single.quantity, 2);
      expect(find.text('暮光徽章'), findsOneWidget);

      // Deleting unavailable item opens confirmation AlertDialog instead of silent removal.
      await tester.tap(find.byTooltip('删除').last);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('移除商品'), findsOneWidget);
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(commerce.removedIds.last, [2]);
      expect(find.text('绝版挂件'), findsNothing);
    },
  );

  testWidgets(
    'OrdersScreen exposes 已取消 and 已退款 filters and queries repository with closed statuses',
    (tester) async {
      final cancelledOrder = ShopOrder(
        id: 301,
        orderNo: 'ORD-301',
        merchantId: 1,
        merchantName: '已取消店铺',
        status: OrderStatus.cancelled,
        totalAmount: '25.00',
        lines: const [
          ShopOrderLine(id: 1, productTitle: '取消商品', skuName: '默认款'),
        ],
      );
      final refundedOrder = ShopOrder(
        id: 302,
        orderNo: 'ORD-302',
        merchantId: 2,
        merchantName: '已退款店铺',
        status: OrderStatus.refunded,
        totalAmount: '45.00',
        lines: const [
          ShopOrderLine(id: 2, productTitle: '退款商品', skuName: '标准款'),
        ],
      );
      final commerce = _TrackingNavOrderCommerce(
        ordersByStatus: {
          null: [cancelledOrder, refundedOrder],
          OrderStatus.cancelled: [cancelledOrder],
          OrderStatus.refunded: [refundedOrder],
        },
      );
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

      final cancelledChip = find.widgetWithText(ChoiceChip, '已取消');
      final refundedChip = find.widgetWithText(ChoiceChip, '已退款');
      expect(cancelledChip, findsOneWidget);
      expect(refundedChip, findsOneWidget);

      await tester.ensureVisible(cancelledChip);
      await tester.tap(cancelledChip);
      await tester.pumpAndSettle();
      expect(commerce.queriedStatuses, contains(OrderStatus.cancelled));
      expect(find.text('已取消店铺'), findsOneWidget);
      expect(find.text('已退款店铺'), findsNothing);

      await tester.ensureVisible(refundedChip);
      await tester.tap(refundedChip);
      await tester.pumpAndSettle();
      expect(commerce.queriedStatuses, contains(OrderStatus.refunded));
      expect(find.text('已退款店铺'), findsOneWidget);
      expect(find.text('已取消店铺'), findsNothing);
    },
  );

  testWidgets(
    'OrderDetailScreen copies tracking number, launches kuaidi100 lookup, handles browser errors, and hides lookup without oauth',
    (tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final shippedOrder = ShopOrder(
        id: 401,
        orderNo: 'ORD-401',
        merchantId: 12,
        merchantName: 'EYPA 周边工坊',
        status: OrderStatus.shipped,
        totalAmount: '68.00',
        shipment: const ShopOrderShipment(
          receiverName: '测试收件人',
          receiverPhone: '13800138000',
          province: '上海市',
          city: '上海市',
          district: '徐汇区',
          detail: '漕河泾路 1 号',
          carrier: '顺丰速运',
          trackingNo: '  SF1234567890  ',
        ),
        lines: const [
          ShopOrderLine(
            id: 1,
            productId: 99,
            productTitle: '星空挂件',
            skuName: '标准款',
            unitPriceAmount: '68.00',
          ),
        ],
      );
      final commerce = _TrackingNavOrderCommerce(detailOrder: shippedOrder);
      final oauth = _FakeOAuthLauncher();
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 401,
            session: deps.session,
            oauth: oauth,
            images: deps.images,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('物流：顺丰速运 SF1234567890'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-tracking-copy')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('order-tracking-lookup')),
        findsOneWidget,
      );

      // Copy trimmed tracking number and confirm SnackBar feedback.
      await tester.tap(find.byKey(const ValueKey('order-tracking-copy')));
      await tester.pumpAndSettle();
      expect(copiedText, 'SF1234567890');
      expect(find.text('已复制快递单号'), findsOneWidget);

      // Launch external kuaidi100 lookup URL via OAuthLauncher.
      await tester.tap(find.byKey(const ValueKey('order-tracking-lookup')));
      await tester.pumpAndSettle();
      expect(oauth.openedUrls, hasLength(1));
      expect(
        oauth.openedUrls.single,
        Uri.https('www.kuaidi100.com', '/chaxun', {'nu': 'SF1234567890'}),
      );

      // Browser launch failure shows a user-facing SnackBar.
      ScaffoldMessenger.of(
        tester.element(find.byType(OrderDetailScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      oauth.openError = StateError('无法启动外部浏览器');
      await tester.tap(find.byKey(const ValueKey('order-tracking-lookup')));
      await tester.pumpAndSettle();
      expect(find.text('无法打开物流查询页面，请稍后重试'), findsOneWidget);

      // Lookup button is hidden when oauth is null.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            key: const ValueKey('order-401-no-oauth'),
            repository: commerce,
            orderId: 401,
            session: deps.session,
            images: deps.images,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-tracking-copy')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-tracking-lookup')), findsNothing);
    },
  );

  testWidgets(
    'OrderDetailScreen renders thumbnails with fallback and wires merchant and product navigation callbacks',
    (tester) async {
      final order = ShopOrder(
        id: 501,
        orderNo: 'ORD-501',
        merchantId: 42,
        merchantName: '暮光官方店',
        status: OrderStatus.paid,
        totalAmount: '88.00',
        lines: const [
          ShopOrderLine(
            id: 11,
            productId: 77,
            productTitle: '限定立牌',
            skuName: '特典版',
            imageUrl: 'asset:assets/logo/eypa_logo.png',
            unitPriceAmount: '58.00',
            unitPricePoints: 580,
            quantity: 1,
          ),
          ShopOrderLine(
            id: 12,
            productId: null,
            productTitle: '绝版赠品',
            skuName: '随机',
            imageUrl: '',
            unitPriceAmount: '30.00',
            quantity: 2,
          ),
        ],
      );
      final commerce = _TrackingNavOrderCommerce(detailOrder: order);
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      StorefrontProduct? openedProduct;
      int? openedMerchantId;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 501,
            session: deps.session,
            images: deps.images,
            onOpenProduct: (p) => openedProduct = p,
            onOpenShop: (id) => openedMerchantId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // One MediaImage rendered for line with imageUrl; fallback icon for empty imageUrl.
      expect(find.byType(MediaImage), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);

      // Tappable merchant header shows chevron and triggers onOpenShop.
      expect(
        find.byKey(const ValueKey('order-merchant-header')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('order-merchant-header')));
      await tester.pumpAndSettle();
      expect(openedMerchantId, 42);

      // Tappable order line with productId > 0 triggers onOpenProduct.
      await tester.tap(find.byKey(const ValueKey('order-line-11')));
      await tester.pumpAndSettle();
      expect(openedProduct, isNotNull);
      expect(openedProduct!.id, 77);
      expect(openedProduct!.title, '限定立牌');
      expect(openedProduct!.coverUrl, 'asset:assets/logo/eypa_logo.png');
      expect(openedProduct!.merchantId, 42);
      expect(openedProduct!.merchantName, '暮光官方店');
      expect(openedProduct!.minPriceAmount, '58.00');
      expect(openedProduct!.minPricePoints, 580);

      // Order line without productId is non-tappable.
      openedProduct = null;
      await tester.tap(find.byKey(const ValueKey('order-line-12')));
      await tester.pumpAndSettle();
      expect(openedProduct, isNull);

      // Non-positive merchantId and null images fall back cleanly.
      final nonNavOrder = ShopOrder(
        id: 502,
        orderNo: 'ORD-502',
        merchantId: 0,
        merchantName: '未知商家',
        status: OrderStatus.paid,
        lines: const [
          ShopOrderLine(
            id: 21,
            productId: 0,
            productTitle: '历史商品',
            skuName: '默认',
            imageUrl: 'asset:assets/logo/eypa_logo.png',
          ),
        ],
      );
      final nonNavCommerce = _TrackingNavOrderCommerce(
        detailOrder: nonNavOrder,
      );
      openedMerchantId = null;
      openedProduct = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(
            key: const ValueKey('order-502'),
            repository: nonNavCommerce,
            orderId: 502,
            session: deps.session,
            onOpenProduct: (p) => openedProduct = p,
            onOpenShop: (id) => openedMerchantId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('order-merchant-header')), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      expect(find.byType(MediaImage), findsNothing);
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('order-line-21')));
      await tester.pumpAndSettle();
      expect(openedProduct, isNull);
    },
  );
}
