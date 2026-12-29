enum StorefrontSort {
  latest('最新上架'),
  priceAsc('价格从低到高'),
  priceDesc('价格从高到低');

  const StorefrontSort(this.label);
  final String label;
}

class ProductCategory {
  const ProductCategory({
    required this.id,
    required this.slug,
    required this.displayName,
    this.parentId,
    this.description = '',
  });

  final int id;
  final int? parentId;
  final String slug;
  final String displayName;
  final String description;
}

class ProductAttribute {
  const ProductAttribute({required this.name, required this.value});
  final String name;
  final String value;
}

class ProductDiscount {
  const ProductDiscount({required this.rate, this.name = '', this.endsAt = ''});

  final String name;
  final String rate;
  final String endsAt;

  String get badgeText {
    final match = RegExp(r'^0\.(\d)(\d)?\d*$').firstMatch(rate.trim());
    if (match != null) {
      final first = match[1]!;
      final second = match[2];
      final tenths = second != null && second != '0' ? '$first.$second' : first;
      return '$tenths折';
    }
    return name.isNotEmpty ? name : '限时特惠';
  }
}

class StorefrontDiscovery {
  StorefrontDiscovery({
    Iterable<StorefrontProduct> promotions = const [],
    Iterable<StorefrontProduct> arrivals = const [],
  }) : promotions = List.unmodifiable(promotions),
       arrivals = List.unmodifiable(arrivals);

  final List<StorefrontProduct> promotions;
  final List<StorefrontProduct> arrivals;

  bool get isEmpty => promotions.isEmpty && arrivals.isEmpty;
}

class SpendDiscountTier {
  const SpendDiscountTier({required this.threshold, required this.discount});
  final String threshold;
  final String discount;
}

class ShopOffers {
  ShopOffers({
    this.feeAmount = '0.00',
    this.feePoints = 0,
    this.freeOverAmount,
    this.freeOverPoints,
    this.spendDiscountEndsAt = '',
    Iterable<SpendDiscountTier> spendTiers = const [],
  }) : spendTiers = List.unmodifiable(spendTiers);

  final String feeAmount;
  final int feePoints;
  final String? freeOverAmount;
  final int? freeOverPoints;
  final String spendDiscountEndsAt;
  final List<SpendDiscountTier> spendTiers;

  String get shippingLabel {
    final fee = double.tryParse(feeAmount) ?? 0;
    if (fee <= 0 && feePoints <= 0) return '全场包邮';
    if (freeOverAmount != null && freeOverAmount!.isNotEmpty) {
      return '满 ¥$freeOverAmount 包邮（基础运费 ¥$feeAmount）';
    }
    if (freeOverPoints != null && freeOverPoints! > 0) {
      return '满 $freeOverPoints 积分包邮（基础运费 $feePoints 积分）';
    }
    if (fee > 0) return '运费 ¥$feeAmount';
    return '运费 $feePoints 积分';
  }
}

class StorefrontShop {
  const StorefrontShop({
    required this.id,
    required this.displayName,
    this.summary = '',
    this.avatarUrl = '',
  });

  final int id;
  final String displayName;
  final String summary;
  final String avatarUrl;
}

class ProductEvaluationSummary {
  const ProductEvaluationSummary({
    this.total = 0,
    this.averageScore,
    this.positive = 0,
    this.withImages = 0,
  });

  final int total;
  final double? averageScore;
  final int positive;
  final int withImages;

  int? get positiveRatePercent =>
      total <= 0 ? null : ((positive / total) * 100).round();
}

class ProductEvaluationItem {
  ProductEvaluationItem({
    required this.id,
    required this.score,
    this.authorName = '匿名买家',
    this.authorAvatar = '',
    this.content = '',
    this.skuName = '',
    this.createdAt = '',
    this.replyContent = '',
    this.systemDefault = false,
    Iterable<String> imageUrls = const [],
  }) : imageUrls = List.unmodifiable(imageUrls);

  final int id;
  final int score;
  final String authorName;
  final String authorAvatar;
  final String content;
  final String skuName;
  final String createdAt;
  final String replyContent;
  final bool systemDefault;
  final List<String> imageUrls;
}

class ShopContactTarget {
  const ShopContactTarget({
    required this.userId,
    required this.displayName,
    this.avatarUrl = '',
    this.shopName = '',
  });

  final int userId;
  final String displayName;
  final String avatarUrl;
  final String shopName;
}

class ProductSku {
  const ProductSku({
    required this.id,
    required this.displayName,
    this.imageUrl = '',
    this.priceAmount,
    this.pricePoints,
    this.originalAmount,
    this.regularPriceAmount,
    this.regularPricePoints,
    this.stockQuantity,
    this.position = 0,
    this.active = true,
    this.acceptsMoney = false,
    this.acceptsPoints = false,
  });

  final int id;
  final String displayName;
  final String imageUrl;
  final String? priceAmount;
  final int? pricePoints;
  final String? originalAmount;
  final String? regularPriceAmount;
  final int? regularPricePoints;
  final int? stockQuantity;
  final int position;
  final bool active;
  final bool acceptsMoney;
  final bool acceptsPoints;

  bool get inStock => stockQuantity == null || stockQuantity! > 0;
  int get purchaseLimit =>
      stockQuantity == null ? 99 : stockQuantity!.clamp(1, 999);

  String? get effectiveOriginalAmount {
    final current = priceAmount == null ? null : double.tryParse(priceAmount!);
    if (current == null) return null;
    String? bestText;
    var bestValue = current;
    for (final candidate in [regularPriceAmount, originalAmount]) {
      final parsed = candidate == null ? null : double.tryParse(candidate);
      if (parsed != null && parsed > bestValue + 0.001) {
        bestValue = parsed;
        bestText = candidate;
      }
    }
    return bestText;
  }

  int? get effectiveOriginalPoints {
    final current = pricePoints;
    final regular = regularPricePoints;
    if (current == null || regular == null || regular <= current) return null;
    return regular;
  }

  String? get savedAmount {
    final origText = effectiveOriginalAmount;
    final currText = priceAmount;
    if (origText == null || currText == null) return null;
    final diff =
        (double.tryParse(origText) ?? 0) - (double.tryParse(currText) ?? 0);
    return diff > 0.001 ? diff.toStringAsFixed(2) : null;
  }

  int? get savedPoints {
    final orig = effectiveOriginalPoints;
    final curr = pricePoints;
    if (orig == null || curr == null || orig <= curr) return null;
    return orig - curr;
  }
}

class StorefrontProduct {
  StorefrontProduct({
    required this.id,
    required this.title,
    this.categoryId,
    this.subtitle = '',
    this.descriptionHtml = '',
    this.coverUrl = '',
    this.videoUrl = '',
    Iterable<String> imageUrls = const [],
    Iterable<ProductAttribute> attributes = const [],
    this.listedAt = '',
    this.merchantId = 0,
    this.merchantName = '',
    this.merchantAvatarUrl = '',
    this.minPriceAmount,
    this.minPricePoints,
    this.originalAmount,
    this.originalPoints,
    this.skuCount = 0,
    this.soldOut = false,
    this.isFavorited = false,
    this.discount,
    Iterable<ProductSku> skus = const [],
  }) : imageUrls = List.unmodifiable(imageUrls),
       attributes = List.unmodifiable(attributes),
       skus = List.unmodifiable(skus);

  final int id;
  final int? categoryId;
  final String title;
  final String subtitle;
  final String descriptionHtml;
  final String coverUrl;
  final String videoUrl;
  final List<String> imageUrls;
  final List<ProductAttribute> attributes;
  final String listedAt;
  final int merchantId;
  final String merchantName;
  final String merchantAvatarUrl;
  final String? minPriceAmount;
  final int? minPricePoints;
  final String? originalAmount;
  final int? originalPoints;
  final int skuCount;
  final bool soldOut;
  final bool isFavorited;
  final ProductDiscount? discount;
  final List<ProductSku> skus;

  String get priceLabel {
    final parts = <String>[
      if (minPriceAmount != null && minPriceAmount!.isNotEmpty)
        '¥$minPriceAmount',
      if (minPricePoints != null) '$minPricePoints 积分',
    ];
    return parts.isEmpty ? '暂无报价' : parts.join(' / ');
  }

  StorefrontProduct copyWith({bool? isFavorited}) => StorefrontProduct(
    id: id,
    title: title,
    categoryId: categoryId,
    subtitle: subtitle,
    descriptionHtml: descriptionHtml,
    coverUrl: coverUrl,
    videoUrl: videoUrl,
    imageUrls: imageUrls,
    attributes: attributes,
    listedAt: listedAt,
    merchantId: merchantId,
    merchantName: merchantName,
    merchantAvatarUrl: merchantAvatarUrl,
    minPriceAmount: minPriceAmount,
    minPricePoints: minPricePoints,
    originalAmount: originalAmount,
    originalPoints: originalPoints,
    skuCount: skuCount,
    soldOut: soldOut,
    isFavorited: isFavorited ?? this.isFavorited,
    discount: discount,
    skus: skus,
  );
}

class CartItem {
  const CartItem({
    required this.itemId,
    required this.skuId,
    this.productId,
    this.productTitle = '',
    this.coverUrl = '',
    this.skuName = '',
    this.priceAmount,
    this.pricePoints,
    this.quantity = 1,
    this.maxQuantity = 99,
    this.merchantId,
    this.merchantName = '',
    this.available = true,
    this.unavailableReason = '',
  });

  final int itemId;
  final int skuId;
  final int? productId;
  final String productTitle;
  final String coverUrl;
  final String skuName;
  final String? priceAmount;
  final int? pricePoints;
  final int quantity;
  final int maxQuantity;
  final int? merchantId;
  final String merchantName;
  final bool available;
  final String unavailableReason;
}

class ShippingAddress {
  const ShippingAddress({
    required this.id,
    required this.receiverName,
    required this.receiverPhone,
    required this.province,
    required this.city,
    this.district = '',
    required this.detail,
    this.postalCode = '',
    this.defaultAddress = false,
  });

  final int id;
  final String receiverName;
  final String receiverPhone;
  final String province;
  final String city;
  final String district;
  final String detail;
  final String postalCode;
  final bool defaultAddress;

  String get fullAddress => '$province$city$district$detail';
}

class ShippingAddressDraft {
  const ShippingAddressDraft({
    required this.receiverName,
    required this.receiverPhone,
    required this.province,
    required this.city,
    this.district = '',
    required this.detail,
    this.postalCode = '',
    this.makeDefault = false,
  });

  final String receiverName;
  final String receiverPhone;
  final String province;
  final String city;
  final String district;
  final String detail;
  final String postalCode;
  final bool makeDefault;
}

class OrderQuote {
  const OrderQuote({
    required this.merchantId,
    required this.cashPayable,
    required this.pointsPayable,
    this.goodsAmount = '0.00',
    this.goodsPoints = 0,
    this.discountAmount = '0.00',
    this.shippingAmount = '0.00',
    this.shippingPoints = 0,
    this.totalAmount = '0.00',
    this.totalPoints = 0,
  });

  final int merchantId;
  final bool cashPayable;
  final bool pointsPayable;
  final String goodsAmount;
  final int goodsPoints;
  final String discountAmount;
  final String shippingAmount;
  final int shippingPoints;
  final String totalAmount;
  final int totalPoints;
}

enum OrderStatus {
  pendingPayment('待付款'),
  paid('待发货'),
  shipped('已发货'),
  fulfilled('已完成'),
  cancelled('已取消'),
  refunded('已退款'),
  unknown('未知状态');

  const OrderStatus(this.label);
  final String label;
}

class CheckoutReceipt {
  const CheckoutReceipt({
    required this.id,
    required this.orderNo,
    required this.merchantId,
    required this.status,
    this.totalAmount = '0.00',
    this.totalPoints = 0,
    this.cashPayable = false,
    this.pointsPayable = false,
  });

  final int id;
  final String orderNo;
  final int merchantId;
  final OrderStatus status;
  final String totalAmount;
  final int totalPoints;
  final bool cashPayable;
  final bool pointsPayable;
}

class ShopOrderLine {
  const ShopOrderLine({
    required this.id,
    this.productId,
    this.skuId,
    required this.productTitle,
    required this.skuName,
    this.imageUrl = '',
    this.unitPriceAmount,
    this.unitPricePoints,
    this.quantity = 1,
    this.lineTotalAmount = '0.00',
    this.lineTotalPoints = 0,
  });

  final int id;
  final int? productId;
  final int? skuId;
  final String productTitle;
  final String skuName;
  final String imageUrl;
  final String? unitPriceAmount;
  final int? unitPricePoints;
  final int quantity;
  final String lineTotalAmount;
  final int lineTotalPoints;
}

class ShopOrderShipment {
  const ShopOrderShipment({
    required this.receiverName,
    required this.receiverPhone,
    required this.province,
    required this.city,
    this.district = '',
    required this.detail,
    this.carrier = '',
    this.trackingNo = '',
    this.shippedAt = '',
  });

  final String receiverName;
  final String receiverPhone;
  final String province;
  final String city;
  final String district;
  final String detail;
  final String carrier;
  final String trackingNo;
  final String shippedAt;

  String get fullAddress => '$province$city$district$detail';
}

class ShopOrder {
  ShopOrder({
    required this.id,
    required this.orderNo,
    required this.merchantId,
    this.merchantName = '',
    required this.status,
    this.paymentMethod = '',
    this.totalAmount = '0.00',
    this.totalPoints = 0,
    this.shippingAmount = '0.00',
    this.shippingPoints = 0,
    this.discountAmount = '0.00',
    this.createdAt = '',
    this.paidAt = '',
    this.cancelReason = '',
    this.shipment,
    Iterable<ShopOrderLine> lines = const [],
  }) : lines = List.unmodifiable(lines);

  final int id;
  final String orderNo;
  final int merchantId;
  final String merchantName;
  final OrderStatus status;
  final String paymentMethod;
  final String totalAmount;
  final int totalPoints;
  final String shippingAmount;
  final int shippingPoints;
  final String discountAmount;
  final String createdAt;
  final String paidAt;
  final String cancelReason;
  final ShopOrderShipment? shipment;
  final List<ShopOrderLine> lines;

  bool get canPay => status == OrderStatus.pendingPayment;
  bool get canCancel => status == OrderStatus.pendingPayment;
  bool get canConfirmReceipt => status == OrderStatus.shipped;
  bool get isPointsPayable =>
      lines.isNotEmpty && lines.every((l) => l.unitPricePoints != null);
  bool get isCashPayable =>
      lines.isNotEmpty && lines.every((l) => l.unitPriceAmount != null);
}

enum OnlinePaymentChannel {
  alipay('支付宝'),
  wechat('微信支付');

  const OnlinePaymentChannel(this.label);
  final String label;
}

class CashOrderPayment {
  const CashOrderPayment({required this.order, this.launchUrl});

  final ShopOrder order;
  final String? launchUrl;
}

enum WalletRechargeStatus {
  pending('待支付'),
  paid('已到账'),
  refunded('已退款'),
  closed('已关闭'),
  unknown('未知状态');

  const WalletRechargeStatus(this.label);
  final String label;

  bool get isPaid => this == WalletRechargeStatus.paid;
  bool get isTerminal =>
      this == WalletRechargeStatus.paid ||
      this == WalletRechargeStatus.refunded ||
      this == WalletRechargeStatus.closed;
}

class WalletRechargeInitiation {
  const WalletRechargeInitiation({
    required this.payNo,
    required this.amount,
    this.launchUrl,
  });

  final String payNo;
  final String amount;
  final String? launchUrl;
}

class WalletRechargeResult {
  const WalletRechargeResult({
    required this.payNo,
    required this.status,
    required this.amount,
    this.paidAt = '',
  });

  final String payNo;
  final WalletRechargeStatus status;
  final String amount;
  final String paidAt;
}
