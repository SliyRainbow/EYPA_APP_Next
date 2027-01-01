import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/features/mall/product_detail_screen.dart';
import 'package:eypa/features/mall/product_detail_sections.dart';
import 'package:eypa/features/resources/resource_body.dart';

import '../support/ui_dependencies.dart';

void main() {
  testWidgets(
    'ProductDetailScreen isolates ResourceBody, media stage, and evaluations from scroll threshold and SKU/quantity changes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final repo = _RebuildTestCommerceRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ProductDetailScreen(
            repository: repo,
            summary: _RebuildTestCommerceRepository.loadedProduct,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenCart: () {},
            onBuyNow: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialResourceBody = tester.widget<ResourceBody>(
        find.byType(ResourceBody),
      );
      final initialHtmlWidget = tester.widget<HtmlWidget>(
        find.byType(HtmlWidget),
      );
      final initialMediaStage = tester.widget<ProductMediaStage>(
        find.byType(ProductMediaStage),
      );
      final initialEvaluationTile = tester.widget<EvaluationItemTile>(
        find.byType(EvaluationItemTile),
      );
      expect(
        find.byKey(const ValueKey('product-appbar-default')),
        findsOneWidget,
      );

      // 1. Cross 280 px scroll threshold downward -> compact AppBar title appears
      //    without rebuilding ResourceBody, ProductMediaStage, or evaluations.
      final listView = find.byType(ListView).first;
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: listView, matching: find.byType(Scrollable)).first,
      );
      scrollable.position.jumpTo(340);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('product-appbar-compact')),
        findsOneWidget,
      );
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<EvaluationItemTile>(find.byType(EvaluationItemTile)),
          initialEvaluationTile,
        ),
        isTrue,
      );

      // Cross back above 280 px -> default AppBar title returns without rebuilding
      // ResourceBody, ProductMediaStage, or evaluations.
      scrollable.position.jumpTo(0);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('product-appbar-default')),
        findsOneWidget,
      );
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<ProductMediaStage>(find.byType(ProductMediaStage)),
          initialMediaStage,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<EvaluationItemTile>(find.byType(EvaluationItemTile)),
          initialEvaluationTile,
        ),
        isTrue,
      );

      // 2. Tap a different SKU -> ProductMediaStage receives updated
      //    activeSkuImageUrl & skuRevision, while ResourceBody and evaluations
      //    keep their exact widget instances (no rebuild).
      final mediaStageBeforeSku = tester.widget<ProductMediaStage>(
        find.byType(ProductMediaStage),
      );

      await tester.tap(find.text('TS典藏版'));
      await tester.pumpAndSettle();

      expect(find.textContaining('已选「TS典藏版」'), findsOneWidget);
      final mediaStageAfterSku = tester.widget<ProductMediaStage>(
        find.byType(ProductMediaStage),
      );
      expect(identical(mediaStageAfterSku, mediaStageBeforeSku), isFalse);
      expect(
        mediaStageAfterSku.activeSkuImageUrl,
        'asset:assets/demo/gallery.webp',
      );
      expect(mediaStageAfterSku.skuRevision, 1);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<EvaluationItemTile>(find.byType(EvaluationItemTile)),
          initialEvaluationTile,
        ),
        isTrue,
      );

      // Verify media stage renders the SKU preview badge.
      scrollable.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('当前款式预览'), findsOneWidget);

      // 3. Adjust quantity -> neither ResourceBody, ProductMediaStage, nor
      //    evaluations rebuild.
      final mediaStageBeforeQty = tester.widget<ProductMediaStage>(
        find.byType(ProductMediaStage),
      );

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('已选「TS典藏版」× 2'), findsOneWidget);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<ProductMediaStage>(find.byType(ProductMediaStage)),
          mediaStageBeforeQty,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<EvaluationItemTile>(find.byType(EvaluationItemTile)),
          initialEvaluationTile,
        ),
        isTrue,
      );

      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('已选「TS典藏版」× 1'), findsOneWidget);
      expect(
        identical(
          tester.widget<ResourceBody>(find.byType(ResourceBody)),
          initialResourceBody,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<HtmlWidget>(find.byType(HtmlWidget)),
          initialHtmlWidget,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<ProductMediaStage>(find.byType(ProductMediaStage)),
          mediaStageBeforeQty,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<EvaluationItemTile>(find.byType(EvaluationItemTile)),
          initialEvaluationTile,
        ),
        isTrue,
      );

      // 4. Verify _scrollToEvaluations() still targets _evaluationsKey cleanly.
      scrollable.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('5.0'));
      await tester.pumpAndSettle();
      expect(find.textContaining('买家评价'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProductDetailScreen updates compact AppBar title when productDetail finishes loading after scrolling past stage',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final detailCompleter = Completer<StorefrontProduct>();
      final repo = _RebuildTestCommerceRepository(
        detailCompleter: detailCompleter,
      );

      final summary = StorefrontProduct(
        id: 201,
        title: '初始标题',
        subtitle: '摘要副标题',
        coverUrl: 'asset:assets/demo/wonderbolt.webp',
        imageUrls: const ['asset:assets/demo/wonderbolt.webp'],
        merchantId: 7,
        merchantName: '夜流的小铺',
        minPriceAmount: '99.00',
        skus: _RebuildTestCommerceRepository.loadedProduct.skus,
        attributes: const [
          ProductAttribute(name: '材质', value: '亚克力'),
          ProductAttribute(name: '尺寸', value: '约 6cm'),
          ProductAttribute(name: '工艺', value: '双面柯式印刷'),
          ProductAttribute(name: '包装', value: '独立卡纸袋'),
          ProductAttribute(name: '发货地', value: '上海'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ProductDetailScreen(
            repository: repo,
            summary: summary,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenCart: () {},
            onBuyNow: (_, _) {},
          ),
        ),
      );
      // Pump once so initial frame & independent extras render while productDetail is still pending.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final listView = find.byType(ListView).first;
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: listView, matching: find.byType(Scrollable)).first,
      );
      scrollable.position.jumpTo(320);
      await tester.pumpAndSettle();

      final compactTitle = find.byKey(const ValueKey('product-appbar-compact'));
      expect(compactTitle, findsOneWidget);
      expect(
        find.descendant(of: compactTitle, matching: find.text('初始标题')),
        findsOneWidget,
      );

      // Now complete productDetail with the updated full title.
      detailCompleter.complete(_RebuildTestCommerceRepository.loadedProduct);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: compactTitle,
          matching: find.text(
            _RebuildTestCommerceRepository.loadedProduct.title,
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _RebuildTestCommerceRepository extends DemoCommerceRepository {
  _RebuildTestCommerceRepository({this.detailCompleter});

  final Completer<StorefrontProduct>? detailCompleter;

  static final loadedProduct = StorefrontProduct(
    id: 201,
    title: '小马谷限定亚克力立牌完整标题',
    subtitle: '高清双面印刷 · 附赠底座',
    descriptionHtml:
        '<p>这是一段图文详情正文，用于验证滚动阈值和规格切换不会重建 HTML 正文。</p>'
        '<p>第二段补充说明：防刮覆膜，使用前请撕下保护膜。</p>'
        '<p>第三段补充说明：支持多款组合收藏摆放。</p>',
    coverUrl: 'asset:assets/demo/wonderbolt.webp',
    imageUrls: const ['asset:assets/demo/wonderbolt.webp'],
    merchantId: 7,
    merchantName: '夜流的小铺',
    minPriceAmount: '99.00',
    attributes: const [
      ProductAttribute(name: '材质', value: '亚克力'),
      ProductAttribute(name: '尺寸', value: '约 12cm'),
      ProductAttribute(name: '工艺', value: '双面柯式印刷'),
    ],
    skus: const [
      ProductSku(
        id: 301,
        displayName: 'PP标准版',
        imageUrl: 'asset:assets/demo/wonderbolt.webp',
        priceAmount: '99.00',
        stockQuantity: 10,
        acceptsMoney: true,
      ),
      ProductSku(
        id: 302,
        displayName: 'TS典藏版',
        imageUrl: 'asset:assets/demo/gallery.webp',
        priceAmount: '129.00',
        stockQuantity: 6,
        acceptsMoney: true,
      ),
    ],
  );

  @override
  Future<StorefrontProduct> productDetail(int productId) =>
      detailCompleter != null
      ? detailCompleter!.future
      : Future.value(loadedProduct);

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) async =>
      const StorefrontShop(id: 7, displayName: '夜流的小铺', summary: '专注同人挂饰与徽章手作');

  @override
  Future<ProductEvaluationSummary> evaluationSummary(int productId) async =>
      const ProductEvaluationSummary(total: 5, averageScore: 5.0, positive: 5);

  @override
  Future<List<ProductEvaluationItem>> topEvaluations(int productId) async => [
    ProductEvaluationItem(
      id: 1,
      score: 5,
      authorName: '暮光闪闪',
      content: '亚克力很通透，印刷清晰！',
      skuName: 'PP标准版',
      replyContent: '感谢返图支持！',
    ),
  ];
}
