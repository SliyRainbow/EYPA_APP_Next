import '../../core/network/api_client.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/commerce_repository.dart';
import 'next_client.dart';
import 'next_enum_codec.dart';
import 'next_media_uploader.dart';
import 'next_response.dart';

class NextCommerceRepository implements CommerceRepository {
  NextCommerceRepository(this.client, {DateTime Function()? clock})
    : _uploader = NextMediaUploader(client),
      _clock = clock ?? _defaultClock;

  final NextClient client;
  final NextMediaUploader _uploader;
  final DateTime Function() _clock;
  static const Duration _paymentChannelsTtl = Duration(minutes: 5);
  int _cacheEpoch = 0;
  List<ProductCategory>? _categoriesCache;
  Future<List<ProductCategory>>? _categoriesInFlight;
  int? _categoriesInFlightGeneration;
  List<OnlinePaymentChannel>? _paymentChannelsCache;
  DateTime? _paymentChannelsCachedAt;
  int? _paymentChannelsGeneration;
  Future<List<OnlinePaymentChannel>>? _paymentChannelsInFlight;
  int? _paymentChannelsInFlightGeneration;
  static const int _maxEvidencePerEvent = 6;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  static String? _nullableMoney(dynamic raw) {
    if (raw == null) return null;
    final text = '$raw'.trim();
    if (text.isEmpty || text == 'null') return null;
    final parsed = double.tryParse(text);
    return parsed != null && parsed.isFinite ? parsed.toStringAsFixed(2) : text;
  }

  static String _moneyOrZero(dynamic raw) => _nullableMoney(raw) ?? '0.00';

  static int? _nullableInt(dynamic raw) =>
      raw == null ? null : int.tryParse('$raw');

  StorefrontProduct _decodeProduct(JsonMap item, {bool favorited = false}) {
    final id = identifier(item['id']);
    final rawCat = item['categoryId'];
    final catId = rawCat == null ? null : int.tryParse('$rawCat');
    final imageUrls = <String>[];
    if (item['imageUrls'] is List) {
      for (final img in item['imageUrls'] as List) {
        final s = '$img'.trim();
        if (s.isNotEmpty) imageUrls.add(s);
      }
    }
    final attributes = <ProductAttribute>[];
    if (item['attributes'] is List) {
      for (final attr in objects(item['attributes'])) {
        final name = plainText(attr['name']).trim();
        final val = plainText(attr['value']).trim();
        if (name.isNotEmpty && val.isNotEmpty) {
          attributes.add(ProductAttribute(name: name, value: val));
        }
      }
    }
    ProductDiscount? discount;
    if (item['productDiscount'] is Map) {
      final d = jsonObject(item['productDiscount']);
      discount = ProductDiscount(
        rate: '${d['rate'] ?? ''}'.trim(),
        name: plainText(d['name']).trim(),
        endsAt: nextTimestamp(d['endsAt']),
      );
    }
    final skus = <ProductSku>[];
    if (item['skus'] is List) {
      for (final rawSku in objects(item['skus'])) {
        final skuId = int.tryParse('${rawSku['id']}') ?? 0;
        if (skuId <= 0) continue;
        final priceAmount = _nullableMoney(rawSku['priceAmount']);
        final pricePoints = _nullableInt(rawSku['pricePoints']);
        skus.add(
          ProductSku(
            id: skuId,
            displayName: plainText(rawSku['displayName']).trim(),
            imageUrl: '${rawSku['imageUrl'] ?? ''}'.trim(),
            priceAmount: priceAmount,
            pricePoints: pricePoints,
            originalAmount: _nullableMoney(rawSku['originalAmount']),
            regularPriceAmount: _nullableMoney(rawSku['regularPriceAmount']),
            regularPricePoints: _nullableInt(rawSku['regularPricePoints']),
            stockQuantity: _nullableInt(rawSku['stockQuantity']),
            position: number(rawSku['position']),
            active: rawSku['active'] != false,
            acceptsMoney:
                rawSku['acceptsMoney'] == true ||
                (rawSku['acceptsMoney'] == null && priceAmount != null),
            acceptsPoints:
                rawSku['acceptsPoints'] == true ||
                (rawSku['acceptsPoints'] == null && pricePoints != null),
          ),
        );
      }
      skus.sort((a, b) => a.position.compareTo(b.position));
    }
    return StorefrontProduct(
      id: id,
      categoryId: catId != null && catId > 0 ? catId : null,
      title: plainText(item['title']).trim(),
      subtitle: plainText(item['subtitle']).trim(),
      descriptionHtml: '${item['description'] ?? ''}',
      coverUrl: '${item['coverUrl'] ?? ''}'.trim(),
      videoUrl: '${item['videoUrl'] ?? ''}'.trim(),
      imageUrls: imageUrls,
      attributes: attributes,
      listedAt: nextTimestamp(item['listedAt'], includeTime: false),
      merchantId: number(item['merchantId']),
      merchantName: plainText(item['merchantName'] ?? '官方小店').trim(),
      merchantAvatarUrl: '${item['merchantAvatarUrl'] ?? ''}'.trim(),
      minPriceAmount: _nullableMoney(item['minPriceAmount']),
      minPricePoints: _nullableInt(item['minPricePoints']),
      originalAmount: _nullableMoney(item['originalAmount']),
      originalPoints: _nullableInt(item['originalPoints']),
      skuCount: number(item['skuCount']),
      soldOut: item['soldOut'] == true,
      isFavorited: favorited,
      discount: discount,
      skus: skus,
    );
  }

  CartItem _decodeCartItem(JsonMap item) {
    final rawProd = item['productId'];
    final prodId = rawProd == null ? null : int.tryParse('$rawProd');
    final rawMerch = item['merchantId'];
    final merchId = rawMerch == null ? null : int.tryParse('$rawMerch');
    return CartItem(
      itemId: identifier(item['itemId']),
      skuId: identifier(item['skuId']),
      productId: prodId != null && prodId > 0 ? prodId : null,
      productTitle: plainText(item['productTitle'] ?? '失效商品').trim(),
      coverUrl: '${item['coverUrl'] ?? ''}'.trim(),
      skuName: plainText(item['skuName']).trim(),
      priceAmount: _nullableMoney(item['priceAmount']),
      pricePoints: _nullableInt(item['pricePoints']),
      quantity: number(item['quantity']).clamp(1, 999),
      maxQuantity: (int.tryParse('${item['maxQuantity']}') ?? 99).clamp(1, 999),
      merchantId: merchId != null && merchId > 0 ? merchId : null,
      merchantName: plainText(item['merchantName'] ?? '店铺').trim(),
      available: item['available'] != false,
      unavailableReason: plainText(item['unavailableReason']).trim(),
    );
  }

  ShippingAddress _decodeAddress(JsonMap item) => ShippingAddress(
    id: identifier(item['id']),
    receiverName: plainText(item['receiverName']).trim(),
    receiverPhone: plainText(item['receiverPhone']).trim(),
    province: plainText(item['province']).trim(),
    city: plainText(item['city']).trim(),
    district: plainText(item['district']).trim(),
    detail: plainText(item['detail']).trim(),
    postalCode: plainText(item['postalCode']).trim(),
    defaultAddress: item['defaultAddress'] == true,
  );

  OrderQuote _decodeQuote(JsonMap item) {
    final lines = List<OrderQuoteLine>.unmodifiable([
      for (final rawLine in objects(item['lines'] ?? const []))
        if (identifier(rawLine['skuId']) > 0)
          OrderQuoteLine(
            skuId: identifier(rawLine['skuId']),
            unitPriceAmount: _nullableMoney(
              rawLine['unitPriceAmount'] ?? rawLine['unitAmount'],
            ),
            unitPricePoints: _nullableInt(
              rawLine['unitPricePoints'] ?? rawLine['unitPoints'],
            ),
            quantity: number(rawLine['quantity']).clamp(1, 999),
          ),
    ]);
    return OrderQuote(
      merchantId: identifier(item['merchantId']),
      cashPayable: item['cashPayable'] == true,
      pointsPayable: item['pointsPayable'] == true,
      goodsAmount: _moneyOrZero(item['goodsAmount']),
      goodsPoints: number(item['goodsPoints']),
      discountAmount: _moneyOrZero(item['discountAmount']),
      shippingAmount: _moneyOrZero(item['shippingAmount']),
      shippingPoints: number(item['shippingPoints']),
      totalAmount: _moneyOrZero(item['totalAmount']),
      totalPoints: number(item['totalPoints']),
      freeShippingOverAmount: _nullableMoney(item['freeShippingOverAmount']),
      freeShippingOverPoints: _nullableInt(item['freeShippingOverPoints']),
      lines: lines,
    );
  }

  ShopOrder _decodeOrder(JsonMap item) {
    final lines = <ShopOrderLine>[];
    for (final line in objects(item['lines'] ?? const [])) {
      final rawProd = line['productId'];
      final rawSku = line['skuId'];
      lines.add(
        ShopOrderLine(
          id: identifier(line['id']),
          productId: rawProd == null ? null : int.tryParse('$rawProd'),
          skuId: rawSku == null ? null : int.tryParse('$rawSku'),
          productTitle: plainText(line['productTitle']).trim(),
          skuName: plainText(line['skuName']).trim(),
          imageUrl: '${line['imageUrl'] ?? ''}'.trim(),
          unitPriceAmount: _nullableMoney(line['unitPriceAmount']),
          unitPricePoints: _nullableInt(line['unitPricePoints']),
          quantity: number(line['quantity']).clamp(1, 999),
          lineTotalAmount: _moneyOrZero(line['lineTotalAmount']),
          lineTotalPoints: number(line['lineTotalPoints']),
        ),
      );
    }
    ShopOrderShipment? shipment;
    if (item['shipment'] is Map) {
      final s = jsonObject(item['shipment']);
      shipment = ShopOrderShipment(
        receiverName: plainText(s['receiverName']).trim(),
        receiverPhone: plainText(s['receiverPhone']).trim(),
        province: plainText(s['province']).trim(),
        city: plainText(s['city']).trim(),
        district: plainText(s['district']).trim(),
        detail: plainText(s['detail']).trim(),
        carrier: plainText(s['carrier']).trim(),
        trackingNo: plainText(s['trackingNo']).trim(),
        shippedAt: nextTimestamp(s['shippedAt']),
      );
    }
    return ShopOrder(
      id: identifier(item['id']),
      orderNo: '${item['orderNo'] ?? ''}'.trim(),
      merchantId: identifier(item['merchantId']),
      merchantName: plainText(item['merchantName'] ?? '店铺').trim(),
      status: decodeOrderStatus('${item['status'] ?? ''}'),
      paymentMethod: '${item['paymentMethod'] ?? ''}'.trim(),
      totalAmount: _moneyOrZero(item['totalAmount']),
      totalPoints: number(item['totalPoints']),
      shippingAmount: _moneyOrZero(item['shippingAmount']),
      shippingPoints: number(item['shippingPoints']),
      discountAmount: _moneyOrZero(item['discountAmount']),
      createdAt: nextTimestamp(item['createdAt']),
      paidAt: nextTimestamp(item['paidAt']),
      cancelReason: plainText(item['cancelReason']).trim(),
      shipment: shipment,
      lines: lines,
    );
  }

  @override
  Future<List<ProductCategory>> categories() {
    final cached = _categoriesCache;
    if (cached != null) return Future.value(cached);
    final generation = client.session.generation;
    final pending = _categoriesInFlight;
    if (pending != null && _categoriesInFlightGeneration == generation) {
      return pending;
    }
    final epoch = _cacheEpoch;
    late final Future<List<ProductCategory>> request;
    request = _fetchCategories(generation, epoch).whenComplete(() {
      if (identical(_categoriesInFlight, request)) {
        _categoriesInFlight = null;
        _categoriesInFlightGeneration = null;
      }
    });
    _categoriesInFlight = request;
    _categoriesInFlightGeneration = generation;
    return request;
  }

  Future<List<ProductCategory>> _fetchCategories(
    int generation,
    int epoch,
  ) async {
    final rows = objects(
      await client.request('GET', '/api/v1/commerce/storefront/categories'),
    );
    final result = List<ProductCategory>.unmodifiable([
      for (final row in rows)
        ProductCategory(
          id: identifier(row['id']),
          parentId: row['parentId'] == null
              ? null
              : int.tryParse('${row['parentId']}'),
          slug: '${row['slug'] ?? ''}',
          displayName: plainText(row['displayName']).trim(),
          description: plainText(row['description']).trim(),
        ),
    ]);
    if (client.session.generation == generation && _cacheEpoch == epoch) {
      _categoriesCache = result;
    }
    return result;
  }

  @override
  Future<StorefrontDiscovery> discovery() async {
    final raw = jsonObject(
      await client.request('GET', '/api/v1/commerce/storefront/discovery'),
    );
    final promotions = objects(
      raw['promotions'] ?? const [],
    ).map(_decodeProduct).toList(growable: false);
    final arrivals = objects(
      raw['arrivals'] ?? const [],
    ).map(_decodeProduct).toList(growable: false);
    return StorefrontDiscovery(promotions: promotions, arrivals: arrivals);
  }

  static String? _normalizeNonNegativePrice(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0) return null;
    return trimmed;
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
    final trimmed = keyword?.trim() ?? '';
    final parsedMerchantId = merchantId == null
        ? null
        : int.tryParse(merchantId.trim());
    final normalizedMinPrice = _normalizeNonNegativePrice(minPrice);
    final normalizedMaxPrice = _normalizeNonNegativePrice(maxPrice);
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/commerce/storefront/products',
        query: {
          'page': '$page',
          'size': '20',
          'sort': sort.wireValue,
          if (categoryId != null && categoryId > 0) 'categoryId': '$categoryId',
          if (parsedMerchantId != null && parsedMerchantId > 0)
            'merchantId': '$parsedMerchantId',
          if (trimmed.isNotEmpty) 'keyword': trimmed,
          'currencyType': ?currencyType?.wireValue,
          'minPrice': ?normalizedMinPrice,
          'maxPrice': ?normalizedMaxPrice,
          if (inStockOnly) 'inStockOnly': 'true',
        },
      ),
      _decodeProduct,
    );
  }

  @override
  Future<List<String>> searchSuggestions(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const [];
    final raw = await client.request(
      'GET',
      '/api/v1/commerce/storefront/suggest',
      query: {'keyword': trimmed},
    );
    if (raw is! List) return const [];
    final results = <String>[];
    for (final item in raw) {
      final suggestion = plainText(item).trim();
      if (suggestion.isNotEmpty) results.add(suggestion);
    }
    return List.unmodifiable(results);
  }

  @override
  Future<StorefrontProduct> productDetail(int productId) async {
    final owner = client.session.generation;
    final productFuture = client.request(
      'GET',
      '/api/v1/commerce/storefront/products/$productId',
    );
    final Future<bool>? favoriteFuture = client.session.isLoggedIn
        ? favoritedProductIds([productId])
              .then((favIds) => favIds.contains(productId))
              .catchError((Object _) => false)
        : null;
    final raw = jsonObject(await productFuture);
    final isFavorited = favoriteFuture == null ? false : await favoriteFuture;
    final favorited =
        isFavorited &&
        client.session.isLoggedIn &&
        owner == client.session.generation;
    return _decodeProduct(raw, favorited: favorited);
  }

  @override
  Future<StorefrontShop?> getShop(String merchantId) async {
    final id = int.tryParse(merchantId.trim());
    if (id == null || id <= 0) return null;
    return shopProfile(id);
  }

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) async {
    if (merchantId <= 0) return null;
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/commerce/storefront/shops/$merchantId',
      ),
    );
    return StorefrontShop(
      id: identifier(raw['id']),
      displayName: plainText(raw['displayName']).trim(),
      summary: plainText(raw['summary']).trim(),
      avatarUrl: '${raw['avatarUrl'] ?? ''}'.trim(),
    );
  }

  @override
  Future<ShopOffers?> shopOffers(int merchantId) async {
    if (merchantId <= 0) return null;
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/commerce/storefront/shops/$merchantId/offers',
      ),
    );
    final shipping = objectOrEmpty(raw['shipping']);
    final spend = objectOrEmpty(raw['spendDiscount']);
    final tiers = <SpendDiscountTier>[];
    for (final tier in objects(spend['tiers'] ?? const [])) {
      final threshold = _nullableMoney(tier['threshold']);
      final discount = _nullableMoney(tier['discount']);
      if (threshold != null && discount != null) {
        tiers.add(SpendDiscountTier(threshold: threshold, discount: discount));
      }
    }
    return ShopOffers(
      feeAmount: _moneyOrZero(shipping['feeAmount']),
      feePoints: number(shipping['feePoints']),
      freeOverAmount: _nullableMoney(shipping['freeOverAmount']),
      freeOverPoints: _nullableInt(shipping['freeOverPoints']),
      spendDiscountEndsAt: nextTimestamp(spend['endsAt']),
      spendTiers: tiers,
    );
  }

  @override
  Future<ProductEvaluationSummary> evaluationSummary(int productId) async {
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/commerce/storefront/products/$productId/evaluations/summary',
      ),
    );
    final rawAvg = raw['averageScore'];
    final avg = rawAvg is num
        ? rawAvg.toDouble()
        : double.tryParse('${rawAvg ?? ''}');
    return ProductEvaluationSummary(
      total: number(raw['total']),
      averageScore: avg != null && avg.isFinite ? avg : null,
      positive: number(raw['positive']),
      neutral: number(raw['neutral']),
      negative: number(raw['negative']),
      withImages: number(raw['withImages']),
    );
  }

  ProductEvaluationItem _decodeEvaluation(JsonMap item) {
    final author = objectOrEmpty(item['author']);
    final reply = objectOrEmpty(item['reply']);
    final images = <String>[];
    if (item['imageUrls'] is List) {
      for (final img in item['imageUrls'] as List) {
        final s = '$img'.trim();
        if (s.isNotEmpty) images.add(s);
      }
    }
    final isSys = item['systemDefault'] == true;
    final authorName = plainText(author['displayName']).trim();
    return ProductEvaluationItem(
      id: identifier(item['id']),
      score: number(item['score']).clamp(1, 5),
      authorName: isSys ? '系统默认好评' : (authorName.isEmpty ? '匿名买家' : authorName),
      authorAvatar: '${author['avatar'] ?? ''}'.trim(),
      content: plainText(item['content']).trim(),
      skuName: plainText(item['skuName']).trim(),
      createdAt: nextTimestamp(item['createdAt'], includeTime: false),
      replyContent: plainText(reply['content']).trim(),
      systemDefault: isSys,
      imageUrls: images,
    );
  }

  @override
  Future<List<ProductEvaluationItem>> topEvaluations(int productId) async {
    final page = numberedPage(
      await client.request(
        'GET',
        '/api/v1/commerce/storefront/products/$productId/evaluations',
        query: {'page': '1', 'size': '3'},
      ),
      _decodeEvaluation,
    );
    return page.items;
  }

  @override
  Future<PageSlice<ProductEvaluationItem>> evaluations(
    int productId,
    int page, {
    ProductEvaluationFilter filter = ProductEvaluationFilter.all,
  }) async => numberedPage(
    await client.request(
      'GET',
      '/api/v1/commerce/storefront/products/$productId/evaluations',
      query: {'page': '$page', 'size': '15', 'filter': filter.apiValue},
    ),
    _decodeEvaluation,
  );

  @override
  Future<ShopContactTarget?> shopContact(
    int merchantId, {
    int? productId,
    int? orderId,
  }) async {
    if (merchantId <= 0) return null;
    final productParam = productId != null && productId > 0
        ? '$productId'
        : null;
    final orderParam = orderId != null && orderId > 0 ? '$orderId' : null;
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/commerce/shops/$merchantId/contact',
        requireLogin: true,
        query: {'productId': ?productParam, 'orderId': ?orderParam},
      ),
    );
    final userId = int.tryParse('${raw['userId']}') ?? 0;
    if (userId <= 0) return null;
    final shop = objectOrEmpty(raw['shop']);
    ShopContactOrder? contactOrder;
    final rawOrder = raw['order'];
    if (rawOrder is Map) {
      final orderMap = objectOrEmpty(rawOrder);
      final parsedOrderId = identifier(orderMap['id']);
      final orderNo = '${orderMap['orderNo'] ?? ''}'.trim();
      if (parsedOrderId > 0 || orderNo.isNotEmpty) {
        contactOrder = ShopContactOrder(
          id: parsedOrderId,
          orderNo: orderNo,
          status: decodeOrderStatus('${orderMap['status'] ?? ''}'),
          coverUrl: '${orderMap['coverUrl'] ?? ''}'.trim(),
          summaryTitle: plainText(orderMap['summaryTitle']).trim(),
        );
      }
    }
    return ShopContactTarget(
      userId: userId,
      displayName: plainText(
        raw['displayName'] ?? shop['displayName'] ?? '店主',
      ).trim(),
      avatarUrl: '${raw['avatarUrl'] ?? shop['avatarUrl'] ?? ''}'.trim(),
      shopName: plainText(shop['displayName']).trim(),
      order: contactOrder,
    );
  }

  @override
  Future<PageSlice<StorefrontProduct>> favoriteProducts(int page) async =>
      numberedPage(
        await client.request(
          'GET',
          '/api/v1/commerce/favorites',
          requireLogin: true,
          query: {'page': '$page', 'size': '20'},
        ),
        (item) => _decodeProduct(item, favorited: true),
      );

  @override
  Future<Set<int>> favoritedProductIds(List<int> productIds) async {
    if (productIds.isEmpty || !client.session.isLoggedIn) return const {};
    final raw = await client.request(
      'GET',
      '/api/v1/commerce/favorites/contains',
      requireLogin: true,
      query: {'productIds': productIds.join(',')},
    );
    if (raw is! List) return const {};
    return {
      for (final entry in raw)
        if (int.tryParse('$entry') != null) int.parse('$entry'),
    };
  }

  @override
  Future<bool> setProductFavorite(int productId, bool active) async {
    final raw = await client.request(
      active ? 'PUT' : 'DELETE',
      '/api/v1/commerce/favorites/$productId',
      requireLogin: true,
    );
    return raw == true;
  }

  @override
  Future<List<CartItem>> cart() async {
    final rows = objects(
      await client.request('GET', '/api/v1/commerce/cart', requireLogin: true),
    );
    return List.unmodifiable(rows.map(_decodeCartItem));
  }

  @override
  Future<CartItem> addToCart({
    required int skuId,
    required int quantity,
  }) async => _decodeCartItem(
    jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/cart/items',
        requireLogin: true,
        body: {'skuId': '$skuId', 'quantity': quantity},
      ),
    ),
  );

  @override
  Future<CartItem> updateCartQuantity(int itemId, int quantity) async =>
      _decodeCartItem(
        jsonObject(
          await client.request(
            'PUT',
            '/api/v1/commerce/cart/items/$itemId',
            requireLogin: true,
            body: {'quantity': quantity},
          ),
        ),
      );

  @override
  Future<void> removeCartItems(List<int> itemIds) async {
    if (itemIds.isEmpty) return;
    await client.request(
      'DELETE',
      '/api/v1/commerce/cart/items',
      requireLogin: true,
      body: {'itemIds': itemIds.map((id) => '$id').toList(growable: false)},
    );
  }

  @override
  Future<List<ShippingAddress>> addresses() async {
    final rows = objects(
      await client.request(
        'GET',
        '/api/v1/commerce/addresses',
        requireLogin: true,
      ),
    );
    return List.unmodifiable(rows.map(_decodeAddress));
  }

  @override
  Future<ShippingAddress> saveAddress(
    ShippingAddressDraft draft, {
    int? addressId,
  }) async {
    final body = <String, dynamic>{
      'receiverName': draft.receiverName.trim(),
      'receiverPhone': draft.receiverPhone.trim(),
      'province': draft.province.trim(),
      'city': draft.city.trim(),
      if (draft.district.trim().isNotEmpty) 'district': draft.district.trim(),
      'detail': draft.detail.trim(),
      if (draft.postalCode.trim().isNotEmpty)
        'postalCode': draft.postalCode.trim(),
      'makeDefault': draft.makeDefault,
    };
    final raw = jsonObject(
      await client.request(
        addressId == null ? 'POST' : 'PUT',
        addressId == null
            ? '/api/v1/commerce/addresses'
            : '/api/v1/commerce/addresses/$addressId',
        requireLogin: true,
        body: body,
      ),
    );
    return _decodeAddress(raw);
  }

  @override
  Future<ShippingAddress> markAddressDefault(int addressId) async =>
      _decodeAddress(
        jsonObject(
          await client.request(
            'POST',
            '/api/v1/commerce/addresses/$addressId/default',
            requireLogin: true,
          ),
        ),
      );

  @override
  Future<void> deleteAddress(int addressId) async {
    await client.request(
      'DELETE',
      '/api/v1/commerce/addresses/$addressId',
      requireLogin: true,
    );
  }

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async {
    final rows = objects(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/quote',
        requireLogin: true,
        body: {
          if (items != null)
            'items': [
              for (final item in items)
                {'skuId': '${item.skuId}', 'quantity': item.quantity},
            ],
          if (cartItemIds != null)
            'cartItemIds': [for (final id in cartItemIds) '$id'],
        },
      ),
    );
    return List.unmodifiable(rows.map(_decodeQuote));
  }

  @override
  Future<List<CheckoutReceipt>> checkout({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    int? addressId,
    required List<OrderQuote> quotes,
  }) async {
    if (quotes.isEmpty) throw const ApiException('请先获取结算报价');
    final merchants = quotes.map((q) => q.merchantId).toSet();
    if (merchants.length != quotes.length) {
      throw const ApiException('请重新获取结算报价');
    }
    return client.purchase<List<CheckoutReceipt>>(
      '/api/v1/checkouts',
      {
        if (items != null)
          'items': [
            for (final item in items)
              {'skuId': '${item.skuId}', 'quantity': item.quantity},
          ],
        if (cartItemIds != null)
          'cartItemIds': [for (final id in cartItemIds) '$id'],
        if (addressId != null && addressId > 0) 'addressId': '$addressId',
        'confirmedTotals': [
          for (final q in quotes)
            {
              'merchantId': '${q.merchantId}',
              'totalAmount': q.totalAmount,
              'totalPoints': q.totalPoints,
            },
        ],
      },
      (data) {
        final rows = objects(data);
        final receipts = <CheckoutReceipt>[
          for (final row in rows)
            CheckoutReceipt(
              id: identifier(row['id']),
              orderNo: '${row['orderNo'] ?? ''}',
              merchantId: identifier(row['merchantId']),
              status: decodeOrderStatus('${row['status'] ?? ''}'),
              totalAmount: _moneyOrZero(row['totalAmount']),
              totalPoints: number(row['totalPoints']),
              cashPayable: row['cashPayable'] == true,
              pointsPayable: row['pointsPayable'] == true,
            ),
        ];
        if (receipts.length != merchants.length ||
            receipts.any((r) => r.orderNo.trim().isEmpty) ||
            receipts.map((r) => r.id).toSet().length != receipts.length ||
            receipts.any((r) => !merchants.remove(r.merchantId))) {
          throw const ApiException('订单回执不完整，请先核对我的订单');
        }
        return List.unmodifiable(receipts);
      },
    );
  }

  @override
  Future<PageSlice<ShopOrder>> orders(
    int page, {
    OrderStatus? status,
    String? keyword,
  }) async {
    final trimmed = keyword?.trim() ?? '';
    final normalizedKeyword = trimmed.isEmpty
        ? null
        : (trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed);
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/commerce/orders',
        requireLogin: true,
        query: {
          'page': '$page',
          'size': '20',
          'status': ?status?.wireValue,
          'keyword': ?normalizedKeyword,
        },
      ),
      _decodeOrder,
    );
  }

  @override
  Future<ShopOrder> orderDetail(int orderId) async {
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/commerce/orders/$orderId',
        requireLogin: true,
      ),
    );
    return _decodeOrder(jsonObject(raw['order'] ?? raw));
  }

  @override
  Future<ShopOrder> payOrderWithWallet(
    int orderId, {
    required bool usePoints,
  }) async {
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/$orderId/pay',
        requireLogin: true,
        body: {'method': usePoints ? 'POINTS' : 'BALANCE'},
      ),
    );
    return _decodeOrder(jsonObject(raw['order'] ?? raw));
  }

  @override
  Future<List<OnlinePaymentChannel>> paymentChannels() {
    final generation = client.session.generation;
    final cached = _paymentChannelsCache;
    final cachedAt = _paymentChannelsCachedAt;
    if (cached != null &&
        cachedAt != null &&
        _paymentChannelsGeneration == generation) {
      final elapsed = _clock().difference(cachedAt);
      if (!elapsed.isNegative && elapsed < _paymentChannelsTtl) {
        return Future.value(cached);
      }
    }
    final pending = _paymentChannelsInFlight;
    if (pending != null && _paymentChannelsInFlightGeneration == generation) {
      return pending;
    }
    final epoch = _cacheEpoch;
    late final Future<List<OnlinePaymentChannel>> request;
    request = _fetchPaymentChannels(generation, epoch).whenComplete(() {
      if (identical(_paymentChannelsInFlight, request)) {
        _paymentChannelsInFlight = null;
        _paymentChannelsInFlightGeneration = null;
      }
    });
    _paymentChannelsInFlight = request;
    _paymentChannelsInFlightGeneration = generation;
    return request;
  }

  Future<List<OnlinePaymentChannel>> _fetchPaymentChannels(
    int generation,
    int epoch,
  ) async {
    final data = await client.request(
      'GET',
      '/api/v1/commerce/payments/channels',
      requireLogin: true,
    );
    final rawList = data is List
        ? data
        : (data is Map && data['channels'] is List
              ? data['channels'] as List
              : const <dynamic>[]);
    final result = <OnlinePaymentChannel>[];
    for (final entry in rawList) {
      final decoded = decodeOnlinePaymentChannel('$entry');
      if (decoded != null && !result.contains(decoded)) {
        result.add(decoded);
      }
    }
    final unmodifiable = List<OnlinePaymentChannel>.unmodifiable(result);
    if (client.session.generation == generation && _cacheEpoch == epoch) {
      _paymentChannelsCache = unmodifiable;
      _paymentChannelsCachedAt = _clock();
      _paymentChannelsGeneration = generation;
    }
    return unmodifiable;
  }

  @override
  Future<CashOrderPayment> payOrderOnline(
    int orderId, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async {
    final target = returnTarget?.trim() ?? '';
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/$orderId/pay',
        requireLogin: true,
        body: {
          'method': 'CASH',
          'channel': channel.wireValue,
          if (target.isNotEmpty) 'returnTarget': target,
        },
      ),
    );
    final launchRaw = raw['launchUrl'];
    final launchUrl = launchRaw is String && launchRaw.trim().isNotEmpty
        ? launchRaw.trim()
        : null;
    return CashOrderPayment(
      order: _decodeOrder(jsonObject(raw['order'] ?? raw)),
      launchUrl: launchUrl,
    );
  }

  @override
  Future<ShopOrder> syncOrderPayment(int orderId) async {
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/$orderId/payment/sync',
        requireLogin: true,
      ),
    );
    return _decodeOrder(jsonObject(raw['order'] ?? raw));
  }

  List<int> _decodeOrderIds(Object? raw, List<ShopOrder> fallbackOrders) {
    if (raw is List) {
      final ids = <int>[];
      for (final entry in raw) {
        final parsed = identifier(entry);
        if (parsed > 0) ids.add(parsed);
      }
      if (ids.isNotEmpty) return List.unmodifiable(ids);
    }
    return List.unmodifiable(
      fallbackOrders.map((order) => order.id).where((id) => id > 0),
    );
  }

  @override
  Future<PaymentGroupLaunchResult> payOrdersBatch(
    List<int> orderIds, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async {
    final normalizedIds = <int>[];
    final seen = <int>{};
    for (final id in orderIds) {
      if (id <= 0) {
        throw const ApiException('待支付订单编号无效');
      }
      if (seen.add(id)) {
        normalizedIds.add(id);
      }
    }
    if (normalizedIds.isEmpty) {
      throw const ApiException('请选择至少一笔待支付订单');
    }
    final target = returnTarget?.trim() ?? '';
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/pay/batch',
        requireLogin: true,
        body: {
          'orderIds': normalizedIds,
          'method': 'CASH',
          'channel': channel.wireValue,
          if (target.isNotEmpty) 'returnTarget': target,
        },
      ),
    );
    final groupId = identifier(raw['groupId']);
    if (groupId <= 0) {
      throw const ApiException('合并支付单号缺失，请稍后核对订单状态');
    }
    final orders = objects(
      raw['orders'] ?? const [],
    ).map(_decodeOrder).toList(growable: false);
    final launchRaw = raw['launchUrl'];
    final launchUrl = launchRaw is String && launchRaw.trim().isNotEmpty
        ? launchRaw.trim()
        : null;
    return PaymentGroupLaunchResult(
      groupId: groupId,
      outTradeNo: '${raw['outTradeNo'] ?? ''}'.trim(),
      totalAmount: _moneyOrZero(raw['totalAmount']),
      orderIds: _decodeOrderIds(raw['orderIds'], orders),
      orders: orders,
      launchUrl: launchUrl,
    );
  }

  @override
  Future<PaymentGroupSyncResult> syncPaymentGroup(int groupId) async {
    if (groupId <= 0) {
      throw const ApiException('合并支付单号无效');
    }
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/payments/groups/$groupId/sync',
        requireLogin: true,
      ),
    );
    final resolvedGroupId = identifier(raw['groupId']);
    final orders = objects(
      raw['orders'] ?? const [],
    ).map(_decodeOrder).toList(growable: false);
    return PaymentGroupSyncResult(
      groupId: resolvedGroupId > 0 ? resolvedGroupId : groupId,
      outTradeNo: '${raw['outTradeNo'] ?? ''}'.trim(),
      status: decodePaymentGroupStatus('${raw['status'] ?? ''}'),
      totalAmount: _moneyOrZero(raw['totalAmount']),
      paidAt: '${raw['paidAt'] ?? ''}'.trim(),
      orderIds: _decodeOrderIds(raw['orderIds'], orders),
      orders: orders,
    );
  }

  @override
  Future<WalletRechargeInitiation> initiateWalletRecharge({
    required String amount,
    required OnlinePaymentChannel channel,
    String? returnTarget,
  }) async {
    final target = returnTarget?.trim() ?? '';
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/payments/recharges',
        requireLogin: true,
        body: {
          'amount': amount.trim(),
          'channel': channel.wireValue,
          if (target.isNotEmpty) 'returnTarget': target,
        },
      ),
    );
    final payNo = '${raw['payNo'] ?? ''}'.trim();
    if (payNo.isEmpty) {
      throw const ApiException('充值单号缺失，请稍后核对余额记录');
    }
    final launchRaw = raw['launchUrl'];
    final launchUrl = launchRaw is String && launchRaw.trim().isNotEmpty
        ? launchRaw.trim()
        : null;
    return WalletRechargeInitiation(
      payNo: payNo,
      amount: _moneyOrZero(raw['amount']),
      launchUrl: launchUrl,
    );
  }

  @override
  Future<WalletRechargeResult> syncWalletRecharge(String payNo) async {
    final trimmed = payNo.trim();
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/payments/recharges/${Uri.encodeComponent(trimmed)}/sync',
        requireLogin: true,
      ),
    );
    return WalletRechargeResult(
      payNo: '${raw['payNo'] ?? trimmed}'.trim(),
      status: decodeWalletRechargeStatus('${raw['status'] ?? ''}'),
      amount: _moneyOrZero(raw['amount']),
      paidAt: '${raw['paidAt'] ?? ''}'.trim(),
    );
  }

  @override
  Future<ShopOrder> cancelOrder(int orderId) async => _decodeOrder(
    jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/$orderId/cancel',
        requireLogin: true,
      ),
    ),
  );

  @override
  Future<ShopOrder> confirmReceipt(int orderId) async => _decodeOrder(
    jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/$orderId/receipt',
        requireLogin: true,
      ),
    ),
  );

  MyOrderEvaluation _decodeMyOrderEvaluation(JsonMap item) {
    final reply = objectOrEmpty(item['reply']);
    final images = <String>[];
    if (item['imageUrls'] is List) {
      for (final img in item['imageUrls'] as List) {
        final s = '$img'.trim();
        if (s.isNotEmpty) images.add(s);
      }
    }
    return MyOrderEvaluation(
      id: identifier(item['id']),
      orderLineId: identifier(item['orderLineId']),
      score: number(item['score']).clamp(1, 5),
      content: plainText(item['content']).trim(),
      imageUrls: images,
      anonymous: item['anonymous'] == true,
      systemDefault: item['systemDefault'] == true,
      createdAt: nextTimestamp(item['createdAt'], includeTime: false),
      replyContent: plainText(reply['content']).trim(),
      repliedAt: nextTimestamp(reply['repliedAt'], includeTime: false),
      hidden: item['hidden'] == true,
      hiddenReason: plainText(item['hiddenReason']).trim(),
    );
  }

  List<String> _normalizeEvaluationImageUrls(List<String> raw) {
    if (raw.isEmpty) return const [];
    final unique = <String>[];
    for (final entry in raw) {
      final url = entry.trim();
      if (url.isEmpty || unique.contains(url)) continue;
      unique.add(url);
    }
    if (unique.length > MyOrderEvaluation.maxImages) {
      throw const ApiException('评价图片最多上传 ${MyOrderEvaluation.maxImages} 张');
    }
    return List.unmodifiable(unique);
  }

  @override
  Future<List<MyOrderEvaluation>> orderEvaluations(int orderId) async {
    final rows = objects(
      await client.request(
        'GET',
        '/api/v1/commerce/orders/$orderId/evaluations',
        requireLogin: true,
      ),
    );
    return List.unmodifiable(rows.map(_decodeMyOrderEvaluation));
  }

  @override
  Future<MyOrderEvaluation> submitOrderLineEvaluation(
    int orderId,
    int lineId, {
    required int score,
    required String content,
    List<String> imageUrls = const [],
    bool anonymous = false,
  }) async {
    if (score < 1 || score > 5) {
      throw const ApiException('请选择 1 到 5 星评分');
    }
    final trimmedContent = content.trim();
    if (trimmedContent.length > MyOrderEvaluation.maxContentLength) {
      throw const ApiException(
        '评价内容不能超过 ${MyOrderEvaluation.maxContentLength} 字',
      );
    }
    final normalizedImages = _normalizeEvaluationImageUrls(imageUrls);
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/commerce/orders/$orderId/lines/$lineId/evaluation',
        requireLogin: true,
        body: {
          'score': score,
          'content': trimmedContent.isEmpty ? null : trimmedContent,
          'imageUrls': normalizedImages,
          'anonymous': anonymous,
        },
      ),
    );
    return _decodeMyOrderEvaluation(raw);
  }

  @override
  Future<String> uploadEvaluationImage(UploadableImage image) =>
      _uploader.uploadPublicImage(image);

  AfterSaleEvidence _decodeEvidence(JsonMap item) {
    final assetId = identifier(item['assetId']);
    final rawUrl = '${item['url'] ?? ''}'.trim();
    return AfterSaleEvidence(
      assetId: assetId,
      url: rawUrl.isEmpty ? '/api/v1/media/$assetId/content' : rawUrl,
      mimeType: '${item['mimeType'] ?? ''}'.trim(),
      byteSize: number(item['byteSize']),
      width: _nullableInt(item['width']),
      height: _nullableInt(item['height']),
    );
  }

  AfterSaleEvent _decodeAfterSaleEvent(JsonMap item) {
    final rawFrom = '${item['from'] ?? ''}'.trim();
    final evidences = objects(
      item['evidences'] ?? const [],
    ).map(_decodeEvidence).toList(growable: false);
    return AfterSaleEvent(
      fromStatus: rawFrom.isEmpty ? null : decodeAfterSaleStatus(rawFrom),
      toStatus: decodeAfterSaleStatus('${item['to'] ?? ''}'),
      actor: decodeAfterSaleActor('${item['actor'] ?? ''}'),
      actorId: _nullableInt(item['actorId']),
      note: plainText(item['note']).trim(),
      refundProgress: '${item['refundProgress'] ?? ''}'.trim(),
      createdAt: nextTimestamp(item['createdAt']),
      evidences: evidences,
    );
  }

  AfterSaleRefund _decodeAfterSaleRefund(JsonMap item) => AfterSaleRefund(
    id: identifier(item['id']),
    refundNo: '${item['refundNo'] ?? ''}'.trim(),
    method: '${item['method'] ?? ''}'.trim(),
    amount: _nullableMoney(item['amount']),
    points: _nullableInt(item['points']),
    status: decodeAfterSaleRefundStatus('${item['status'] ?? ''}'),
    failureReason: plainText(item['failureReason']).trim(),
    createdAt: nextTimestamp(item['createdAt']),
    finishedAt: nextTimestamp(item['finishedAt']),
  );

  AfterSaleClaim _decodeAfterSale(JsonMap item) => AfterSaleClaim(
    id: identifier(item['id']),
    orderId: identifier(item['orderId']),
    orderNo: '${item['orderNo'] ?? ''}'.trim(),
    buyerUserId: number(item['buyerUserId']),
    merchantId: number(item['merchantId']),
    merchantName: plainText(item['merchantName'] ?? '店铺').trim(),
    type: decodeAfterSaleType('${item['type'] ?? ''}'),
    status: decodeAfterSaleStatus('${item['status'] ?? ''}'),
    reason: plainText(item['reason']).trim(),
    resolutionNote: plainText(item['resolutionNote']).trim(),
    dueAt: nextTimestamp(item['dueAt']),
    returnReceiverName: plainText(item['returnReceiverName']).trim(),
    returnReceiverPhone: plainText(item['returnReceiverPhone']).trim(),
    returnReceiverAddress: plainText(item['returnReceiverAddress']).trim(),
    returnCarrier: plainText(item['returnCarrier']).trim(),
    returnTrackingNo: plainText(item['returnTrackingNo']).trim(),
    returnShippedAt: nextTimestamp(item['returnShippedAt']),
    paymentMethod: '${item['paymentMethod'] ?? ''}'.trim(),
    refundAmount: _nullableMoney(item['refundAmount']),
    refundPoints: number(item['refundPoints']),
    createdAt: nextTimestamp(item['createdAt']),
    closedAt: nextTimestamp(item['closedAt']),
  );

  List<int> _normalizeEvidenceAssetIds(List<int> raw) {
    if (raw.isEmpty) return const [];
    if (raw.length > _maxEvidencePerEvent) {
      throw const ApiException('单次最多上传 $_maxEvidencePerEvent 张凭证图片');
    }
    final unique = <int>{};
    for (final id in raw) {
      if (id <= 0) {
        throw const ApiException('凭证图片参数无效');
      }
      unique.add(id);
    }
    return List.unmodifiable(unique);
  }

  @override
  Future<PageSlice<AfterSaleClaim>> afterSales(int page) async => numberedPage(
    await client.request(
      'GET',
      '/api/v1/commerce/claims',
      requireLogin: true,
      query: {'page': '$page', 'size': '20'},
    ),
    _decodeAfterSale,
  );

  @override
  Future<List<AfterSaleClaim>> orderAfterSales(int orderId) async {
    final rows = objects(
      await client.request(
        'GET',
        '/api/v1/commerce/orders/$orderId/claims',
        requireLogin: true,
      ),
    );
    return List.unmodifiable(rows.map(_decodeAfterSale));
  }

  @override
  Future<AfterSaleDetail> afterSaleDetail(int afterSaleId) async {
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/commerce/claims/$afterSaleId',
        requireLogin: true,
      ),
    );
    final claim = _decodeAfterSale(jsonObject(raw['afterSale'] ?? raw));
    final events = objects(
      raw['timeline'] ?? raw['events'] ?? const [],
    ).map(_decodeAfterSaleEvent).toList(growable: false);
    final refunds = objects(
      raw['refunds'] ?? const [],
    ).map(_decodeAfterSaleRefund).toList(growable: false);
    return AfterSaleDetail(claim: claim, events: events, refunds: refunds);
  }

  @override
  Future<AfterSaleEvidence> uploadAfterSaleEvidence(
    UploadableImage image,
  ) async {
    final uploaded = await _uploader.uploadPrivateEvidenceImage(image);
    return AfterSaleEvidence(
      assetId: uploaded.assetId,
      url: uploaded.url,
      mimeType: uploaded.mimeType,
      byteSize: uploaded.byteSize,
    );
  }

  @override
  Future<AfterSaleClaim> applyAfterSale({
    required int orderId,
    required AfterSaleType type,
    required String reason,
    List<int> evidenceAssetIds = const [],
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw const ApiException('请写明申请售后的原因');
    }
    final normalizedIds = _normalizeEvidenceAssetIds(evidenceAssetIds);
    final body = <String, dynamic>{
      'orderId': orderId,
      'type': type.wireValue,
      'reason': trimmedReason,
      if (normalizedIds.isNotEmpty) 'evidenceAssetIds': normalizedIds,
    };
    return _decodeAfterSale(
      jsonObject(
        await client.request(
          'POST',
          '/api/v1/commerce/claims',
          requireLogin: true,
          body: body,
        ),
      ),
    );
  }

  @override
  Future<AfterSaleClaim> withdrawAfterSale(int afterSaleId) async =>
      _decodeAfterSale(
        jsonObject(
          await client.request(
            'POST',
            '/api/v1/commerce/claims/$afterSaleId/withdraw',
            requireLogin: true,
          ),
        ),
      );

  @override
  Future<AfterSaleClaim> shipAfterSaleReturn(
    int afterSaleId, {
    required String carrier,
    required String trackingNo,
  }) async {
    final trimmedCarrier = carrier.trim();
    final trimmedTracking = trackingNo.trim();
    if (trimmedCarrier.isEmpty || trimmedTracking.isEmpty) {
      throw const ApiException('请完整填写物流公司与运单号');
    }
    return _decodeAfterSale(
      jsonObject(
        await client.request(
          'POST',
          '/api/v1/commerce/claims/$afterSaleId/shipment',
          requireLogin: true,
          body: {'carrier': trimmedCarrier, 'trackingNo': trimmedTracking},
        ),
      ),
    );
  }

  @override
  Future<AfterSaleClaim> escalateAfterSale(
    int afterSaleId, {
    String? rebuttalNote,
    List<int> evidenceAssetIds = const [],
  }) async {
    final trimmedNote = rebuttalNote?.trim() ?? '';
    final normalizedIds = _normalizeEvidenceAssetIds(evidenceAssetIds);
    final body = <String, dynamic>{
      if (trimmedNote.isNotEmpty) 'rebuttalNote': trimmedNote,
      if (normalizedIds.isNotEmpty) 'evidenceAssetIds': normalizedIds,
    };
    return _decodeAfterSale(
      jsonObject(
        await client.request(
          'POST',
          '/api/v1/commerce/claims/$afterSaleId/escalate',
          requireLogin: true,
          body: body.isEmpty ? null : body,
        ),
      ),
    );
  }

  @override
  void clear() {
    _cacheEpoch++;
    _categoriesCache = null;
    _categoriesInFlight = null;
    _categoriesInFlightGeneration = null;
    _paymentChannelsCache = null;
    _paymentChannelsCachedAt = null;
    _paymentChannelsGeneration = null;
    _paymentChannelsInFlight = null;
    _paymentChannelsInFlightGeneration = null;
  }
}
