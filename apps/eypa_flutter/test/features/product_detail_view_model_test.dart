import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/features/mall/product_detail_view_model.dart';
import '../support/account_fixture.dart';

final _summary = StorefrontProduct(id: 10, title: '商品摘要');

final _summaryWithMerchant = StorefrontProduct(
  id: 10,
  title: '商品摘要',
  merchantId: 77,
);

final _detail = StorefrontProduct(
  id: 10,
  title: '商品详情',
  merchantId: 77,
  skus: const [
    ProductSku(
      id: 1,
      displayName: '默认规格',
      priceAmount: '19.90',
      stockQuantity: 5,
    ),
  ],
);

const _evalSummary = ProductEvaluationSummary(
  total: 12,
  averageScore: 4.9,
  positive: 11,
);

final _evalItem = ProductEvaluationItem(id: 1, score: 5, content: '很好');
final _offers = ShopOffers(feeAmount: '0.00');
const _shop = StorefrontShop(id: 77, displayName: '星光小店');
const _cartItems = [
  CartItem(itemId: 1, skuId: 1, quantity: 2),
  CartItem(itemId: 2, skuId: 2, quantity: 3),
];

class GatedCommerceRepo extends DemoCommerceRepository {
  final detailGates = <Completer<StorefrontProduct>>[];
  final cartGates = <Completer<List<CartItem>>>[];
  final evalSummaryGates = <Completer<ProductEvaluationSummary>>[];
  final topEvalsGates = <Completer<List<ProductEvaluationItem>>>[];
  final shopOffersGates = <Completer<ShopOffers?>>[];
  final shopProfileGates = <Completer<StorefrontShop?>>[];
  final shopOfferMerchantIds = <int>[];
  final shopProfileMerchantIds = <int>[];

  @override
  Future<StorefrontProduct> productDetail(int productId) {
    final gate = Completer<StorefrontProduct>();
    detailGates.add(gate);
    return gate.future;
  }

  @override
  Future<List<CartItem>> cart() {
    final gate = Completer<List<CartItem>>();
    cartGates.add(gate);
    return gate.future;
  }

  @override
  Future<ProductEvaluationSummary> evaluationSummary(int productId) {
    final gate = Completer<ProductEvaluationSummary>();
    evalSummaryGates.add(gate);
    return gate.future;
  }

  @override
  Future<List<ProductEvaluationItem>> topEvaluations(int productId) {
    final gate = Completer<List<ProductEvaluationItem>>();
    topEvalsGates.add(gate);
    return gate.future;
  }

  @override
  Future<ShopOffers?> shopOffers(int merchantId) {
    shopOfferMerchantIds.add(merchantId);
    final gate = Completer<ShopOffers?>();
    shopOffersGates.add(gate);
    return gate.future;
  }

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) {
    shopProfileMerchantIds.add(merchantId);
    final gate = Completer<StorefrontShop?>();
    shopProfileGates.add(gate);
    return gate.future;
  }
}

class DelayedCommerceRepo extends DemoCommerceRepository {
  DelayedCommerceRepo(this.delay);

  final Duration delay;

  @override
  Future<StorefrontProduct> productDetail(int productId) async {
    await Future<void>.delayed(delay);
    return _detail;
  }

  @override
  Future<List<CartItem>> cart() async {
    await Future<void>.delayed(delay);
    return _cartItems;
  }

  @override
  Future<ProductEvaluationSummary> evaluationSummary(int productId) async {
    await Future<void>.delayed(delay);
    return _evalSummary;
  }

  @override
  Future<List<ProductEvaluationItem>> topEvaluations(int productId) async {
    await Future<void>.delayed(delay);
    return [_evalItem];
  }

  @override
  Future<ShopOffers?> shopOffers(int merchantId) async => _offers;

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) async => _shop;
}

void main() {
  test(
    'cart and evaluations start before productDetail completes while merchant calls wait for detail',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommerceRepo();
      final model = ProductDetailViewModel(
        repo,
        _summary,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      // Constructor starts load(); independent requests must already be in flight.
      expect(repo.detailGates, hasLength(1));
      expect(repo.cartGates, hasLength(1));
      expect(repo.evalSummaryGates, hasLength(1));
      expect(repo.topEvalsGates, hasLength(1));
      // Merchant-dependent requests wait until productDetail resolves.
      expect(repo.shopOffersGates, isEmpty);
      expect(repo.shopProfileGates, isEmpty);

      // Complete independent extras before productDetail returns.
      repo.cartGates.single.complete(_cartItems);
      repo.evalSummaryGates.single.complete(_evalSummary);
      repo.topEvalsGates.single.complete([_evalItem]);
      await Future<void>.delayed(Duration.zero);

      expect(model.cartCount, 5);
      expect(model.evalSummary?.total, 12);
      expect(model.evaluations, hasLength(1));

      // Now resolve productDetail; merchant requests must start with detail.merchantId.
      repo.detailGates.single.complete(_detail);
      await Future<void>.delayed(Duration.zero);

      expect(model.loading, isFalse);
      expect(model.error, isNull);
      expect(model.product.title, '商品详情');
      expect(repo.shopOfferMerchantIds, [77]);
      expect(repo.shopProfileMerchantIds, [77]);

      repo.shopOffersGates.single.complete(_offers);
      repo.shopProfileGates.single.complete(_shop);
      await Future<void>.delayed(Duration.zero);

      expect(model.offers, same(_offers));
      expect(model.shop?.displayName, '星光小店');
    },
  );

  test(
    'secondary failures stay isolated and productDetail failure skips merchant calls',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommerceRepo();
      final model = ProductDetailViewModel(
        repo,
        _summary,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      repo.cartGates.single.completeError(Exception('cart down'));
      repo.evalSummaryGates.single.completeError(Exception('summary down'));
      repo.topEvalsGates.single.completeError(Exception('evals down'));
      repo.detailGates.single.complete(_detail);
      await Future<void>.delayed(Duration.zero);

      expect(model.error, isNull);
      expect(model.product.id, _detail.id);
      expect(model.cartCount, 0);
      expect(model.evalSummary?.total, 0);
      expect(model.evaluations, isEmpty);

      repo.shopOffersGates.single.completeError(Exception('offers down'));
      repo.shopProfileGates.single.completeError(Exception('shop down'));
      await Future<void>.delayed(Duration.zero);
      expect(model.error, isNull);

      // Now test primary detail failure on a stub summary (merchantId == 0):
      // merchant calls must not be invoked.
      final failureRepo = GatedCommerceRepo();
      final failedModel = ProductDetailViewModel(
        failureRepo,
        _summary,
        session,
        demo: false,
      );
      addTearDown(failedModel.dispose);
      failureRepo.detailGates.single.completeError(
        Exception('product offline'),
      );
      failureRepo.cartGates.single.complete(_cartItems);
      failureRepo.evalSummaryGates.single.complete(_evalSummary);
      failureRepo.topEvalsGates.single.complete([_evalItem]);
      await Future<void>.delayed(Duration.zero);

      expect(failedModel.error, isNotNull);
      expect(failureRepo.shopOffersGates, isEmpty);
      expect(failureRepo.shopProfileGates, isEmpty);
    },
  );

  test(
    'identity change discards stale in-flight independent and merchant extras',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommerceRepo();
      final model = ProductDetailViewModel(
        repo,
        _summary,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final staleDetail = repo.detailGates.single;
      final staleCart = repo.cartGates.single;
      final staleSummary = repo.evalSummaryGates.single;
      final staleEvals = repo.topEvalsGates.single;

      await session.login('second', 'password');

      staleCart.complete(_cartItems);
      staleSummary.complete(_evalSummary);
      staleEvals.complete([_evalItem]);
      staleDetail.complete(_detail);
      await Future<void>.delayed(Duration.zero);

      expect(model.cartCount, 0);
      expect(model.evalSummary, isNull);
      expect(model.evaluations, isEmpty);
      expect(repo.shopOffersGates, isEmpty);
    },
  );

  test(
    'parallelized productDetail, cart, and evaluations complete in roughly one RTT',
    () async {
      const rtt = Duration(milliseconds: 120);
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');

      final watch = Stopwatch()..start();
      final model = ProductDetailViewModel(
        DelayedCommerceRepo(rtt),
        _summary,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final ready = Completer<void>();
      void checkReady() {
        if (!ready.isCompleted &&
            !model.loading &&
            model.cartCount == 5 &&
            model.evalSummary != null &&
            model.evaluations.isNotEmpty) {
          ready.complete();
        }
      }

      model.addListener(checkReady);
      checkReady();
      await ready.future;
      watch.stop();
      model.removeListener(checkReady);

      expect(model.product.title, '商品详情');
      expect(model.cartCount, 5);
      expect(model.evalSummary?.total, 12);
      expect(model.evaluations, hasLength(1));
      expect(watch.elapsedMilliseconds, lessThan(210));
    },
  );

  test(
    'prefetches merchant extras before productDetail completes when summary has merchantId and avoids re-fetch on match',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommerceRepo();
      final model = ProductDetailViewModel(
        repo,
        _summaryWithMerchant,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      // Merchant calls must already be in flight before productDetail resolves.
      expect(repo.detailGates, hasLength(1));
      expect(repo.shopOffersGates, hasLength(1));
      expect(repo.shopProfileGates, hasLength(1));
      expect(repo.shopOfferMerchantIds, [77]);
      expect(repo.shopProfileMerchantIds, [77]);

      // Complete merchant extras before productDetail returns.
      repo.shopOffersGates.single.complete(_offers);
      repo.shopProfileGates.single.complete(_shop);
      await Future<void>.delayed(Duration.zero);

      expect(model.offers, same(_offers));
      expect(model.shop?.displayName, '星光小店');

      // Resolve productDetail with matching merchantId: must not re-fetch.
      repo.detailGates.single.complete(_detail);
      repo.cartGates.single.complete(_cartItems);
      repo.evalSummaryGates.single.complete(_evalSummary);
      repo.topEvalsGates.single.complete([_evalItem]);
      await Future<void>.delayed(Duration.zero);

      expect(model.loading, isFalse);
      expect(model.error, isNull);
      expect(repo.shopOffersGates, hasLength(1));
      expect(repo.shopProfileGates, hasLength(1));
      expect(model.offers, same(_offers));
      expect(model.shop?.displayName, '星光小店');
    },
  );

  test(
    're-fetches merchant extras and discards stale response when detail.merchantId differs',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommerceRepo();
      final model = ProductDetailViewModel(
        repo,
        _summaryWithMerchant,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final staleOffersGate = repo.shopOffersGates.single;
      final staleProfileGate = repo.shopProfileGates.single;

      final updatedDetail = StorefrontProduct(
        id: 10,
        title: '商品详情',
        merchantId: 88,
        skus: _detail.skus,
      );
      final updatedOffers = ShopOffers(feeAmount: '5.00');
      const updatedShop = StorefrontShop(id: 88, displayName: '新店铺');

      repo.detailGates.single.complete(updatedDetail);
      repo.cartGates.single.complete(_cartItems);
      repo.evalSummaryGates.single.complete(_evalSummary);
      repo.topEvalsGates.single.complete([_evalItem]);
      await Future<void>.delayed(Duration.zero);

      expect(repo.shopOfferMerchantIds, [77, 88]);
      expect(repo.shopProfileMerchantIds, [77, 88]);

      // Newer merchant completes first; stale merchant 77 completes later and must be ignored.
      repo.shopOffersGates.last.complete(updatedOffers);
      repo.shopProfileGates.last.complete(updatedShop);
      await Future<void>.delayed(Duration.zero);

      staleOffersGate.complete(_offers);
      staleProfileGate.complete(_shop);
      await Future<void>.delayed(Duration.zero);

      expect(model.offers, same(updatedOffers));
      expect(model.shop?.displayName, '新店铺');
    },
  );

  test(
    'clears merchant extras and ignores late prefetch when detail.merchantId becomes zero',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommerceRepo();
      final model = ProductDetailViewModel(
        repo,
        _summaryWithMerchant,
        session,
        demo: false,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final staleOffersGate = repo.shopOffersGates.single;
      final staleProfileGate = repo.shopProfileGates.single;

      final detailWithoutMerchant = StorefrontProduct(
        id: 10,
        title: '商品详情',
        merchantId: 0,
        skus: _detail.skus,
      );

      repo.detailGates.single.complete(detailWithoutMerchant);
      repo.cartGates.single.complete(_cartItems);
      repo.evalSummaryGates.single.complete(_evalSummary);
      repo.topEvalsGates.single.complete([_evalItem]);
      await Future<void>.delayed(Duration.zero);

      expect(model.offers, isNull);
      expect(model.shop, isNull);
      expect(repo.shopOffersGates, hasLength(1));
      expect(repo.shopProfileGates, hasLength(1));

      // Late completion of the initial merchant prefetch must not populate stale data.
      staleOffersGate.complete(_offers);
      staleProfileGate.complete(_shop);
      await Future<void>.delayed(Duration.zero);

      expect(model.offers, isNull);
      expect(model.shop, isNull);
    },
  );
}
