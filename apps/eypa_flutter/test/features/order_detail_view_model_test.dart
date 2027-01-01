import 'dart:async';

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/mall/order_detail_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/account_fixture.dart';

class _ControlledCommerceRepository extends DemoCommerceRepository {
  Completer<ShopOrder> orderCompleter = Completer<ShopOrder>();
  Completer<List<AfterSaleClaim>> claimsCompleter =
      Completer<List<AfterSaleClaim>>();
  Completer<List<MyOrderEvaluation>> evaluationsCompleter =
      Completer<List<MyOrderEvaluation>>();
  Completer<List<OnlinePaymentChannel>> channelsCompleter =
      Completer<List<OnlinePaymentChannel>>();

  int orderDetailCalls = 0;
  int afterSalesCalls = 0;
  int evaluationsCalls = 0;
  int channelsCalls = 0;

  @override
  Future<ShopOrder> orderDetail(int orderId) {
    orderDetailCalls++;
    return orderCompleter.future;
  }

  @override
  Future<List<AfterSaleClaim>> orderAfterSales(int orderId) {
    afterSalesCalls++;
    return claimsCompleter.future;
  }

  @override
  Future<List<MyOrderEvaluation>> orderEvaluations(int orderId) {
    evaluationsCalls++;
    return evaluationsCompleter.future;
  }

  @override
  Future<List<OnlinePaymentChannel>> paymentChannels() {
    channelsCalls++;
    return channelsCompleter.future;
  }
}

class _ControlledProfileRepository extends DemoProfileRepository {
  Completer<UserProfile> profileCompleter = Completer<UserProfile>();
  int getMyProfileCalls = 0;

  @override
  Future<UserProfile> getMyProfile() {
    getMyProfileCalls++;
    return profileCompleter.future;
  }
}

ShopOrder _makeOrder({
  int id = 2001,
  OrderStatus status = OrderStatus.fulfilled,
  String paymentMethod = 'BALANCE',
  String totalAmount = '28.00',
}) => ShopOrder(
  id: id,
  orderNo: 'EYPA202612310001',
  merchantId: 1,
  merchantName: 'EYPA 周边工坊',
  status: status,
  paymentMethod: paymentMethod,
  totalAmount: totalAmount,
  createdAt: '2026-12-31 10:00',
  lines: const [
    ShopOrderLine(
      id: 11,
      productId: 1,
      skuId: 101,
      productTitle: '小马谷纪念徽章套装',
      skuName: '暮光闪闪款',
      imageUrl: '',
      unitPriceAmount: '28.00',
      quantity: 1,
      lineTotalAmount: '28.00',
    ),
  ],
);

const _sampleProfile = UserProfile(
  1,
  '暮光闪闪',
  '',
  '',
  '',
  balance: '188.50',
  points: '640',
  isCurrentUser: true,
);

const _sampleClaim = AfterSaleClaim(
  id: 9101,
  orderId: 2001,
  orderNo: 'EYPA202612310001',
  buyerUserId: 1,
  merchantId: 1,
  merchantName: 'EYPA 周边工坊',
  type: AfterSaleType.refundOnly,
  status: AfterSaleStatus.requested,
  reason: '测试售后',
  paymentMethod: 'BALANCE',
  refundAmount: '28.00',
  createdAt: '2026-12-31 10:05',
);

Future<void> _flushMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Future<Session> _authorizedSession() async {
  final session = Session(AccountFixture(), MemoryTokenStore());
  addTearDown(session.dispose);
  await session.authorize();
  return session;
}

void main() {
  test(
    'starts orderDetail, getMyProfile, and orderAfterSales concurrently and launches evaluations as soon as orderDetail resolves',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2001,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      // All three independent requests are started before any completes.
      expect(vm.loading, isTrue);
      expect(commerce.orderDetailCalls, 1);
      expect(profiles.getMyProfileCalls, 1);
      expect(commerce.afterSalesCalls, 1);
      expect(commerce.evaluationsCalls, 0);
      expect(commerce.channelsCalls, 0);

      // Resolving orderDetail immediately publishes the core order, clears
      // loading, and starts the conditional evaluations fetch even while
      // profile and after-sales are still in flight.
      commerce.orderCompleter.complete(
        _makeOrder(status: OrderStatus.fulfilled),
      );
      await _flushMicrotasks();

      expect(commerce.evaluationsCalls, 1);
      expect(commerce.channelsCalls, 0);
      expect(vm.loading, isFalse);
      expect(vm.error, isNull);
      expect(vm.order?.id, 2001);
      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
      expect(vm.evaluationsByLineId, isEmpty);

      profiles.profileCompleter.complete(_sampleProfile);
      await _flushMicrotasks();
      expect(vm.profile?.balance, '188.50');
      expect(vm.claims, isEmpty);
      expect(vm.evaluationsByLineId, isEmpty);

      commerce.claimsCompleter.complete(const [_sampleClaim]);
      await _flushMicrotasks();
      expect(vm.claims, hasLength(1));
      expect(vm.evaluationsByLineId, isEmpty);

      commerce.evaluationsCompleter.complete([
        MyOrderEvaluation(id: 501, orderLineId: 11, score: 5, content: '很精致'),
      ]);
      await _flushMicrotasks();

      expect(vm.loading, isFalse);
      expect(vm.error, isNull);
      expect(vm.order?.id, 2001);
      expect(vm.profile?.balance, '188.50');
      expect(vm.claims, hasLength(1));
      expect(vm.evaluationsByLineId[11]?.id, 501);
      expect(vm.channels, isEmpty);
      expect(vm.selectedChannel, isNull);
    },
  );

  test(
    'starts paymentChannels immediately when cash-payable pending order resolves',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2002,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      expect(commerce.orderDetailCalls, 1);
      expect(profiles.getMyProfileCalls, 1);
      expect(commerce.afterSalesCalls, 1);

      commerce.orderCompleter.complete(
        _makeOrder(id: 2002, status: OrderStatus.pendingPayment),
      );
      await _flushMicrotasks();

      expect(vm.loading, isFalse);
      expect(vm.order?.id, 2002);
      expect(commerce.channelsCalls, 1);
      expect(commerce.evaluationsCalls, 0);
      expect(vm.channels, isEmpty);
      expect(vm.selectedChannel, isNull);

      profiles.profileCompleter.complete(_sampleProfile);
      commerce.claimsCompleter.complete(const []);
      commerce.channelsCompleter.complete(const [
        OnlinePaymentChannel.alipay,
        OnlinePaymentChannel.wechat,
      ]);
      await _flushMicrotasks();

      expect(vm.loading, isFalse);
      expect(vm.error, isNull);
      expect(vm.order?.id, 2002);
      expect(vm.channels, const [
        OnlinePaymentChannel.alipay,
        OnlinePaymentChannel.wechat,
      ]);
      expect(vm.selectedChannel, OnlinePaymentChannel.alipay);
    },
  );

  test(
    'best-effort profile and after-sales failures still render order detail',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2003,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      profiles.profileCompleter.completeError(StateError('profile down'));
      commerce.claimsCompleter.completeError(StateError('after-sales down'));
      commerce.orderCompleter.complete(
        _makeOrder(id: 2003, status: OrderStatus.shipped),
      );
      await _flushMicrotasks();

      expect(vm.loading, isFalse);
      expect(vm.error, isNull);
      expect(vm.order?.id, 2003);
      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
    },
  );

  test(
    'primary orderDetail error isolates in-flight best-effort failures',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2004,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      commerce.orderCompleter.completeError(Exception('order failed'));
      await _flushMicrotasks();

      expect(vm.loading, isFalse);
      expect(vm.order, isNull);
      expect(vm.error, isNotNull);

      // Late best-effort errors must be swallowed without unhandled exceptions
      // or mutating view model state.
      profiles.profileCompleter.completeError(StateError('late profile error'));
      commerce.claimsCompleter.completeError(StateError('late claims error'));
      await _flushMicrotasks();

      expect(vm.order, isNull);
      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
    },
  );

  test(
    'stale revision after session logout discards responses without notifying listeners',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2005,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      // Trigger identity change while requests are in flight.
      await session.logout();
      var notificationsAfterLogout = 0;
      vm.addListener(() => notificationsAfterLogout++);

      commerce.orderCompleter.complete(
        _makeOrder(id: 2005, status: OrderStatus.fulfilled),
      );
      profiles.profileCompleter.complete(_sampleProfile);
      commerce.claimsCompleter.complete(const [_sampleClaim]);
      await _flushMicrotasks();

      expect(commerce.evaluationsCalls, 0);
      expect(commerce.channelsCalls, 0);
      expect(vm.invalid, isTrue);
      expect(vm.order, isNull);
      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
      expect(notificationsAfterLogout, 0);
    },
  );

  test(
    'disposing mid-flight after orderDetail resolves discards follow-up responses without notifying',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2006,
        session,
        profiles: profiles,
      );

      var notificationsAfterDispose = 0;
      vm.addListener(() => notificationsAfterDispose++);

      commerce.orderCompleter.complete(
        _makeOrder(id: 2006, status: OrderStatus.pendingPayment),
      );
      await _flushMicrotasks();
      expect(vm.loading, isFalse);
      expect(vm.order?.id, 2006);
      expect(commerce.channelsCalls, 1);

      vm.dispose();
      notificationsAfterDispose = 0;

      profiles.profileCompleter.complete(_sampleProfile);
      commerce.claimsCompleter.complete(const [_sampleClaim]);
      commerce.channelsCompleter.complete(const [OnlinePaymentChannel.alipay]);
      await _flushMicrotasks();

      expect(vm.disposed, isTrue);
      expect(vm.order?.id, 2006);
      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
      expect(vm.channels, isEmpty);
      expect(notificationsAfterDispose, 0);
    },
  );

  test(
    'progressive secondary hydration notifies listeners as each secondary future settles',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2007,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      var notifications = 0;
      vm.addListener(() => notifications++);

      commerce.orderCompleter.complete(
        _makeOrder(id: 2007, status: OrderStatus.pendingPayment),
      );
      await _flushMicrotasks();
      expect(vm.loading, isFalse);
      expect(vm.order?.id, 2007);
      expect(notifications, 1);

      profiles.profileCompleter.complete(_sampleProfile);
      await _flushMicrotasks();
      expect(vm.profile?.balance, '188.50');
      expect(notifications, 2);

      commerce.claimsCompleter.complete(const [_sampleClaim]);
      await _flushMicrotasks();
      expect(vm.claims, hasLength(1));
      expect(notifications, 3);

      commerce.channelsCompleter.complete(const [OnlinePaymentChannel.wechat]);
      await _flushMicrotasks();
      expect(vm.channels, const [OnlinePaymentChannel.wechat]);
      expect(vm.selectedChannel, OnlinePaymentChannel.wechat);
      expect(notifications, 4);
    },
  );

  test(
    'reload supersedes in-flight secondary fetches from an earlier load revision',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2008,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      final firstProfile = profiles.profileCompleter;
      final firstClaims = commerce.claimsCompleter;
      final firstChannels = commerce.channelsCompleter;

      commerce.orderCompleter.complete(
        _makeOrder(id: 2008, status: OrderStatus.pendingPayment),
      );
      await _flushMicrotasks();
      expect(vm.loading, isFalse);
      expect(vm.order?.status, OrderStatus.pendingPayment);
      expect(commerce.channelsCalls, 1);

      // Simulate stale payment state before reloading to a paid order.
      vm.awaitingOnlinePayment = true;

      // Start a second load while the first load's secondary futures are still
      // in flight.
      commerce.orderCompleter = Completer<ShopOrder>();
      commerce.claimsCompleter = Completer<List<AfterSaleClaim>>();
      commerce.evaluationsCompleter = Completer<List<MyOrderEvaluation>>();
      commerce.channelsCompleter = Completer<List<OnlinePaymentChannel>>();
      profiles.profileCompleter = Completer<UserProfile>();

      unawaited(vm.load());
      expect(vm.loading, isTrue);

      commerce.orderCompleter.complete(
        _makeOrder(id: 2008, status: OrderStatus.paid),
      );
      await _flushMicrotasks();

      // Core paid order is published immediately and stale payment state is
      // cleared.
      expect(vm.loading, isFalse);
      expect(vm.order?.status, OrderStatus.paid);
      expect(vm.awaitingOnlinePayment, isFalse);
      expect(vm.channels, isEmpty);
      expect(vm.selectedChannel, isNull);

      var notifications = 0;
      vm.addListener(() => notifications++);

      // Late responses from the superseded first load must be ignored.
      firstProfile.complete(
        const UserProfile(
          1,
          '旧资料',
          '',
          '',
          '',
          balance: '1.00',
          points: '1',
          isCurrentUser: true,
        ),
      );
      firstClaims.complete(const [_sampleClaim]);
      firstChannels.complete(const [OnlinePaymentChannel.alipay]);
      await _flushMicrotasks();

      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
      expect(vm.channels, isEmpty);
      expect(vm.selectedChannel, isNull);
      expect(notifications, 0);

      // Second load's secondary responses apply normally.
      profiles.profileCompleter.complete(_sampleProfile);
      commerce.claimsCompleter.complete(const []);
      await _flushMicrotasks();

      expect(vm.profile?.balance, '188.50');
      expect(vm.claims, isEmpty);
      expect(notifications, 2);
    },
  );

  test(
    'session logout after orderDetail resolves suppresses late secondary responses',
    () async {
      final commerce = _ControlledCommerceRepository();
      final profiles = _ControlledProfileRepository();
      final session = await _authorizedSession();

      final vm = OrderDetailViewModel(
        commerce,
        2009,
        session,
        profiles: profiles,
      );
      addTearDown(vm.dispose);

      commerce.orderCompleter.complete(
        _makeOrder(id: 2009, status: OrderStatus.fulfilled),
      );
      await _flushMicrotasks();
      expect(vm.loading, isFalse);
      expect(vm.order?.id, 2009);
      expect(commerce.evaluationsCalls, 1);

      await session.logout();
      var notificationsAfterLogout = 0;
      vm.addListener(() => notificationsAfterLogout++);

      profiles.profileCompleter.complete(_sampleProfile);
      commerce.claimsCompleter.complete(const [_sampleClaim]);
      commerce.evaluationsCompleter.complete([
        MyOrderEvaluation(id: 502, orderLineId: 11, score: 5, content: '好评'),
      ]);
      await _flushMicrotasks();

      expect(vm.invalid, isTrue);
      expect(vm.order, isNull);
      expect(vm.profile, isNull);
      expect(vm.claims, isEmpty);
      expect(vm.evaluationsByLineId, isEmpty);
      expect(notificationsAfterLogout, 0);
    },
  );
}
