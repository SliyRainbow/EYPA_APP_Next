import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/shimmer_skeleton.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/mall/product_detail_screen.dart';
import 'package:eypa/features/mall/shopfront_screen.dart';
import 'package:eypa/features/mall/storefront_catalog_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _ShopfrontTestCommerce extends DemoCommerceRepository {
  _ShopfrontTestCommerce({
    this.shopResult,
    this.shopError,
    this.shopCompleter,
    this.productsCompleter,
    this.pageCompleters = const {},
    this.catalogPages,
    this.contactCompleter,
    this.offersResult,
    this.catalog = const [],
  });

  StorefrontShop? shopResult;
  Object? shopError;
  Completer<StorefrontShop?>? shopCompleter;
  Completer<PageSlice<StorefrontProduct>>? productsCompleter;
  Map<int, Completer<PageSlice<StorefrontProduct>>> pageCompleters;
  Map<int, PageSlice<StorefrontProduct>>? catalogPages;
  Completer<ShopContactTarget?>? contactCompleter;
  ShopOffers? offersResult;
  List<StorefrontProduct> catalog;

  final List<
    ({int page, String? merchantId, String? keyword, StorefrontSort sort})
  >
  productQueries = [];
  int getShopCalls = 0;

  @override
  Future<StorefrontProduct> productDetail(int productId) async =>
      catalog.isNotEmpty
      ? catalog.first
      : DemoCommerceRepository.demoProducts.first;

  @override
  Future<StorefrontShop?> getShop(String merchantId) async {
    getShopCalls++;
    if (shopCompleter != null) return shopCompleter!.future;
    if (shopError != null) throw shopError!;
    return shopResult;
  }

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) async => shopResult;

  @override
  Future<ShopOffers?> shopOffers(int merchantId) async => offersResult;

  @override
  Future<ShopContactTarget?> shopContact(
    int merchantId, {
    int? productId,
    int? orderId,
  }) async {
    if (contactCompleter != null) return contactCompleter!.future;
    return null;
  }

  @override
  Future<PageSlice<StorefrontProduct>> products(
    int page, {
    int? categoryId,
    String? merchantId,
    String? keyword,
    StorefrontSort sort = StorefrontSort.latest,
    StorefrontCurrencyType? currencyType,
    String? minPrice,
    String? maxPrice,
    bool inStockOnly = false,
  }) async {
    productQueries.add((
      page: page,
      merchantId: merchantId,
      keyword: keyword,
      sort: sort,
    ));
    if (pageCompleters.containsKey(page)) {
      return pageCompleters[page]!.future;
    }
    if (productsCompleter != null) return productsCompleter!.future;
    if (catalogPages != null) {
      return catalogPages![page] ?? PageSlice(const [], false);
    }
    if (page > 1) return PageSlice(const [], false);
    final q = keyword?.trim().toLowerCase() ?? '';
    final filtered = catalog.where((p) {
      if (q.isNotEmpty && !p.title.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    if (sort == StorefrontSort.priceAsc || sort == StorefrontSort.priceDesc) {
      filtered.sort((a, b) {
        final pa = double.tryParse(a.minPriceAmount ?? '') ?? double.infinity;
        final pb = double.tryParse(b.minPriceAmount ?? '') ?? double.infinity;
        return sort == StorefrontSort.priceAsc
            ? pa.compareTo(pb)
            : pb.compareTo(pa);
      });
    }
    return PageSlice(filtered, false);
  }
}

StorefrontProduct _sampleProduct({
  required int id,
  required String title,
  int merchantId = 7,
  String merchantName = '夜流的小铺',
  String? minPriceAmount,
  int? minPricePoints,
}) => StorefrontProduct(
  id: id,
  title: title,
  subtitle: '同人周边',
  merchantId: merchantId,
  merchantName: merchantName,
  minPriceAmount: minPriceAmount,
  minPricePoints: minPricePoints,
  skus: [
    ProductSku(
      id: id * 10,
      displayName: '标准款',
      priceAmount: minPriceAmount,
      pricePoints: minPricePoints,
      stockQuantity: 10,
      acceptsMoney: minPriceAmount != null,
      acceptsPoints: minPricePoints != null,
    ),
  ],
);

void main() {
  testWidgets(
    'ShopfrontScreen shows loading skeleton, then renders header, active offers, products, search and sort',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final shopGate = Completer<StorefrontShop?>();
      final repo = _ShopfrontTestCommerce(
        shopCompleter: shopGate,
        offersResult: ShopOffers(
          feeAmount: '8.00',
          freeOverAmount: '99.00',
          spendDiscountEndsAt: '2026-12-31 23:59',
          spendTiers: const [
            SpendDiscountTier(threshold: '99.00', discount: '15.00'),
          ],
        ),
        catalog: [
          _sampleProduct(
            id: 1,
            title: '云宝金属徽章',
            minPriceAmount: '35.00',
            minPricePoints: 350,
          ),
          _sampleProduct(id: 2, title: '紫悦积分限定挂件', minPricePoints: 1200),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ShopfrontScreen(
            model: ShopfrontViewModel(
              repo,
              merchantId: 7,
              session: deps.session,
            ),
            images: deps.images,
            onOpenProduct: (_) {},
            onContactSeller: (_, _, _) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('shopfront-loading')), findsOneWidget);
      expect(find.byType(ShimmerSweep), findsOneWidget);
      expect(find.byType(SkeletonBlock), findsWidgets);

      shopGate.complete(
        const StorefrontShop(
          id: 7,
          displayName: '夜流的小铺',
          summary: '专注小马同人亚克力与金属周边制作',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ShimmerSweep), findsNothing);
      expect(find.byKey(const ValueKey('shopfront-header')), findsOneWidget);
      expect(find.text('夜流的小铺'), findsWidgets);
      expect(find.text('专注小马同人亚克力与金属周边制作'), findsOneWidget);
      expect(find.text('联系店主'), findsOneWidget);
      expect(find.text('满 ¥99.00 包邮（基础运费 ¥8.00）'), findsOneWidget);
      expect(find.text('满¥99.00减¥15.00'), findsOneWidget);
      expect(find.text('云宝金属徽章'), findsOneWidget);
      expect(find.text('紫悦积分限定挂件'), findsOneWidget);
      expect(find.text('1200 积分'), findsOneWidget);
      expect(repo.productQueries.first.merchantId, '7');

      // Sort by sales, rating, and price ascending/descending
      await tester.tap(find.byKey(const ValueKey('shopfront-sort-sales')));
      await tester.pumpAndSettle();
      expect(repo.productQueries.last.sort, StorefrontSort.salesDesc);

      await tester.tap(find.byKey(const ValueKey('shopfront-sort-rating')));
      await tester.pumpAndSettle();
      expect(repo.productQueries.last.sort, StorefrontSort.ratingDesc);

      await tester.tap(find.byKey(const ValueKey('shopfront-sort-price')));
      await tester.pumpAndSettle();
      expect(repo.productQueries.last.sort, StorefrontSort.priceAsc);

      await tester.tap(find.byKey(const ValueKey('shopfront-sort-price')));
      await tester.pumpAndSettle();
      expect(repo.productQueries.last.sort, StorefrontSort.priceDesc);

      // Search inside shop
      await tester.tap(find.byKey(const ValueKey('shopfront-search-trigger')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shopfront-search-bar')),
        '云宝',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(repo.productQueries.last.keyword, '云宝');
      expect(repo.productQueries.last.merchantId, '7');
      expect(find.text('云宝金属徽章'), findsOneWidget);
      expect(find.text('紫悦积分限定挂件'), findsNothing);
    },
  );

  testWidgets(
    'ShopfrontScreen renders empty state when merchant has no items',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final repo = _ShopfrontTestCommerce(
        shopResult: const StorefrontShop(
          id: 8,
          displayName: '新开的小马杂货铺',
          summary: '新品筹备中',
        ),
        catalog: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ShopfrontScreen(
            model: ShopfrontViewModel(
              repo,
              merchantId: 8,
              session: deps.session,
            ),
            images: deps.images,
            onOpenProduct: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('shopfront-empty')), findsOneWidget);
      expect(find.text('该店铺暂未上架商品'), findsOneWidget);
    },
  );

  testWidgets(
    'ShopfrontScreen renders retryable error state and recovers on retry',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final repo = _ShopfrontTestCommerce(
        shopError: const ApiException('网络连接超时', statusCode: 503),
        catalog: [
          _sampleProduct(id: 10, title: '星空色纸', minPriceAmount: '19.00'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ShopfrontScreen(
            model: ShopfrontViewModel(
              repo,
              merchantId: 7,
              session: deps.session,
            ),
            images: deps.images,
            onOpenProduct: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('shopfront-error')), findsOneWidget);
      expect(find.text('网络连接超时'), findsOneWidget);

      repo
        ..shopError = null
        ..shopResult = const StorefrontShop(
          id: 7,
          displayName: '夜流的小铺',
          summary: '已恢复营业',
        );
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('shopfront-header')), findsOneWidget);
      expect(find.text('星空色纸'), findsOneWidget);
    },
  );

  testWidgets(
    'ShopfrontScreen renders suspended/closed shop fallback for 404 response',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final repo = _ShopfrontTestCommerce(
        shopError: const ApiException('该店铺已关闭或暂未营业', statusCode: 404),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ShopfrontScreen(
            model: ShopfrontViewModel(
              repo,
              merchantId: 404,
              session: deps.session,
            ),
            images: deps.images,
            onOpenProduct: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('shopfront-unavailable')),
        findsOneWidget,
      );
      expect(find.text('该店铺已关闭或暂未营业'), findsOneWidget);
      expect(find.byKey(const ValueKey('shopfront-header')), findsNothing);
    },
  );

  testWidgets(
    'ProductDetailScreen navigates to ShopfrontScreen from merchant card and offers sheet',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final product = _sampleProduct(
        id: 50,
        title: '暮光闪闪立牌',
        merchantId: 7,
        merchantName: '夜流的小铺',
        minPriceAmount: '48.00',
      );
      final repo = _ShopfrontTestCommerce(
        shopResult: const StorefrontShop(
          id: 7,
          displayName: '夜流的小铺',
          summary: '专注小马同人立牌与徽章',
        ),
        offersResult: ShopOffers(
          feeAmount: '8.00',
          freeOverAmount: '99.00',
          spendTiers: const [
            SpendDiscountTier(threshold: '99.00', discount: '15.00'),
          ],
        ),
        catalog: [
          product,
          _sampleProduct(
            id: 51,
            title: '柔柔亚克力挂件',
            merchantId: 7,
            merchantName: '夜流的小铺',
            minPriceAmount: '29.00',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ProductDetailScreen(
            repository: repo,
            summary: product,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenCart: () {},
            onBuyNow: (_, _) {},
            onContactSeller: (_, _, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Navigate from offer sheet spend-discount action
      await tester.tap(find.text('满¥99.00减¥15.00').first);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('offer-sheet-visit-shop')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('offer-sheet-visit-shop')));
      await tester.pumpAndSettle();

      expect(find.byType(ShopfrontScreen), findsOneWidget);
      expect(find.text('柔柔亚克力挂件'), findsOneWidget);
      expect(repo.productQueries.last.merchantId, '7');

      // Pop back to ProductDetailScreen
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ProductDetailScreen), findsOneWidget);

      // 2. Navigate from merchant card "进店逛逛" button
      final visitBtn = find.byKey(const ValueKey('merchant-card-visit-shop'));
      await tester.scrollUntilVisible(visitBtn, 250);
      await tester.pumpAndSettle();
      await tester.tap(visitBtn);
      await tester.pumpAndSettle();

      expect(find.byType(ShopfrontScreen), findsOneWidget);
      expect(find.text('柔柔亚克力挂件'), findsOneWidget);
    },
  );

  testWidgets(
    'ShopfrontScreen hoists a single ShimmerSweep for catalog skeleton sliver',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final productsGate = Completer<PageSlice<StorefrontProduct>>();
      final repo = _ShopfrontTestCommerce(
        shopResult: const StorefrontShop(
          id: 7,
          displayName: '夜流的小铺',
          summary: '专注小马同人亚克力与金属周边制作',
        ),
        productsCompleter: productsGate,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ShopfrontScreen(
            model: ShopfrontViewModel(
              repo,
              merchantId: 7,
              session: deps.session,
            ),
            images: deps.images,
            onOpenProduct: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('shopfront-header')), findsOneWidget);
      expect(find.byType(StorefrontCatalogSkeletonSliver), findsOneWidget);
      expect(find.byType(ShimmerSweep), findsOneWidget);
      expect(find.byType(SkeletonBlock), findsAtLeastNWidgets(2));

      productsGate.complete(
        PageSlice([
          _sampleProduct(id: 99, title: '苹果嘉儿徽章', minPriceAmount: '25.00'),
        ], false),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StorefrontCatalogSkeletonSliver), findsNothing);
      expect(find.byType(ShimmerSweep), findsNothing);
      expect(find.text('苹果嘉儿徽章'), findsOneWidget);
    },
  );

  testWidgets(
    'StorefrontCatalogSkeletonGrid hoists a single ShimmerSweep across tiles',
    (tester) async {
      final metrics = StorefrontGridMetrics.resolve(width: 400, textScale: 1.0);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: StorefrontCatalogSkeletonGrid(metrics: metrics)),
        ),
      );
      await tester.pump();

      expect(find.byType(ShimmerSweep), findsOneWidget);
      expect(find.byType(SkeletonBlock), findsAtLeastNWidgets(2));
    },
  );

  group('ShopfrontViewModel focused ValueNotifier slices', () {
    test(
      'loadShop, contact, query changes, and pagination notify only their focused slices',
      () async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first');
        final contactGate = Completer<ShopContactTarget?>();
        final repo = _ShopfrontTestCommerce(
          shopResult: const StorefrontShop(
            id: 7,
            displayName: '夜流的小铺',
            summary: '同人周边',
          ),
          contactCompleter: contactGate,
          catalogPages: {
            1: PageSlice([
              _sampleProduct(id: 1, title: '第一页商品', minPriceAmount: '25.00'),
            ], true),
            2: PageSlice([
              _sampleProduct(id: 2, title: '第二页商品', minPriceAmount: '35.00'),
            ], false),
          },
        );
        final model = ShopfrontViewModel(repo, merchantId: 7, session: session);
        addTearDown(model.dispose);

        var catalogNotifications = 0;
        var shopNotifications = 0;
        var contactingNotifications = 0;
        var queryNotifications = 0;
        model.addListener(() => catalogNotifications++);
        model.shopStateListenable.addListener(() => shopNotifications++);
        model.contactingListenable.addListener(() => contactingNotifications++);
        model.queryListenable.addListener(() => queryNotifications++);

        // 1. loadShop updates only shopStateListenable (loading -> loaded).
        await model.loadShop();
        expect(shopNotifications, 2);
        expect(catalogNotifications, 0);
        expect(contactingNotifications, 0);
        expect(queryNotifications, 0);
        expect(model.shop?.displayName, '夜流的小铺');

        // 2. Catalog refresh + loadNext notify only catalog ChangeNotifier.
        await model.refresh();
        await model.loadNext();
        expect(model.items.map((item) => item.id), [1, 2]);
        expect(catalogNotifications, greaterThan(0));
        expect(shopNotifications, 2);
        expect(contactingNotifications, 0);
        expect(queryNotifications, 0);

        // 3. contact() toggles only contactingListenable.
        final catalogBeforeContact = catalogNotifications;
        final pendingContact = model.contact();
        expect(model.contacting, isTrue);
        expect(contactingNotifications, 1);
        expect(catalogNotifications, catalogBeforeContact);
        expect(shopNotifications, 2);
        expect(queryNotifications, 0);

        contactGate.complete(
          const ShopContactTarget(
            userId: 99,
            displayName: '夜流客服',
            shopName: '夜流的小铺',
          ),
        );
        final target = await pendingContact;
        expect(target?.userId, 99);
        expect(model.contacting, isFalse);
        expect(contactingNotifications, 2);
        expect(catalogNotifications, catalogBeforeContact);
        expect(shopNotifications, 2);
        expect(queryNotifications, 0);

        // 4. Sort, keyword, and filter updates notify queryListenable.
        await model.selectSort(StorefrontSort.salesDesc);
        expect(queryNotifications, 1);
        expect(model.queryListenable.value.sort, StorefrontSort.salesDesc);

        await model.applyKeyword('徽章');
        expect(queryNotifications, 2);
        expect(model.queryListenable.value.keyword, '徽章');

        const filter = StorefrontFilter(inStockOnly: true);
        await model.applyFilter(filter);
        expect(queryNotifications, 3);
        expect(model.queryListenable.value.filter, filter);

        await model.resetFilters();
        expect(queryNotifications, 4);
        expect(model.queryListenable.value.filter, StorefrontFilter.empty);
        expect(shopNotifications, 2);
        expect(contactingNotifications, 2);
      },
    );

    test(
      'in-flight loadShop and contact ignore completion after dispose',
      () async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first');
        final shopGate = Completer<StorefrontShop?>();
        final contactGate = Completer<ShopContactTarget?>();
        final repo = _ShopfrontTestCommerce(
          shopCompleter: shopGate,
          contactCompleter: contactGate,
        );
        final model = ShopfrontViewModel(repo, merchantId: 7, session: session);

        final pendingShop = model.loadShop();
        final pendingContact = model.contact();
        model.dispose();

        shopGate.complete(
          const StorefrontShop(id: 7, displayName: '夜流的小铺', summary: '同人周边'),
        );
        contactGate.complete(
          const ShopContactTarget(userId: 99, displayName: '夜流客服'),
        );

        await expectLater(pendingShop, completes);
        await expectLater(pendingContact, completes);
      },
    );
  });

  group('ShopfrontScreen narrow rebuild isolation', () {
    testWidgets(
      'catalog pagination updates grid/footer without rebuilding Scaffold, AppBar, merchant header, or filter toolbar',
      (tester) async {
        final deps = testDependencies();
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        final page2Gate = Completer<PageSlice<StorefrontProduct>>();
        final repo = _ShopfrontTestCommerce(
          shopResult: const StorefrontShop(
            id: 7,
            displayName: '夜流的小铺',
            summary: '专注小马同人亚克力与金属周边制作',
          ),
          catalogPages: {
            1: PageSlice([
              _sampleProduct(id: 1, title: '云宝金属徽章', minPriceAmount: '35.00'),
              _sampleProduct(id: 2, title: '紫悦立牌', minPriceAmount: '45.00'),
            ], true),
          },
          pageCompleters: {2: page2Gate},
        );
        final model = ShopfrontViewModel(
          repo,
          merchantId: 7,
          session: deps.session,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ShopfrontScreen(
              model: model,
              images: deps.images,
              onOpenProduct: (_) {},
              onContactSeller: (_, _, _) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('云宝金属徽章'), findsOneWidget);

        final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
        final appBarBefore = tester.widget<AppBar>(find.byType(AppBar));
        final refreshBefore = tester.widget<RefreshIndicator>(
          find.byType(RefreshIndicator),
        );
        final headerBefore = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey('shopfront-header')),
        );
        final sortControlsBefore = tester.widget<StorefrontSortControls>(
          find.byType(StorefrontSortControls),
        );
        final gridBefore = tester.widget<StorefrontCatalogGridSliver>(
          find.byType(StorefrontCatalogGridSliver),
        );

        // Trigger page 2 pagination -> loading footer appears while shell/header/toolbar stay identical.
        final pendingPage2 = model.loadNext();
        await tester.pump();

        expect(find.byType(StorefrontCatalogFooterSliver), findsOneWidget);
        expect(
          identical(
            tester.widget<Scaffold>(find.byType(Scaffold)),
            scaffoldBefore,
          ),
          isTrue,
        );
        expect(
          identical(tester.widget<AppBar>(find.byType(AppBar)), appBarBefore),
          isTrue,
        );
        expect(
          identical(
            tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)),
            refreshBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<DecoratedBox>(
              find.byKey(const ValueKey('shopfront-header')),
            ),
            headerBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontSortControls>(
              find.byType(StorefrontSortControls),
            ),
            sortControlsBefore,
          ),
          isTrue,
        );

        // Complete page 2 -> new item renders, grid rebuilds, shell/header/toolbar remain identical.
        page2Gate.complete(
          PageSlice([
            _sampleProduct(id: 3, title: '碧琪限定挂件', minPriceAmount: '29.00'),
          ], false),
        );
        await pendingPage2;
        await tester.pumpAndSettle();

        expect(find.text('碧琪限定挂件'), findsOneWidget);
        expect(find.byType(StorefrontCatalogFooterSliver), findsNothing);
        expect(
          identical(
            tester.widget<StorefrontCatalogGridSliver>(
              find.byType(StorefrontCatalogGridSliver),
            ),
            gridBefore,
          ),
          isFalse,
        );
        expect(
          identical(
            tester.widget<Scaffold>(find.byType(Scaffold)),
            scaffoldBefore,
          ),
          isTrue,
        );
        expect(
          identical(tester.widget<AppBar>(find.byType(AppBar)), appBarBefore),
          isTrue,
        );
        expect(
          identical(
            tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)),
            refreshBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<DecoratedBox>(
              find.byKey(const ValueKey('shopfront-header')),
            ),
            headerBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontSortControls>(
              find.byType(StorefrontSortControls),
            ),
            sortControlsBefore,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'toggling contacting only rebuilds the contact button without rebuilding Scaffold, AppBar, merchant header, or catalog grid',
      (tester) async {
        final deps = testDependencies();
        await deps.session.login('first');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        final contactGate = Completer<ShopContactTarget?>();
        final repo = _ShopfrontTestCommerce(
          shopResult: const StorefrontShop(
            id: 7,
            displayName: '夜流的小铺',
            summary: '专注小马同人亚克力与金属周边制作',
          ),
          contactCompleter: contactGate,
          catalog: [
            _sampleProduct(id: 1, title: '云宝金属徽章', minPriceAmount: '35.00'),
          ],
        );
        final model = ShopfrontViewModel(
          repo,
          merchantId: 7,
          session: deps.session,
        );
        final contacted = <(int, String, String)>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ShopfrontScreen(
              model: model,
              images: deps.images,
              onOpenProduct: (_) {},
              onContactSeller: (userId, name, avatar) =>
                  contacted.add((userId, name, avatar)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final contactButtonFinder = find.byKey(
          const ValueKey('shopfront-contact-button'),
        );
        final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
        final appBarBefore = tester.widget<AppBar>(find.byType(AppBar));
        final headerBefore = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey('shopfront-header')),
        );
        final sortControlsBefore = tester.widget<StorefrontSortControls>(
          find.byType(StorefrontSortControls),
        );
        final gridBefore = tester.widget<StorefrontCatalogGridSliver>(
          find.byType(StorefrontCatalogGridSliver),
        );
        final contactButtonBefore = tester.widget<FilledButton>(
          contactButtonFinder,
        );
        expect(contactButtonBefore.onPressed, isNotNull);

        // Tap contact -> contacting becomes true, button disables, nothing else rebuilds.
        await tester.tap(contactButtonFinder);
        await tester.pump();

        final contactButtonWhileBusy = tester.widget<FilledButton>(
          contactButtonFinder,
        );
        expect(contactButtonWhileBusy.onPressed, isNull);
        expect(identical(contactButtonWhileBusy, contactButtonBefore), isFalse);
        expect(
          identical(
            tester.widget<Scaffold>(find.byType(Scaffold)),
            scaffoldBefore,
          ),
          isTrue,
        );
        expect(
          identical(tester.widget<AppBar>(find.byType(AppBar)), appBarBefore),
          isTrue,
        );
        expect(
          identical(
            tester.widget<DecoratedBox>(
              find.byKey(const ValueKey('shopfront-header')),
            ),
            headerBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontSortControls>(
              find.byType(StorefrontSortControls),
            ),
            sortControlsBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontCatalogGridSliver>(
              find.byType(StorefrontCatalogGridSliver),
            ),
            gridBefore,
          ),
          isTrue,
        );

        // Complete contact -> button re-enables, callback fires, nothing else rebuilds.
        contactGate.complete(
          const ShopContactTarget(
            userId: 88,
            displayName: '夜流客服',
            shopName: '夜流的小铺',
            avatarUrl: 'https://example.com/avatar.png',
          ),
        );
        await tester.pumpAndSettle();

        final contactButtonAfter = tester.widget<FilledButton>(
          contactButtonFinder,
        );
        expect(contactButtonAfter.onPressed, isNotNull);
        expect(identical(contactButtonAfter, contactButtonWhileBusy), isFalse);
        expect(contacted, [(88, '夜流客服', 'https://example.com/avatar.png')]);
        expect(
          identical(
            tester.widget<Scaffold>(find.byType(Scaffold)),
            scaffoldBefore,
          ),
          isTrue,
        );
        expect(
          identical(tester.widget<AppBar>(find.byType(AppBar)), appBarBefore),
          isTrue,
        );
        expect(
          identical(
            tester.widget<DecoratedBox>(
              find.byKey(const ValueKey('shopfront-header')),
            ),
            headerBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontSortControls>(
              find.byType(StorefrontSortControls),
            ),
            sortControlsBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontCatalogGridSliver>(
              find.byType(StorefrontCatalogGridSliver),
            ),
            gridBefore,
          ),
          isTrue,
        );
      },
    );
  });
}
