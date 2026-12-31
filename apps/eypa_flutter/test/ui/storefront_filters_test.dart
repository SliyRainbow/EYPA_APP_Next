import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/mall/mall_screen.dart';
import 'package:eypa/features/mall/shopfront_screen.dart';
import 'package:eypa/features/mall/storefront_filter_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

typedef _RecordedProductQuery = ({
  int page,
  int? categoryId,
  String? merchantId,
  String? keyword,
  StorefrontSort sort,
  StorefrontCurrencyType? currencyType,
  String? minPrice,
  String? maxPrice,
  bool inStockOnly,
});

class _RecordingCommerceRepository extends DemoCommerceRepository {
  _RecordingCommerceRepository({this.hasMorePage1 = false});

  static const _shopResult = StorefrontShop(
    id: 7,
    displayName: '夜流的小铺',
    summary: '同人周边专卖',
  );

  final bool hasMorePage1;
  final List<_RecordedProductQuery> queries = [];

  @override
  Future<StorefrontShop?> getShop(String merchantId) async => _shopResult;

  @override
  Future<ShopOffers?> shopOffers(int merchantId) async => ShopOffers();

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
    queries.add((
      page: page,
      categoryId: categoryId,
      merchantId: merchantId,
      keyword: keyword,
      sort: sort,
      currencyType: currencyType,
      minPrice: minPrice,
      maxPrice: maxPrice,
      inStockOnly: inStockOnly,
    ));
    final slice = await super.products(
      page,
      categoryId: categoryId,
      merchantId: merchantId,
      keyword: keyword,
      sort: sort,
      currencyType: currencyType,
      minPrice: minPrice,
      maxPrice: maxPrice,
      inStockOnly: inStockOnly,
    );
    if (page == 1 && hasMorePage1) {
      return PageSlice(slice.items, true);
    }
    return slice;
  }
}

void main() {
  group('validateStorefrontPriceRange', () {
    test('accepts empty, zero, and valid ascending bounds', () {
      expect(validateStorefrontPriceRange('', ''), isNull);
      expect(validateStorefrontPriceRange('0', '0'), isNull);
      expect(validateStorefrontPriceRange('20', '100'), isNull);
      expect(validateStorefrontPriceRange('12.5', ''), isNull);
      expect(validateStorefrontPriceRange('', '500'), isNull);
    });

    test('rejects invalid numbers, negative values, and inverted bounds', () {
      expect(validateStorefrontPriceRange('abc', ''), isNotNull);
      expect(validateStorefrontPriceRange('', 'xyz'), isNotNull);
      expect(validateStorefrontPriceRange('-1', '100'), '价格不能为负数');
      expect(validateStorefrontPriceRange('10', '-5'), '价格不能为负数');
      expect(validateStorefrontPriceRange('100', '20'), '最低价不能高于最高价');
    });
  });

  testWidgets(
    'StorefrontFilterSheet validates bounds, resets draft, and applies selected filter',
    (tester) async {
      StorefrontFilter? applied;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    applied = await showStorefrontFilterSheet(
                      context,
                      initial: const StorefrontFilter(
                        currencyType: StorefrontCurrencyType.cash,
                        minPrice: '20',
                        maxPrice: '100',
                        inStockOnly: true,
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Enter negative minPrice -> blocked with inline error
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-min-price')),
        '-10',
      );
      await tester.tap(find.byKey(const ValueKey('storefront-filter-apply')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('storefront-filter-price-error')),
        findsOneWidget,
      );
      expect(find.text('价格不能为负数'), findsOneWidget);
      expect(applied, isNull);

      // Enter minPrice > maxPrice -> blocked with inline error
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-min-price')),
        '200',
      );
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-max-price')),
        '100',
      );
      await tester.tap(find.byKey(const ValueKey('storefront-filter-apply')));
      await tester.pumpAndSettle();
      expect(find.text('最低价不能高于最高价'), findsOneWidget);
      expect(applied, isNull);

      // Tap reset -> clears fields and error
      await tester.tap(find.byKey(const ValueKey('storefront-filter-reset')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('storefront-filter-price-error')),
        findsNothing,
      );

      // Select Points, maxPrice 500, In Stock Only, then apply
      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-currency-points')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-max-price')),
        '500',
      );
      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-in-stock')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('storefront-filter-apply')));
      await tester.pumpAndSettle();

      expect(
        applied,
        const StorefrontFilter(
          currencyType: StorefrontCurrencyType.points,
          maxPrice: '500',
          inStockOnly: true,
        ),
      );
    },
  );

  testWidgets(
    'MallScreen applies, updates, and resets filters while preserving category, keyword, and sort from page 1',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final repo = _RecordingCommerceRepository(hasMorePage1: true);
      final model = MallViewModel(repo, session: deps.session);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MallScreen(
            model: model,
            images: deps.images,
            onOpenProduct: (_) {},
            onOpenCart: () {},
            onOpenOrders: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Establish active category, keyword, sort, and advance to page 2.
      await model.selectRootCategory(1);
      await model.applyKeyword('徽章');
      await model.selectSort(StorefrontSort.priceAsc);
      await model.loadNext();
      await tester.pumpAndSettle();
      expect(repo.queries.last.page, 2);

      // Open filter sheet and apply Points + maxPrice 500 + inStockOnly.
      await tester.tap(find.byKey(const ValueKey('mall-filter-button')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-currency-points')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-max-price')),
        '500',
      );
      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-in-stock')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('storefront-filter-apply')));
      await tester.pumpAndSettle();

      final appliedQuery = repo.queries.last;
      expect(appliedQuery.page, 1);
      expect(appliedQuery.categoryId, 1);
      expect(appliedQuery.keyword, '徽章');
      expect(appliedQuery.sort, StorefrontSort.priceAsc);
      expect(appliedQuery.currencyType, StorefrontCurrencyType.points);
      expect(appliedQuery.minPrice, isNull);
      expect(appliedQuery.maxPrice, '500');
      expect(appliedQuery.inStockOnly, isTrue);

      // Active summary chips are shown.
      expect(
        find.byKey(const ValueKey('storefront-chip-currency')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('storefront-chip-price')),
        findsOneWidget,
      );
      expect(find.text('≤ 500 积分'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('storefront-chip-in-stock')),
        findsOneWidget,
      );

      // Quick reset clears filters while preserving category, keyword, and sort.
      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-clear-all')),
      );
      await tester.pumpAndSettle();

      final resetQuery = repo.queries.last;
      expect(resetQuery.page, 1);
      expect(resetQuery.categoryId, 1);
      expect(resetQuery.keyword, '徽章');
      expect(resetQuery.sort, StorefrontSort.priceAsc);
      expect(resetQuery.currencyType, isNull);
      expect(resetQuery.minPrice, isNull);
      expect(resetQuery.maxPrice, isNull);
      expect(resetQuery.inStockOnly, isFalse);
      expect(
        find.byKey(const ValueKey('storefront-chip-currency')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'ShopfrontScreen applies and resets filters while preserving merchantId, keyword, and sort from page 1',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final repo = _RecordingCommerceRepository(hasMorePage1: true);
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
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Establish active keyword, sort, and advance to page 2.
      await model.applyKeyword('徽章');
      await model.selectSort(StorefrontSort.priceDesc);
      await model.loadNext();
      await tester.pumpAndSettle();
      expect(repo.queries.last.page, 2);

      // Open filter sheet and apply Cash + 20..100 + inStockOnly.
      await tester.tap(find.byKey(const ValueKey('shopfront-filter-button')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-currency-cash')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-min-price')),
        '20',
      );
      await tester.enterText(
        find.byKey(const ValueKey('storefront-filter-max-price')),
        '100',
      );
      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-in-stock')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('storefront-filter-apply')));
      await tester.pumpAndSettle();

      final appliedQuery = repo.queries.last;
      expect(appliedQuery.page, 1);
      expect(appliedQuery.merchantId, '7');
      expect(appliedQuery.keyword, '徽章');
      expect(appliedQuery.sort, StorefrontSort.priceDesc);
      expect(appliedQuery.currencyType, StorefrontCurrencyType.cash);
      expect(appliedQuery.minPrice, '20');
      expect(appliedQuery.maxPrice, '100');
      expect(appliedQuery.inStockOnly, isTrue);

      expect(find.text('¥20 - ¥100'), findsOneWidget);

      // Clear all filters via summary bar reset button.
      await tester.tap(
        find.byKey(const ValueKey('storefront-filter-clear-all')),
      );
      await tester.pumpAndSettle();

      final resetQuery = repo.queries.last;
      expect(resetQuery.page, 1);
      expect(resetQuery.merchantId, '7');
      expect(resetQuery.keyword, '徽章');
      expect(resetQuery.sort, StorefrontSort.priceDesc);
      expect(resetQuery.currencyType, isNull);
      expect(resetQuery.minPrice, isNull);
      expect(resetQuery.maxPrice, isNull);
      expect(resetQuery.inStockOnly, isFalse);
    },
  );

  testWidgets(
    'MallScreen sends sales_desc and rating_desc sort query parameters via NextCommerceRepository',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final deps = testDependencies();
      addTearDown(deps.dispose);

      final recordedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/products') {
          recordedQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered([
            {
              'id': '101',
              'title': '小马谷金属徽章',
              'merchantId': 7,
              'merchantName': '夜流的小铺',
              'minPriceAmount': '28.00',
            },
          ]);
        }
        if (request.url.path == '/api/v1/commerce/storefront/categories') {
          return const [
            {'id': 1, 'slug': 'figures', 'displayName': '手办'},
            {'id': 2, 'slug': 'badges', 'displayName': '徽章'},
          ];
        }
        if (request.url.path == '/api/v1/commerce/storefront/discovery') {
          return const {'promotions': [], 'arrivals': []};
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final repo = NextCommerceRepository(fixture.client);
      final model = MallViewModel(repo, session: deps.session);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MallScreen(
            model: model,
            images: deps.images,
            onOpenProduct: (_) {},
            onOpenCart: () {},
            onOpenOrders: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(recordedQueries.last['sort'], 'latest');
      expect(find.text('销量'), findsOneWidget);
      expect(find.text('好评'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mall-sort-sales')));
      await tester.pumpAndSettle();
      expect(recordedQueries.last['sort'], 'sales_desc');
      expect(recordedQueries.last['page'], '1');

      await tester.tap(find.byKey(const ValueKey('mall-sort-rating')));
      await tester.pumpAndSettle();
      expect(recordedQueries.last['sort'], 'rating_desc');
      expect(recordedQueries.last['page'], '1');

      await tester.tap(find.byKey(const ValueKey('mall-sort-latest')));
      await tester.pumpAndSettle();
      expect(recordedQueries.last['sort'], 'latest');
    },
  );

  testWidgets(
    'ShopfrontScreen sends sales_desc and rating_desc sort query parameters via NextCommerceRepository',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final deps = testDependencies();
      addTearDown(deps.dispose);

      final recordedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/shops/7') {
          return const {
            'id': '7',
            'displayName': '夜流的小铺',
            'summary': '专注小马同人周边制作',
          };
        }
        if (request.url.path == '/api/v1/commerce/storefront/shops/7/offers') {
          return const {'feeAmount': '0.00', 'spendTiers': []};
        }
        if (request.url.path == '/api/v1/commerce/storefront/products') {
          recordedQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered([
            {
              'id': '201',
              'title': '云宝金属徽章',
              'merchantId': 7,
              'merchantName': '夜流的小铺',
              'minPriceAmount': '35.00',
            },
          ]);
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final repo = NextCommerceRepository(fixture.client);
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
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(recordedQueries.last['sort'], 'latest');
      expect(recordedQueries.last['merchantId'], '7');
      expect(find.text('销量'), findsOneWidget);
      expect(find.text('好评'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('shopfront-sort-sales')));
      await tester.pumpAndSettle();
      expect(recordedQueries.last['sort'], 'sales_desc');
      expect(recordedQueries.last['merchantId'], '7');

      await tester.tap(find.byKey(const ValueKey('shopfront-sort-rating')));
      await tester.pumpAndSettle();
      expect(recordedQueries.last['sort'], 'rating_desc');
      expect(recordedQueries.last['merchantId'], '7');
    },
  );
}
