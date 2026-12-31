import 'dart:async';

import 'package:eypa/data/demo/demo_image_picker_service.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/mall/after_sale_detail_screen.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/features/mall/storefront_seller_helpers.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:eypa/features/profile/public_profile_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

class _ContactCommerceRepo extends DemoCommerceRepository {
  _ContactCommerceRepo({
    this.order,
    this.afterSaleDetailValue,
    this.contactTarget,
  });

  final ShopOrder? order;
  final AfterSaleDetail? afterSaleDetailValue;
  ShopContactTarget? contactTarget;
  Object? shopContactError;
  Future<ShopContactTarget?> Function(int merchantId, int? orderId)?
  onShopContact;
  int shopContactCalls = 0;
  int? lastMerchantId;
  int? lastOrderId;

  @override
  Future<ShopOrder> orderDetail(int orderId) async => order!;

  @override
  Future<List<AfterSaleClaim>> orderAfterSales(int orderId) async => const [];

  @override
  Future<List<MyOrderEvaluation>> orderEvaluations(int orderId) async =>
      const [];

  @override
  Future<List<OnlinePaymentChannel>> paymentChannels() async => const [];

  @override
  Future<AfterSaleDetail> afterSaleDetail(int afterSaleId) async =>
      afterSaleDetailValue!;

  @override
  Future<ShopContactTarget?> shopContact(
    int merchantId, {
    int? productId,
    int? orderId,
  }) async {
    shopContactCalls += 1;
    lastMerchantId = merchantId;
    lastOrderId = orderId;
    if (onShopContact != null) {
      return onShopContact!(merchantId, orderId);
    }
    if (shopContactError != null) {
      throw shopContactError!;
    }
    return contactTarget;
  }
}

class _WorksProfileRepo extends DemoProfileRepository {
  @override
  Future<UserProfile> get(int id) async =>
      UserProfile(id, '创作者', '', '', '简介', posts: 2, videoCount: 2);
}

class _WorksResourceRepo extends DemoResourceRepository {
  final List<AuthorWorkSort> sorts = [];
  final List<String?> keywords = [];
  final List<Resource> allWorks = [
    Resource(
      id: 1,
      title: 'Starlight Melody',
      cover: '',
      author: '创作者',
      authorId: 55,
      avatar: '',
      kind: ResourceKind.video,
      views: 120,
      likes: 90,
      tags: const ['Orchestral'],
    ),
    Resource(
      id: 2,
      title: 'Nightfall Suite',
      cover: '',
      author: '创作者',
      authorId: 55,
      avatar: '',
      kind: ResourceKind.video,
      views: 500,
      likes: 30,
      tags: const ['Piano'],
    ),
  ];

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    sorts.add(sort);
    keywords.add(keyword);
    final q = keyword?.trim().toLowerCase() ?? '';
    final filtered = allWorks
        .where(
          (item) =>
              (type == null || item.kind == type) &&
              (q.isEmpty ||
                  item.title.toLowerCase().contains(q) ||
                  item.tags.any((t) => t.toLowerCase().contains(q))),
        )
        .toList();
    if (sort == AuthorWorkSort.views) {
      filtered.sort((a, b) => b.views.compareTo(a.views));
    } else if (sort == AuthorWorkSort.likes) {
      filtered.sort((a, b) => b.likes.compareTo(a.likes));
    }
    return PageSlice(page == 1 ? filtered : const [], false);
  }
}

void main() {
  testWidgets(
    'OrderDetailScreen Contact Shop resolves orderId and enforces self-chat guard',
    (tester) async {
      final order = ShopOrder(
        id: 801,
        orderNo: 'ORD202611200801',
        merchantId: 11,
        merchantName: '星尘周边店',
        status: OrderStatus.shipped,
        lines: const [
          ShopOrderLine(
            id: 1,
            productTitle: '星尘立牌',
            skuName: '标准版',
            quantity: 1,
          ),
        ],
      );
      final target = const ShopContactTarget(
        userId: 99,
        displayName: '星尘店主',
        shopName: '星尘周边店',
        order: ShopContactOrder(
          id: 801,
          orderNo: 'ORD202611200801',
          status: OrderStatus.shipped,
          summaryTitle: '星尘立牌',
        ),
      );
      final repo = _ContactCommerceRepo(order: order, contactTarget: target);
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('buyer', 'pw');

      ShopContactTarget? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repo,
            orderId: 801,
            session: deps.session,
            images: deps.images,
            onContactShop: (value) => opened = value,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('order-detail-contact-shop-801'));
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(repo.lastMerchantId, 11);
      expect(repo.lastOrderId, 801);
      expect(opened?.userId, 99);
      expect(opened?.order?.orderNo, 'ORD202611200801');

      // Self-chat guard: when target.userId equals current session userId
      opened = null;
      repo.contactTarget = ShopContactTarget(
        userId: deps.session.profile!.id,
        displayName: '自己',
        shopName: '我的店',
      );
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(opened, isNull);
      expect(find.text('不能联系自己的店铺'), findsOneWidget);
    },
  );

  testWidgets(
    'AfterSaleDetailScreen Contact Shop resolves merchantId and orderId and blocks self-chat',
    (tester) async {
      final claim = const AfterSaleClaim(
        id: 901,
        orderId: 801,
        orderNo: 'ORD202611200801',
        merchantId: 11,
        merchantName: '星尘周边店',
        type: AfterSaleType.refundOnly,
        status: AfterSaleStatus.rejected,
        reason: '包装破损',
      );
      final target = const ShopContactTarget(
        userId: 99,
        displayName: '星尘店主',
        shopName: '星尘周边店',
        order: ShopContactOrder(
          id: 801,
          orderNo: 'ORD202611200801',
          status: OrderStatus.shipped,
          summaryTitle: '星尘立牌',
        ),
      );
      final repo = _ContactCommerceRepo(
        afterSaleDetailValue: AfterSaleDetail(claim: claim),
        contactTarget: target,
      );
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('buyer', 'pw');

      ShopContactTarget? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: AfterSaleDetailScreen(
            repository: repo,
            afterSaleId: 901,
            session: deps.session,
            images: deps.images,
            imagePicker: const DemoImagePickerService(),
            onGallery: (_, _) {},
            onContactShop: (value) => opened = value,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(
        const ValueKey('after-sale-detail-contact-shop-901'),
      );
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(repo.lastMerchantId, 11);
      expect(repo.lastOrderId, 801);
      expect(opened?.userId, 99);
      expect(opened?.order?.id, 801);
    },
  );

  testWidgets(
    'OrderDetailScreen Contact Shop blocks demo mode and shows snackbar',
    (tester) async {
      final order = ShopOrder(
        id: 801,
        orderNo: 'ORD202611200801',
        merchantId: 11,
        merchantName: '星尘周边店',
        status: OrderStatus.shipped,
        lines: const [
          ShopOrderLine(
            id: 1,
            productTitle: '星尘立牌',
            skuName: '标准版',
            quantity: 1,
          ),
        ],
      );
      final repo = _ContactCommerceRepo(order: order);
      final deps = testDependencies();
      addTearDown(deps.dispose);

      ShopContactTarget? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repo,
            orderId: 801,
            session: deps.session,
            images: deps.images,
            demo: true,
            onContactShop: (value) => opened = value,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('order-detail-contact-shop-801'));
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(repo.shopContactCalls, 0);
      expect(opened, isNull);
      expect(find.text('离线演示不执行账号操作'), findsOneWidget);
    },
  );

  testWidgets(
    'OrderDetailScreen Contact Shop shows null-target and error fallback snackbars',
    (tester) async {
      final order = ShopOrder(
        id: 801,
        orderNo: 'ORD202611200801',
        merchantId: 11,
        merchantName: '星尘周边店',
        status: OrderStatus.shipped,
        lines: const [
          ShopOrderLine(
            id: 1,
            productTitle: '星尘立牌',
            skuName: '标准版',
            quantity: 1,
          ),
        ],
      );
      final repo = _ContactCommerceRepo(order: order);
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('buyer', 'pw');

      ShopContactTarget? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repo,
            orderId: 801,
            session: deps.session,
            images: deps.images,
            onContactShop: (value) => opened = value,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('order-detail-contact-shop-801'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(repo.shopContactCalls, 1);
      expect(opened, isNull);
      expect(find.text('暂无法联系该店铺'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(btn)).clearSnackBars();
      await tester.pumpAndSettle();

      repo.shopContactError = StateError('network failed');
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(repo.shopContactCalls, 2);
      expect(opened, isNull);
      expect(find.text('联系店铺失败，请稍后重试'), findsOneWidget);
    },
  );

  testWidgets(
    'AfterSaleDetailScreen Contact Shop passes null orderId when claim.orderId <= 0',
    (tester) async {
      final claim = const AfterSaleClaim(
        id: 902,
        orderId: 0,
        orderNo: 'ORD202611200902',
        merchantId: 11,
        merchantName: '星尘周边店',
        type: AfterSaleType.refundOnly,
        status: AfterSaleStatus.rejected,
        reason: '包装破损',
      );
      final target = const ShopContactTarget(
        userId: 99,
        displayName: '星尘店主',
        shopName: '星尘周边店',
      );
      final repo = _ContactCommerceRepo(
        afterSaleDetailValue: AfterSaleDetail(claim: claim),
        contactTarget: target,
      );
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('buyer', 'pw');

      ShopContactTarget? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: AfterSaleDetailScreen(
            repository: repo,
            afterSaleId: 902,
            session: deps.session,
            images: deps.images,
            imagePicker: const DemoImagePickerService(),
            onGallery: (_, _) {},
            onContactShop: (value) => opened = value,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(
        const ValueKey('after-sale-detail-contact-shop-902'),
      );
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(repo.lastMerchantId, 11);
      expect(repo.lastOrderId, isNull);
      expect(opened?.userId, 99);
    },
  );

  testWidgets(
    'contactOrderShop enforces logged-out guard and ignores stale session generation',
    (tester) async {
      final repo = _ContactCommerceRepo();
      final deps = testDependencies();
      addTearDown(deps.dispose);

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final contactingStates = <bool>[];
      ShopContactTarget? opened;

      // Logged-out guard shows login prompt without calling repository
      await contactOrderShop(
        context: capturedContext,
        repository: repo,
        session: deps.session,
        merchantId: 11,
        orderId: 801,
        demo: false,
        contacting: false,
        onContactingChanged: contactingStates.add,
        onContactShop: (value) => opened = value,
      );
      await tester.pumpAndSettle();

      expect(repo.shopContactCalls, 0);
      expect(contactingStates, isEmpty);
      expect(opened, isNull);
      expect(find.text('请先登录'), findsOneWidget);

      ScaffoldMessenger.of(capturedContext).clearSnackBars();
      await tester.pumpAndSettle();

      // Stale session generation ignores resolved target and resets busy state
      await deps.session.login('buyer', 'pw');
      final successCompleter = Completer<ShopContactTarget?>();
      repo.onShopContact = (_, _) => successCompleter.future;

      final successCall = contactOrderShop(
        context: capturedContext,
        repository: repo,
        session: deps.session,
        merchantId: 11,
        orderId: 801,
        demo: false,
        contacting: false,
        onContactingChanged: contactingStates.add,
        onContactShop: (value) => opened = value,
      );
      expect(contactingStates, [true]);

      await deps.session.logout();
      successCompleter.complete(
        const ShopContactTarget(
          userId: 99,
          displayName: '星尘店主',
          shopName: '星尘周边店',
        ),
      );
      await successCall;
      await tester.pumpAndSettle();

      expect(contactingStates, [true, false]);
      expect(opened, isNull);
      expect(find.byType(SnackBar), findsNothing);

      // Stale session generation also ignores errors and resets busy state
      contactingStates.clear();
      await deps.session.login('buyer', 'pw');
      final errorCompleter = Completer<ShopContactTarget?>();
      repo.onShopContact = (_, _) => errorCompleter.future;

      final errorCall = contactOrderShop(
        context: capturedContext,
        repository: repo,
        session: deps.session,
        merchantId: 11,
        orderId: 801,
        demo: false,
        contacting: false,
        onContactingChanged: contactingStates.add,
        onContactShop: (value) => opened = value,
      );
      expect(contactingStates, [true]);

      await deps.session.logout();
      errorCompleter.completeError(StateError('stale error'));
      await errorCall;
      await tester.pumpAndSettle();

      expect(contactingStates, [true, false]);
      expect(opened, isNull);
      expect(find.text('联系店铺失败，请稍后重试'), findsNothing);
    },
  );

  testWidgets(
    'ChatScreen displays order context banner, inserts order reference into composer, and hides on self-chat',
    (tester) async {
      final fixture = NextFixture(
        (request) => request.url.path.endsWith('/socket/ticket')
            ? {'ticket': 'fixture-ticket'}
            : {'list': <Object>[], 'hasMore': false},
      );
      await fixture.session.login('buyer', 'pw');
      final socket = SocketFixture();
      final repository = NextMessageRepository(
        fixture.client,
        connection: NextMessageConnection(
          fixture.client,
          connect: (_) async => socket,
        ),
      );
      final deps = testDependencies(
        messages: repository,
        sessionOverride: fixture.session,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        deps.dispose();
        fixture.api.close();
      });

      const orderContext = ShopContactOrder(
        id: 801,
        orderNo: 'ORD202611200801',
        status: OrderStatus.shipped,
        summaryTitle: '星尘立牌',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            model: ChatViewModel(deps.messages, 99, deps.session),
            title: '星尘店主',
            images: deps.images,
            orderContext: orderContext,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('chat-order-context-banner')),
        findsOneWidget,
      );
      expect(find.text('星尘立牌'), findsOneWidget);
      expect(find.textContaining('ORD202611200801'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chat-insert-order-ref')));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, contains('ORD202611200801'));
      expect(field.controller?.text, contains('星尘立牌'));

      // Self-chat hides the order context banner
      final selfId = deps.session.profile!.id;
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            model: ChatViewModel(deps.messages, selfId, deps.session),
            title: '自己',
            images: deps.images,
            orderContext: orderContext,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('chat-order-context-banner')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'PublicProfileWorksTab supports sort chips, keyword search, empty state, and clear action',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final resourceRepo = _WorksResourceRepo();
      final model = ProfileViewModel(
        _WorksProfileRepo(),
        deps.session,
        userId: 55,
        resources: resourceRepo,
      );
      addTearDown(model.dispose);
      await model.load();
      await model.ensureTabLoaded(PublicProfileTab.works);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PublicProfileWorksTab(
              profileModel: model,
              images: deps.images,
              onRefresh: () => model.refreshTab(PublicProfileTab.works),
              storageKey: 'test-works',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('profile-works-sort-latest')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('profile-works-sort-views')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('profile-works-sort-likes')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('profile-works-search-input')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('profile-works-sort-views')));
      await tester.pumpAndSettle();
      expect(resourceRepo.sorts.last, AuthorWorkSort.views);

      await tester.tap(find.byKey(const ValueKey('profile-works-sort-likes')));
      await tester.pumpAndSettle();
      expect(resourceRepo.sorts.last, AuthorWorkSort.likes);

      // Search for matching keyword
      await tester.enterText(
        find.byKey(const ValueKey('profile-works-search-input')),
        'Melody',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(resourceRepo.keywords.last, 'Melody');
      expect(find.text('Starlight Melody'), findsOneWidget);
      expect(find.text('Nightfall Suite'), findsNothing);
      expect(
        find.byKey(const ValueKey('profile-works-search-clear')),
        findsOneWidget,
      );

      // Search for non-matching keyword shows keyword empty state
      await tester.enterText(
        find.byKey(const ValueKey('profile-works-search-input')),
        'NoSuchWork',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('未找到包含“NoSuchWork”的公开作品'), findsOneWidget);

      // Clear search restores full list
      await tester.tap(
        find.byKey(const ValueKey('profile-works-search-clear')),
      );
      await tester.pumpAndSettle();
      expect(resourceRepo.keywords.last, isNull);
      expect(find.text('Starlight Melody'), findsOneWidget);
      expect(find.text('Nightfall Suite'), findsOneWidget);
    },
  );
}
