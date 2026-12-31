import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/mall/storefront_catalog_view_model.dart';
import 'package:eypa/features/mall/storefront_catalog_widgets.dart';
import 'package:eypa/features/mall/storefront_seller_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _QueryRecord = ({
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
  final List<_QueryRecord> queries = [];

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
    return PageSlice(const [], false);
  }
}

void main() {
  group('StorefrontCatalogViewModel', () {
    test(
      'handles sort selection, price toggle, keyword trimming, and filter reset',
      () async {
        final repo = _RecordingCommerceRepository();
        final model = StorefrontCatalogViewModel(repo);

        expect(model.sort, StorefrontSort.latest);
        expect(model.keyword, isNull);
        expect(model.filter, StorefrontFilter.empty);

        // Selecting the current sort is a no-op.
        await model.selectSort(StorefrontSort.latest);
        expect(repo.queries, isEmpty);

        // Toggle price sort: latest -> priceAsc -> priceDesc -> priceAsc.
        await model.togglePriceSort();
        expect(model.sort, StorefrontSort.priceAsc);
        expect(repo.queries.last.sort, StorefrontSort.priceAsc);

        await model.togglePriceSort();
        expect(model.sort, StorefrontSort.priceDesc);
        expect(repo.queries.last.sort, StorefrontSort.priceDesc);

        await model.togglePriceSort();
        expect(model.sort, StorefrontSort.priceAsc);
        expect(repo.queries.last.sort, StorefrontSort.priceAsc);

        // Keyword trimming and deduplication.
        await model.applyKeyword('  云宝  ');
        expect(model.keyword, '云宝');
        expect(repo.queries.last.keyword, '云宝');
        final countAfterKeyword = repo.queries.length;

        await model.applyKeyword('云宝');
        expect(repo.queries.length, countAfterKeyword);

        await model.applyKeyword('   ');
        expect(model.keyword, isNull);
        expect(repo.queries.last.keyword, isNull);

        // Filter apply and reset.
        const filter = StorefrontFilter(
          currencyType: StorefrontCurrencyType.points,
          minPrice: '10',
          maxPrice: '99',
          inStockOnly: true,
        );
        await model.applyFilter(filter);
        expect(model.filter, filter);
        expect(repo.queries.last.currencyType, StorefrontCurrencyType.points);
        expect(repo.queries.last.minPrice, '10');
        expect(repo.queries.last.maxPrice, '99');
        expect(repo.queries.last.inStockOnly, isTrue);

        await model.resetFilters();
        expect(model.filter, StorefrontFilter.empty);
        expect(repo.queries.last.inStockOnly, isFalse);

        // Disposed model ignores further updates.
        final countBeforeDispose = repo.queries.length;
        model.dispose();
        await model.selectSort(StorefrontSort.salesDesc);
        await model.applyKeyword('紫悦');
        await model.applyFilter(filter);
        expect(repo.queries.length, countBeforeDispose);
      },
    );
  });

  group('StorefrontSearchScrollController', () {
    testWidgets(
      'debounces search by 350ms, invokes suggestions hook, and cancels on close',
      (tester) async {
        final appliedKeywords = <String>[];
        final suggestionQueries = <String>[];
        final controller = StorefrontSearchScrollController(
          onLoadMore: () async {},
          onApplyKeyword: (value) async => appliedKeywords.add(value),
          onSuggestionsChanged: (value) async => suggestionQueries.add(value),
        );
        addTearDown(controller.dispose);

        controller.openSearch();
        expect(controller.searching, isTrue);

        controller.onSearchChanged('云');
        await tester.pump(const Duration(milliseconds: 200));
        expect(appliedKeywords, isEmpty);

        // Rapid follow-up input resets the 350ms timer.
        controller.onSearchChanged('云宝');
        await tester.pump(const Duration(milliseconds: 200));
        expect(appliedKeywords, isEmpty);

        await tester.pump(const Duration(milliseconds: 150));
        expect(appliedKeywords, ['云宝']);
        expect(suggestionQueries, ['云宝']);

        // Pending debounce is cancelled when closing search.
        controller.searchController.text = '立牌';
        controller.onSearchChanged('立牌');
        await tester.pump(const Duration(milliseconds: 100));
        controller.closeSearch();

        expect(controller.searching, isFalse);
        expect(controller.searchController.text, isEmpty);
        expect(appliedKeywords, ['云宝', '']);
        expect(suggestionQueries, ['云宝', '']);

        await tester.pump(const Duration(milliseconds: 400));
        expect(appliedKeywords, ['云宝', '']);
      },
    );

    testWidgets(
      'triggers onLoadMore when scrolled within 420px of maxScrollExtent',
      (tester) async {
        var loadMoreCalls = 0;
        final controller = StorefrontSearchScrollController(
          onLoadMore: () async => loadMoreCalls++,
          onApplyKeyword: (_) async {},
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                child: ListView.builder(
                  controller: controller.scrollController,
                  itemCount: 30,
                  itemExtent: 100,
                  itemBuilder: (_, index) => Text('Item $index'),
                ),
              ),
            ),
          ),
        );

        // maxScrollExtent is 2600; 2100 is still 500px away (> 420).
        controller.scrollController.jumpTo(2100);
        await tester.pump();
        expect(loadMoreCalls, 0);

        // 2200 is 400px away (<= 420), triggering loadMore.
        controller.scrollController.jumpTo(2200);
        await tester.pump();
        expect(loadMoreCalls, 1);
      },
    );
  });

  group('StorefrontGridMetrics', () {
    test('resolves 1-to-4 column breakpoints and clamps textScale delta', () {
      final wide = StorefrontGridMetrics.resolve(
        width: 1000,
        textScale: 1.0,
        narrowHorizontalPadding: 10.0,
        baseInfoHeight: 96.0,
        textScaleInfoFactor: 56.0,
      );
      expect(wide.columns, 4);
      expect(wide.horizontalPadding, 20.0);
      expect(wide.spacing, 14.0);
      expect(wide.infoHeight, 96.0);

      final medium = StorefrontGridMetrics.resolve(
        width: 700,
        textScale: 1.0,
        narrowHorizontalPadding: 12.0,
        baseInfoHeight: 78.0,
        textScaleInfoFactor: 48.0,
      );
      expect(medium.columns, 3);
      expect(medium.horizontalPadding, 20.0);
      expect(medium.spacing, 14.0);
      expect(medium.infoHeight, 78.0);

      final exactBoundary = StorefrontGridMetrics.resolve(
        width: 640,
        textScale: 1.0,
        narrowHorizontalPadding: 12.0,
        baseInfoHeight: 78.0,
        textScaleInfoFactor: 48.0,
      );
      expect(exactBoundary.columns, 3);
      expect(exactBoundary.horizontalPadding, 12.0);
      expect(exactBoundary.spacing, 9.0);

      final phone = StorefrontGridMetrics.resolve(
        width: 390,
        textScale: 1.5,
        narrowHorizontalPadding: 10.0,
        baseInfoHeight: 96.0,
        textScaleInfoFactor: 56.0,
      );
      expect(phone.columns, 2);
      expect(phone.horizontalPadding, 10.0);
      expect(phone.spacing, 9.0);
      expect(phone.infoHeight, closeTo(96.0 + 0.5 * 56.0, 0.001));

      final compactLargeText = StorefrontGridMetrics.resolve(
        width: 320,
        textScale: 3.0,
        narrowHorizontalPadding: 12.0,
        baseInfoHeight: 78.0,
        textScaleInfoFactor: 48.0,
      );
      expect(compactLargeText.columns, 1);
      // Clamped at delta 1.2: 78 + 1.2 * 48 = 135.6
      expect(compactLargeText.infoHeight, closeTo(78.0 + 1.2 * 48.0, 0.001));
    });
  });

  group('StorefrontSortControls & StorefrontOfferPill', () {
    testWidgets(
      'StorefrontSortControls preserves optional keys and dispatches callbacks',
      (tester) async {
        final selected = <StorefrontSort>[];
        var priceToggles = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: StorefrontSortControls(
                sort: StorefrontSort.priceAsc,
                onSelectSort: selected.add,
                onTogglePriceSort: () => priceToggles++,
                latestKey: const ValueKey('test-sort-latest'),
                salesKey: const ValueKey('test-sort-sales'),
                ratingKey: const ValueKey('test-sort-rating'),
                priceKey: const ValueKey('test-sort-price'),
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('test-sort-latest')));
        await tester.tap(find.byKey(const ValueKey('test-sort-sales')));
        await tester.tap(find.byKey(const ValueKey('test-sort-rating')));
        await tester.tap(find.byKey(const ValueKey('test-sort-price')));

        expect(selected, [
          StorefrontSort.latest,
          StorefrontSort.salesDesc,
          StorefrontSort.ratingDesc,
        ]);
        expect(priceToggles, 1);
      },
    );

    testWidgets('StorefrontOfferPill renders text and optional icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: Row(
              children: [
                StorefrontOfferPill(
                  text: '包邮',
                  icon: Icons.local_shipping_outlined,
                ),
                StorefrontOfferPill(text: '满¥99减¥15', highlight: true),
              ],
            ),
          ),
        ),
      );

      expect(find.text('包邮'), findsOneWidget);
      expect(find.byIcon(Icons.local_shipping_outlined), findsOneWidget);
      expect(find.text('满¥99减¥15'), findsOneWidget);
    });
  });

  group('contactStorefrontSeller', () {
    Future<void> pumpHost(
      WidgetTester tester,
      Future<void> Function(BuildContext context) action,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => action(context),
                child: const Text('Contact'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('shows demo snackbar and blocks contact when demo is true', (
      tester,
    ) async {
      var loadCalls = 0;
      await pumpHost(
        tester,
        (context) => contactStorefrontSeller(
          context: context,
          contacting: false,
          demo: true,
          isLoggedIn: true,
          loadContact: () async {
            loadCalls++;
            return null;
          },
          onContactSeller: (_, _, _) {},
        ),
      );

      await tester.tap(find.text('Contact'));
      await tester.pump();

      expect(find.text('离线演示不执行账号操作'), findsOneWidget);
      expect(loadCalls, 0);
    });

    testWidgets('redirects to login when user is not logged in', (
      tester,
    ) async {
      var loginCalls = 0;
      var loadCalls = 0;
      await pumpHost(
        tester,
        (context) => contactStorefrontSeller(
          context: context,
          contacting: false,
          demo: false,
          isLoggedIn: false,
          loadContact: () async {
            loadCalls++;
            return null;
          },
          onLogin: () => loginCalls++,
          onContactSeller: (_, _, _) {},
        ),
      );

      await tester.tap(find.text('Contact'));
      await tester.pump();

      expect(loginCalls, 1);
      expect(loadCalls, 0);
    });

    testWidgets('skips when already contacting or callback is null', (
      tester,
    ) async {
      var loadCalls = 0;
      await pumpHost(
        tester,
        (context) => contactStorefrontSeller(
          context: context,
          contacting: true,
          demo: false,
          isLoggedIn: true,
          loadContact: () async {
            loadCalls++;
            return null;
          },
          onContactSeller: (_, _, _) {},
        ),
      );

      await tester.tap(find.text('Contact'));
      await tester.pump();
      expect(loadCalls, 0);
    });

    testWidgets('resolves fallback label and invokes onContactSeller', (
      tester,
    ) async {
      (int, String, String)? result;
      await pumpHost(
        tester,
        (context) => contactStorefrontSeller(
          context: context,
          contacting: false,
          demo: false,
          isLoggedIn: true,
          loadContact: () async => const ShopContactTarget(
            userId: 42,
            displayName: '',
            shopName: '夜流的小铺',
            avatarUrl: 'https://example.com/a.png',
          ),
          resolveLabel: (target) => target.displayName.isNotEmpty
              ? target.displayName
              : target.shopName,
          onContactSeller: (userId, name, avatar) =>
              result = (userId, name, avatar),
        ),
      );

      await tester.tap(find.text('Contact'));
      await tester.pumpAndSettle();

      expect(result, (42, '夜流的小铺', 'https://example.com/a.png'));
    });

    testWidgets('shows error snackbar when loadContact throws', (tester) async {
      await pumpHost(
        tester,
        (context) => contactStorefrontSeller(
          context: context,
          contacting: false,
          demo: false,
          isLoggedIn: true,
          loadContact: () async =>
              throw const ApiException('客服暂不在线', statusCode: 503),
          onContactSeller: (_, _, _) {},
        ),
      );

      await tester.tap(find.text('Contact'));
      await tester.pumpAndSettle();

      expect(find.text('客服暂不在线'), findsOneWidget);
    });
  });
}
