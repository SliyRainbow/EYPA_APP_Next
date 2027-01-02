import 'dart:async';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/commerce/payment_channel_selector.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/features/wallet/wallet_recharge_sheet.dart';
import 'package:eypa/features/wallet/wallet_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _OnlinePaymentCommerce extends DemoCommerceRepository {
  _OnlinePaymentCommerce({
    this.orderLaunchUrl =
        'https://eqmemory.cn/api/v1/commerce/payments/launch/order_ticket',
  });

  final List<OnlinePaymentChannel> availableChannels = const [
    OnlinePaymentChannel.alipay,
    OnlinePaymentChannel.wechat,
  ];
  String? orderLaunchUrl;
  String? batchLaunchUrl =
      'https://eqmemory.cn/api/v1/commerce/payments/launch/group_ticket';
  String? rechargeLaunchUrl =
      'https://eqmemory.cn/api/v1/commerce/payments/launch/recharge_ticket';
  OrderStatus orderStatus = OrderStatus.pendingPayment;
  OrderStatus statusAfterOrderSync = OrderStatus.paid;
  PaymentGroupStatus groupStatusAfterSync = PaymentGroupStatus.paid;
  WalletRechargeStatus statusAfterRechargeSync = WalletRechargeStatus.paid;

  final initiatedOrderPays =
      <({int orderId, OnlinePaymentChannel channel, String? returnTarget})>[];
  final syncedOrderIds = <int>[];
  final initiatedBatchPays =
      <
        ({
          List<int> orderIds,
          OnlinePaymentChannel channel,
          String? returnTarget,
        })
      >[];
  final syncedGroupIds = <int>[];
  final initiatedRecharges =
      <({String amount, OnlinePaymentChannel channel, String? returnTarget})>[];
  final syncedPayNos = <String>[];
  final Map<int, List<int>> _groupOrders = {};
  int _nextGroupId = 500;

  ShopOrder _buildOrder(int id, OrderStatus status) => ShopOrder(
    id: id,
    orderNo: 'ORD-$id',
    merchantId: 1,
    merchantName: 'EYPA 周边工坊',
    status: status,
    totalAmount: '39.90',
    totalPoints: 399,
    lines: const [
      ShopOrderLine(
        id: 1,
        productTitle: '限定徽章',
        skuName: '暮光闪闪款',
        unitPriceAmount: '39.90',
        unitPricePoints: 399,
        quantity: 1,
        lineTotalAmount: '39.90',
        lineTotalPoints: 399,
      ),
    ],
  );

  @override
  Future<ShopOrder> orderDetail(int orderId) async =>
      _buildOrder(orderId, orderStatus);

  @override
  Future<List<OnlinePaymentChannel>> paymentChannels() async =>
      availableChannels;

  @override
  Future<CashOrderPayment> payOrderOnline(
    int orderId, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async {
    initiatedOrderPays.add((
      orderId: orderId,
      channel: channel,
      returnTarget: returnTarget,
    ));
    return CashOrderPayment(
      order: _buildOrder(orderId, orderStatus),
      launchUrl: orderLaunchUrl,
    );
  }

  @override
  Future<ShopOrder> syncOrderPayment(int orderId) async {
    syncedOrderIds.add(orderId);
    orderStatus = statusAfterOrderSync;
    return _buildOrder(orderId, orderStatus);
  }

  @override
  Future<PaymentGroupLaunchResult> payOrdersBatch(
    List<int> orderIds, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async {
    final ids = List<int>.unmodifiable(orderIds);
    initiatedBatchPays.add((
      orderIds: ids,
      channel: channel,
      returnTarget: returnTarget,
    ));
    final groupId = _nextGroupId++;
    _groupOrders[groupId] = ids;
    return PaymentGroupLaunchResult(
      groupId: groupId,
      outTradeNo: 'PG-$groupId',
      totalAmount: '107.90',
      orderIds: ids,
      orders: [
        for (final id in ids) _buildOrder(id, OrderStatus.pendingPayment),
      ],
      launchUrl: batchLaunchUrl,
    );
  }

  @override
  Future<PaymentGroupSyncResult> syncPaymentGroup(int groupId) async {
    syncedGroupIds.add(groupId);
    final ids = _groupOrders[groupId] ?? const <int>[];
    final nextOrderStatus = groupStatusAfterSync.isPaid
        ? OrderStatus.paid
        : OrderStatus.pendingPayment;
    return PaymentGroupSyncResult(
      groupId: groupId,
      outTradeNo: 'PG-$groupId',
      status: groupStatusAfterSync,
      totalAmount: '107.90',
      paidAt: groupStatusAfterSync.isPaid ? '2026-12-29T12:00:00Z' : '',
      orderIds: ids,
      orders: [for (final id in ids) _buildOrder(id, nextOrderStatus)],
    );
  }

  @override
  Future<WalletRechargeInitiation> initiateWalletRecharge({
    required String amount,
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async {
    initiatedRecharges.add((
      amount: amount,
      channel: channel,
      returnTarget: returnTarget,
    ));
    return WalletRechargeInitiation(
      payNo: 'RCH-100',
      amount: amount,
      launchUrl: rechargeLaunchUrl,
    );
  }

  @override
  Future<WalletRechargeResult> syncWalletRecharge(String payNo) async {
    syncedPayNos.add(payNo);
    return WalletRechargeResult(
      payNo: payNo,
      status: statusAfterRechargeSync,
      amount: initiatedRecharges.isEmpty
          ? '30.00'
          : initiatedRecharges.last.amount,
      paidAt: statusAfterRechargeSync.isPaid ? '2026-12-29T10:00:00Z' : '',
    );
  }
}

class _MutableProfileRepository extends DemoProfileRepository {
  String balance = '12.00';
  int getMyProfileCalls = 0;
  Completer<UserProfile>? pendingGetMyProfile;

  @override
  Future<UserProfile> getMyProfile() {
    getMyProfileCalls++;
    final pending = pendingGetMyProfile;
    if (pending != null) {
      pendingGetMyProfile = null;
      return pending.future;
    }
    return Future<UserProfile>.value(
      UserProfile(1, 'first', '', '', '', points: '120', balance: balance),
    );
  }
}

class _MutableWalletUserCenter extends DemoUserCenterRepository {
  final balanceRecords = <WalletRecord>[];
  int balanceRecordCalls = 0;
  Completer<PageSlice<WalletRecord>>? pendingBalanceRecords;

  @override
  Future<PageSlice<WalletRecord>> walletRecords(
    int page, {
    required WalletRecordType type,
  }) {
    if (page > 1) {
      return Future<PageSlice<WalletRecord>>.value(PageSlice(const [], false));
    }
    if (type == WalletRecordType.balance) {
      balanceRecordCalls++;
      final pending = pendingBalanceRecords;
      if (pending != null) {
        pendingBalanceRecords = null;
        return pending.future;
      }
      return Future<PageSlice<WalletRecord>>.value(
        PageSlice(List.of(balanceRecords), false),
      );
    }
    return Future<PageSlice<WalletRecord>>.value(PageSlice(const [], false));
  }
}

void main() {
  test('normalizeRechargeAmount validates and formats amounts', () {
    expect(normalizeRechargeAmount('10'), '10.00');
    expect(normalizeRechargeAmount(' 25.5 '), '25.50');
    expect(normalizeRechargeAmount('0.01'), '0.01');
    expect(normalizeRechargeAmount('0'), isNull);
    expect(normalizeRechargeAmount('0.00'), isNull);
    expect(normalizeRechargeAmount('-5'), isNull);
    expect(normalizeRechargeAmount('12.345'), isNull);
    expect(normalizeRechargeAmount('100001'), isNull);
    expect(normalizeRechargeAmount('abc'), isNull);
  });

  testWidgets(
    'OrderDetailScreen initiates CASH payment in system browser and auto-syncs on deep-link return',
    (tester) async {
      final commerce = _OnlinePaymentCommerce();
      final profiles = _MutableProfileRepository();
      final oauth = FakeOAuthLauncher(
        redirectUri: Uri.parse('eypa-dev://oauth/callback'),
      );
      final deps = testDependencies(commerce: commerce, profiles: profiles);
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 42,
            session: deps.session,
            oauth: oauth,
            profiles: profiles,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('在线支付'), findsOneWidget);
      expect(find.text('支付宝'), findsOneWidget);
      expect(find.text('微信支付'), findsOneWidget);

      await tester.tap(find.text('微信支付'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用微信支付支付'));
      await tester.pumpAndSettle();

      expect(commerce.initiatedOrderPays, hasLength(1));
      expect(commerce.initiatedOrderPays.single.orderId, 42);
      expect(
        commerce.initiatedOrderPays.single.channel,
        OnlinePaymentChannel.wechat,
      );
      expect(
        commerce.initiatedOrderPays.single.returnTarget,
        'eypa-dev://payment/return',
      );
      expect(oauth.openedUrls, [
        Uri.parse(
          'https://eqmemory.cn/api/v1/commerce/payments/launch/order_ticket',
        ),
      ]);

      // Simulate deep-link return from system browser
      oauth.emitPaymentCallback(
        Uri.parse('eypa-dev://payment/return?orderId=42'),
      );
      await tester.pumpAndSettle();

      expect(commerce.syncedOrderIds, [42]);
      expect(find.text('待发货'), findsOneWidget);
      expect(find.text('在线支付'), findsNothing);
    },
  );

  testWidgets(
    'OrderDetailScreen rejects non-HTTPS launchUrl and supports lifecycle resume + manual sync',
    (tester) async {
      final commerce = _OnlinePaymentCommerce(
        orderLaunchUrl: 'http://insecure.example.com/launch/1',
      );
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: commerce,
            orderId: 7,
            session: deps.session,
            oauth: oauth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('使用支付宝支付'));
      await tester.pumpAndSettle();
      expect(oauth.openedUrls, isEmpty);
      expect(find.textContaining('在线支付链接无效'), findsOneWidget);

      // Fix launch URL and verify resume auto-sync when still pending, then manual sync to PAID
      commerce.orderLaunchUrl =
          'https://eqmemory.cn/api/v1/commerce/payments/launch/valid_7';
      commerce.statusAfterOrderSync = OrderStatus.pendingPayment;
      await tester.tap(find.text('使用支付宝支付'));
      await tester.pumpAndSettle();
      expect(oauth.openedUrls, hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(commerce.syncedOrderIds, [7]);

      commerce.statusAfterOrderSync = OrderStatus.paid;
      ScaffoldMessenger.of(
        tester.element(find.byType(OrderDetailScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('我已支付 / 刷新状态'));
      await tester.tap(find.text('我已支付 / 刷新状态'));
      await tester.pumpAndSettle();
      expect(commerce.syncedOrderIds, [7, 7]);
      expect(find.text('待发货'), findsOneWidget);
    },
  );

  testWidgets(
    'CheckoutResultsScreen allows selecting channel, launching browser, and syncing order status',
    (tester) async {
      final commerce = _OnlinePaymentCommerce();
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: CheckoutResultsScreen(
            receipts: const [
              CheckoutReceipt(
                id: 88,
                orderNo: 'ORD-88',
                merchantId: 1,
                status: OrderStatus.pendingPayment,
                totalAmount: '68.00',
                cashPayable: true,
              ),
            ],
            session: deps.session,
            generation: deps.session.generation,
            onOpen: (_) {},
            repository: commerce,
            oauth: oauth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('使用支付宝支付'));
      await tester.pumpAndSettle();
      expect(commerce.initiatedOrderPays.single.orderId, 88);
      expect(oauth.openedUrls, hasLength(1));

      oauth.emitPaymentCallback(Uri.parse('eypa://payment/return?orderId=88'));
      await tester.pumpAndSettle();

      expect(commerce.syncedOrderIds, [88]);
      expect(find.text('待发货'), findsOneWidget);
    },
  );

  testWidgets(
    'CheckoutResultsScreen launches single batch cash handoff for multiple pending orders and syncs all on deep-link return',
    (tester) async {
      final commerce = _OnlinePaymentCommerce();
      final oauth = FakeOAuthLauncher(
        redirectUri: Uri.parse('eypa-dev://oauth/callback'),
      );
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();
      final openedOrderIds = <int>[];

      await tester.pumpWidget(
        MaterialApp(
          home: CheckoutResultsScreen(
            receipts: const [
              CheckoutReceipt(
                id: 101,
                orderNo: 'ORD-101',
                merchantId: 1,
                status: OrderStatus.pendingPayment,
                totalAmount: '39.90',
                cashPayable: true,
              ),
              CheckoutReceipt(
                id: 102,
                orderNo: 'ORD-102',
                merchantId: 2,
                status: OrderStatus.pendingPayment,
                totalAmount: '68.00',
                cashPayable: true,
              ),
              CheckoutReceipt(
                id: 103,
                orderNo: 'ORD-103',
                merchantId: 3,
                status: OrderStatus.pendingPayment,
                totalAmount: '0.00',
                totalPoints: 200,
                cashPayable: false,
                pointsPayable: true,
              ),
            ],
            session: deps.session,
            generation: deps.session.generation,
            onOpen: openedOrderIds.add,
            repository: commerce,
            oauth: oauth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Single combined CTA for the 2 cash-payable orders, excluding the Points-only order
      expect(find.text('共 2 笔待支付现金订单，合计 ¥107.90'), findsOneWidget);
      expect(find.text('合并在线支付（¥107.90）'), findsOneWidget);
      expect(find.text('使用支付宝支付'), findsNothing);

      // Individual order cards remain tappable
      await tester.tap(find.text('订单号：ORD-102'));
      await tester.pumpAndSettle();
      expect(openedOrderIds, [102]);

      // Select WeChat and trigger combined batch payment
      await tester.tap(find.text('微信支付'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('合并在线支付（¥107.90）'));
      await tester.pumpAndSettle();

      expect(commerce.initiatedOrderPays, isEmpty);
      expect(commerce.initiatedBatchPays, hasLength(1));
      expect(commerce.initiatedBatchPays.single.orderIds, [101, 102]);
      expect(
        commerce.initiatedBatchPays.single.channel,
        OnlinePaymentChannel.wechat,
      );
      expect(
        commerce.initiatedBatchPays.single.returnTarget,
        'eypa-dev://payment/return',
      );
      expect(oauth.openedUrls, [
        Uri.parse(
          'https://eqmemory.cn/api/v1/commerce/payments/launch/group_ticket',
        ),
      ]);
      expect(find.text('我已完成支付 / 刷新状态'), findsOneWidget);

      // Deep-link return with groupId refreshes both grouped orders in place
      oauth.emitPaymentCallback(
        Uri.parse('eypa-dev://payment/return?groupId=500'),
      );
      await tester.pumpAndSettle();

      expect(commerce.syncedGroupIds, [500]);
      expect(find.text('待发货'), findsNWidgets(2));
      expect(
        find.text(OrderStatus.pendingPayment.label),
        findsOneWidget,
      ); // Points-only order untouched
      expect(find.text('合并在线支付（¥107.90）'), findsNothing);
    },
  );

  testWidgets(
    'CheckoutResultsScreen batch payment rejects non-HTTPS launchUrl and supports resume + manual group sync',
    (tester) async {
      final commerce = _OnlinePaymentCommerce()
        ..batchLaunchUrl = 'http://insecure.example.com/group';
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: CheckoutResultsScreen(
            receipts: const [
              CheckoutReceipt(
                id: 201,
                orderNo: 'ORD-201',
                merchantId: 1,
                status: OrderStatus.pendingPayment,
                totalAmount: '20.00',
                cashPayable: true,
              ),
              CheckoutReceipt(
                id: 202,
                orderNo: 'ORD-202',
                merchantId: 2,
                status: OrderStatus.pendingPayment,
                totalAmount: '30.00',
                cashPayable: true,
              ),
            ],
            session: deps.session,
            generation: deps.session.generation,
            onOpen: (_) {},
            repository: commerce,
            oauth: oauth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('合并在线支付（¥50.00）'));
      await tester.pumpAndSettle();
      expect(oauth.openedUrls, isEmpty);
      expect(find.textContaining('在线支付链接无效'), findsOneWidget);

      // Fix launchUrl, keep group CREATED on resume, then settle on manual tap
      commerce.batchLaunchUrl =
          'https://eqmemory.cn/api/v1/commerce/payments/launch/group_valid';
      commerce.groupStatusAfterSync = PaymentGroupStatus.created;
      ScaffoldMessenger.of(
        tester.element(find.byType(CheckoutResultsScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('合并在线支付（¥50.00）'));
      await tester.pumpAndSettle();
      expect(oauth.openedUrls, hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(commerce.syncedGroupIds, [501]);
      expect(find.text(OrderStatus.pendingPayment.label), findsNWidgets(2));

      commerce.groupStatusAfterSync = PaymentGroupStatus.paid;
      ScaffoldMessenger.of(
        tester.element(find.byType(CheckoutResultsScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('我已完成支付 / 刷新状态'));
      await tester.pumpAndSettle();
      expect(commerce.syncedGroupIds, [501, 501]);
      expect(find.text('待发货'), findsNWidgets(2));
    },
  );

  testWidgets(
    'WalletScreen completes recharge via system browser, refreshes balance and ledger, and blocks demo mode',
    (tester) async {
      final commerce = _OnlinePaymentCommerce();
      final profiles = _MutableProfileRepository();
      final userCenter = _MutableWalletUserCenter();
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(
        commerce: commerce,
        profiles: profiles,
        userCenter: userCenter,
      );
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            repository: userCenter,
            session: deps.session,
            onLogin: () {},
            commerce: commerce,
            profiles: profiles,
            oauth: oauth,
            initialTab: WalletRecordType.balance,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('¥12'), findsOneWidget);
      await tester.tap(find.text('余额充值'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('¥50'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用支付宝充值'));
      await tester.pumpAndSettle();

      expect(commerce.initiatedRecharges, hasLength(1));
      expect(commerce.initiatedRecharges.single.amount, '50.00');
      expect(
        commerce.initiatedRecharges.single.returnTarget,
        'eypa://payment/return',
      );
      expect(oauth.openedUrls, [
        Uri.parse(
          'https://eqmemory.cn/api/v1/commerce/payments/launch/recharge_ticket',
        ),
      ]);

      // Simulate settlement on backend before deep-link return
      profiles.balance = '62.00';
      userCenter.balanceRecords.add(
        const WalletRecord(
          id: 'RCH:100',
          type: WalletRecordType.balance,
          amountText: '+¥50.00',
          isPositive: true,
          description: '在线充值',
          subtitle: '单号 RCH-100',
          createdAt: '2026-12-29 10:00',
        ),
      );

      oauth.emitPaymentCallback(
        Uri.parse('eypa://payment/return?payNo=RCH-100'),
      );
      await tester.pumpAndSettle();

      expect(commerce.syncedPayNos, ['RCH-100']);
      expect(find.text('¥62'), findsOneWidget);
      expect(find.text('在线充值'), findsOneWidget);
    },
  );

  testWidgets(
    'WalletScreen retains pending recharge banner when sheet is closed and supports manual sync',
    (tester) async {
      final commerce = _OnlinePaymentCommerce()
        ..statusAfterRechargeSync = WalletRechargeStatus.pending;
      final profiles = _MutableProfileRepository();
      final userCenter = _MutableWalletUserCenter();
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(
        commerce: commerce,
        profiles: profiles,
        userCenter: userCenter,
      );
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            repository: userCenter,
            session: deps.session,
            onLogin: () {},
            commerce: commerce,
            profiles: profiles,
            oauth: oauth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('余额充值'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用支付宝充值'));
      await tester.pumpAndSettle();

      // Dismiss modal while recharge is still pending
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      expect(find.textContaining('待确认充值：¥30.00'), findsOneWidget);
      expect(find.text('我已充值 / 刷新状态'), findsOneWidget);

      // Mark paid and manually tap sync on the WalletScreen banner
      commerce.statusAfterRechargeSync = WalletRechargeStatus.paid;
      profiles.balance = '42.00';
      await tester.tap(find.text('我已充值 / 刷新状态'));
      await tester.pumpAndSettle();

      expect(commerce.syncedPayNos, ['RCH-100']);
      expect(find.text('¥42'), findsOneWidget);
      expect(find.textContaining('待确认充值'), findsNothing);
    },
  );

  testWidgets(
    'WalletScreen._syncPendingRecharge starts balance ledger refresh and getMyProfile concurrently with error isolation',
    (tester) async {
      final commerce = _OnlinePaymentCommerce()
        ..statusAfterRechargeSync = WalletRechargeStatus.pending;
      final profiles = _MutableProfileRepository();
      final userCenter = _MutableWalletUserCenter();
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(
        commerce: commerce,
        profiles: profiles,
        userCenter: userCenter,
      );
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            repository: userCenter,
            session: deps.session,
            onLogin: () {},
            commerce: commerce,
            profiles: profiles,
            oauth: oauth,
            initialTab: WalletRecordType.balance,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('余额充值'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用支付宝充值'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      commerce.statusAfterRechargeSync = WalletRechargeStatus.paid;
      final balanceCallsBefore = userCenter.balanceRecordCalls;
      final profileCallsBefore = profiles.getMyProfileCalls;
      final balanceGate = Completer<PageSlice<WalletRecord>>();
      final profileGate = Completer<UserProfile>();
      userCenter.pendingBalanceRecords = balanceGate;
      profiles.pendingGetMyProfile = profileGate;

      await tester.tap(find.text('我已充值 / 刷新状态'));
      await tester.pump();
      await tester.pump();

      // Both balance ledger refresh and profile refresh must overlap concurrently.
      expect(userCenter.balanceRecordCalls, balanceCallsBefore + 1);
      expect(profiles.getMyProfileCalls, profileCallsBefore + 1);

      // Profile failure must not block clearing the pending banner or refreshing the ledger.
      profileGate.completeError(Exception('profile unavailable'));
      balanceGate.complete(
        PageSlice(const [
          WalletRecord(
            id: 'RCH:100',
            type: WalletRecordType.balance,
            amountText: '+¥30.00',
            isPositive: true,
            description: '在线充值',
            subtitle: '单号 RCH-100',
            createdAt: '2026-12-29 10:00',
          ),
        ], false),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('待确认充值'), findsNothing);
      expect(find.text('在线充值'), findsOneWidget);
      expect(find.text('充值成功，¥30.00 已到账'), findsOneWidget);
    },
  );

  testWidgets(
    'WalletScreen blocks online recharge in demo mode with zero network writes',
    (tester) async {
      final commerce = _OnlinePaymentCommerce();
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            repository: deps.userCenter,
            session: deps.session,
            onLogin: () {},
            commerce: commerce,
            demo: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('余额充值'));
      await tester.pumpAndSettle();

      expect(find.text('离线演示不支持在线充值'), findsOneWidget);
      expect(commerce.initiatedRecharges, isEmpty);
    },
  );

  testWidgets(
    'WalletRechargeSheet updates preset chip selection on input without rebuilding PaymentChannelSelector or outer sheet when no error is shown',
    (tester) async {
      final commerce = _OnlinePaymentCommerce();
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(commerce: commerce);
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WalletRechargeSheet(
              commerce: commerce,
              session: deps.session,
              oauth: oauth,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      ChoiceChip chipFor(String label) => tester.widget<ChoiceChip>(
        find.ancestor(of: find.text(label), matching: find.byType(ChoiceChip)),
      );

      expect(chipFor('¥30').selected, isTrue);
      expect(chipFor('¥50').selected, isFalse);

      final selectorBefore = tester.widget<PaymentChannelSelector>(
        find.byType(PaymentChannelSelector),
      );
      final popScopeBefore = tester
          .widget<PopScope<WalletRechargeSheetOutcome>>(
            find.byType(PopScope<WalletRechargeSheetOutcome>),
          );

      // Typing a non-preset custom amount deselects preset chips without
      // rebuilding PaymentChannelSelector or the outer modal sheet.
      await tester.enterText(find.byType(TextField), '25.5');
      await tester.pump();

      expect(chipFor('¥30').selected, isFalse);
      expect(chipFor('¥50').selected, isFalse);
      expect(
        identical(
          tester.widget<PaymentChannelSelector>(
            find.byType(PaymentChannelSelector),
          ),
          selectorBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PopScope<WalletRechargeSheetOutcome>>(
            find.byType(PopScope<WalletRechargeSheetOutcome>),
          ),
          popScopeBefore,
        ),
        isTrue,
      );

      // Typing a matching preset amount selects that chip without rebuilding
      // PaymentChannelSelector or the outer modal sheet.
      await tester.enterText(find.byType(TextField), '50');
      await tester.pump();

      expect(chipFor('¥50').selected, isTrue);
      expect(
        identical(
          tester.widget<PaymentChannelSelector>(
            find.byType(PaymentChannelSelector),
          ),
          selectorBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PopScope<WalletRechargeSheetOutcome>>(
            find.byType(PopScope<WalletRechargeSheetOutcome>),
          ),
          popScopeBefore,
        ),
        isTrue,
      );

      // When an error message is shown, editing the text field still clears it.
      await tester.enterText(find.byType(TextField), '0');
      await tester.pump();
      await tester.tap(find.text('使用支付宝充值'));
      await tester.pump();
      expect(find.text('请输入大于 0 的有效金额（最多两位小数）'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '100');
      await tester.pump();
      expect(find.text('请输入大于 0 的有效金额（最多两位小数）'), findsNothing);
      expect(chipFor('¥100').selected, isTrue);
    },
  );

  testWidgets(
    'WalletRechargeSheet and WalletScreen ignore mismatched payNo callbacks and sync on matching or missing payNo',
    (tester) async {
      final commerce = _OnlinePaymentCommerce()
        ..statusAfterRechargeSync = WalletRechargeStatus.pending;
      final profiles = _MutableProfileRepository();
      final userCenter = _MutableWalletUserCenter();
      final oauth = FakeOAuthLauncher();
      final deps = testDependencies(
        commerce: commerce,
        profiles: profiles,
        userCenter: userCenter,
      );
      addTearDown(deps.dispose);
      addTearDown(oauth.dispose);
      await deps.session.authorize();
      deps.session.syncProfile(await profiles.getMyProfile());

      await tester.pumpWidget(
        MaterialApp(
          home: WalletScreen(
            repository: userCenter,
            session: deps.session,
            onLogin: () {},
            commerce: commerce,
            profiles: profiles,
            oauth: oauth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('余额充值'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用支付宝充值'));
      await tester.pumpAndSettle();

      // While sheet is open, mismatched payNo is ignored; missing payNo syncs.
      oauth.emitPaymentCallback(
        Uri.parse('eypa://payment/return?payNo=RCH-OTHER'),
      );
      await tester.pumpAndSettle();
      expect(commerce.syncedPayNos, isEmpty);

      oauth.emitPaymentCallback(Uri.parse('eypa://payment/return'));
      await tester.pumpAndSettle();
      expect(commerce.syncedPayNos, ['RCH-100']);

      // Close sheet so WalletScreen handles callbacks directly.
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      oauth.emitPaymentCallback(
        Uri.parse('eypa://payment/return?payNo=RCH-OTHER'),
      );
      await tester.pumpAndSettle();
      expect(commerce.syncedPayNos, ['RCH-100']);

      commerce.statusAfterRechargeSync = WalletRechargeStatus.paid;
      profiles.balance = '42.00';
      oauth.emitPaymentCallback(
        Uri.parse('eypa://payment/return?payNo=RCH-100'),
      );
      await tester.pumpAndSettle();
      expect(commerce.syncedPayNos, ['RCH-100', 'RCH-100']);
      expect(find.text('¥42'), findsOneWidget);
      expect(find.textContaining('待确认充值'), findsNothing);
    },
  );
}
