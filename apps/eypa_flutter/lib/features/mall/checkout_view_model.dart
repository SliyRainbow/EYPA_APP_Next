import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/purchase_rejected.dart';
import '../../domain/repositories/commerce_repository.dart';

class CheckoutDisplayLine {
  const CheckoutDisplayLine({
    required this.skuId,
    required this.productTitle,
    this.skuName = '',
    this.coverImageUrl = '',
    required this.quantity,
    this.unitPriceAmount,
    this.unitPricePoints,
  });

  final int skuId;
  final String productTitle;
  final String skuName;
  final String coverImageUrl;
  final int quantity;
  final String? unitPriceAmount;
  final int? unitPricePoints;
}

class CheckoutMerchantGroup {
  const CheckoutMerchantGroup({
    required this.quote,
    required this.merchantName,
    required this.lines,
    this.freeShippingNotice,
  });

  final OrderQuote quote;
  final String merchantName;
  final List<CheckoutDisplayLine> lines;
  final String? freeShippingNotice;
}

class CheckoutGrandTotal {
  const CheckoutGrandTotal({
    this.amount,
    this.points = 0,
    required this.cashPayable,
    required this.pointsPayable,
  });

  final String? amount;
  final int points;
  final bool cashPayable;
  final bool pointsPayable;

  String get formatted => formatDualCurrency(
    amount: amount,
    points: points,
    cashPayable: cashPayable,
    pointsPayable: pointsPayable,
  );
}

class CheckoutViewModel extends SessionViewModel {
  CheckoutViewModel(
    this.repository,
    super.session, {
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    List<CheckoutItemDisplay>? displayItems,
  }) : items = items == null ? null : List.unmodifiable(items),
       cartItemIds = cartItemIds == null
           ? null
           : List.unmodifiable(cartItemIds),
       displayItems = displayItems == null
           ? const []
           : List.unmodifiable(displayItems) {
    if (isLoggedIn) {
      unawaited(load());
    } else {
      onIdentityChanged();
    }
  }
  final CommerceRepository repository;
  final List<({int skuId, int quantity})>? items;
  final List<int>? cartItemIds;
  final List<CheckoutItemDisplay> displayItems;
  List<OrderQuote> quotes = const [];
  List<ShippingAddress> addresses = const [];
  int? selectedAddressId;
  bool loading = false, submitting = false, invalid = false, uncertain = false;
  String? error;
  bool completed = false;
  bool get editable =>
      !disposed &&
      !invalid &&
      isLoggedIn &&
      !submitting &&
      !completed &&
      !uncertain &&
      !loading;

  List<OrderQuote>? _cachedMerchantGroupsQuotes;
  List<CheckoutMerchantGroup> _cachedMerchantGroups = const [];
  List<OrderQuote>? _cachedGrandTotalQuotes;
  CheckoutGrandTotal _cachedCombinedGrandTotal = const CheckoutGrandTotal(
    cashPayable: false,
    pointsPayable: false,
  );

  /// Groups propagated display metadata by `merchantId` and overlays
  /// authoritative `OrderQuote.lines` unit prices and quantities by `skuId`.
  /// Falls back cleanly to SKU quantity rows when metadata is absent.
  List<CheckoutMerchantGroup> get merchantGroups {
    if (!identical(_cachedMerchantGroupsQuotes, quotes)) {
      _cachedMerchantGroups = _computeMerchantGroups();
      _cachedMerchantGroupsQuotes = quotes;
    }
    return _cachedMerchantGroups;
  }

  List<CheckoutMerchantGroup> _computeMerchantGroups() {
    if (quotes.isEmpty) return const [];
    final byMerchant = <int, List<CheckoutItemDisplay>>{};
    final bySku = <int, CheckoutItemDisplay>{};
    for (final item in displayItems) {
      byMerchant.putIfAbsent(item.merchantId, () => []).add(item);
      bySku.putIfAbsent(item.skuId, () => item);
    }
    return List<CheckoutMerchantGroup>.unmodifiable([
      for (final quote in quotes) _buildMerchantGroup(quote, byMerchant, bySku),
    ]);
  }

  CheckoutMerchantGroup _buildMerchantGroup(
    OrderQuote quote,
    Map<int, List<CheckoutItemDisplay>> byMerchant,
    Map<int, CheckoutItemDisplay> bySku,
  ) {
    final merchantMeta = byMerchant[quote.merchantId] ?? const [];
    final metaBySku = <int, CheckoutItemDisplay>{
      for (final m in merchantMeta) m.skuId: m,
    };

    String resolvedMerchantName = '';
    for (final m in merchantMeta) {
      if (m.merchantName.trim().isNotEmpty) {
        resolvedMerchantName = m.merchantName.trim();
        break;
      }
    }

    final lines = <CheckoutDisplayLine>[];
    if (quote.lines.isNotEmpty) {
      for (final qLine in quote.lines) {
        final meta = metaBySku[qLine.skuId] ?? bySku[qLine.skuId];
        if (resolvedMerchantName.isEmpty &&
            meta != null &&
            meta.merchantName.trim().isNotEmpty) {
          resolvedMerchantName = meta.merchantName.trim();
        }
        lines.add(
          CheckoutDisplayLine(
            skuId: qLine.skuId,
            productTitle: meta != null && meta.productTitle.trim().isNotEmpty
                ? meta.productTitle.trim()
                : '商品规格 #${qLine.skuId}',
            skuName: meta?.skuName.trim() ?? '',
            coverImageUrl: meta?.coverImageUrl.trim() ?? '',
            quantity: qLine.quantity,
            unitPriceAmount: qLine.unitPriceAmount,
            unitPricePoints: qLine.unitPricePoints,
          ),
        );
      }
    } else if (merchantMeta.isNotEmpty) {
      for (final meta in merchantMeta) {
        lines.add(
          CheckoutDisplayLine(
            skuId: meta.skuId,
            productTitle: meta.productTitle.trim().isNotEmpty
                ? meta.productTitle.trim()
                : '商品规格 #${meta.skuId}',
            skuName: meta.skuName.trim(),
            coverImageUrl: meta.coverImageUrl.trim(),
            quantity: meta.quantity,
            unitPriceAmount: meta.unitPriceAmount,
            unitPricePoints: meta.unitPricePoints,
          ),
        );
      }
    } else if (quotes.length == 1 && items != null && items!.isNotEmpty) {
      for (final req in items!) {
        final meta = bySku[req.skuId];
        if (resolvedMerchantName.isEmpty &&
            meta != null &&
            meta.merchantName.trim().isNotEmpty) {
          resolvedMerchantName = meta.merchantName.trim();
        }
        lines.add(
          CheckoutDisplayLine(
            skuId: req.skuId,
            productTitle: meta != null && meta.productTitle.trim().isNotEmpty
                ? meta.productTitle.trim()
                : '商品规格 #${req.skuId}',
            skuName: meta?.skuName.trim() ?? '',
            coverImageUrl: meta?.coverImageUrl.trim() ?? '',
            quantity: req.quantity,
            unitPriceAmount: meta?.unitPriceAmount,
            unitPricePoints: meta?.unitPricePoints,
          ),
        );
      }
    }

    return CheckoutMerchantGroup(
      quote: quote,
      merchantName: resolvedMerchantName.isNotEmpty
          ? resolvedMerchantName
          : '店铺 #${quote.merchantId}',
      lines: List.unmodifiable(lines),
      freeShippingNotice: freeShippingNoticeFor(quote),
    );
  }

  /// Combined payable grand total across all merchant quotes.
  CheckoutGrandTotal get combinedGrandTotal {
    if (!identical(_cachedGrandTotalQuotes, quotes)) {
      _cachedCombinedGrandTotal = _computeCombinedGrandTotal();
      _cachedGrandTotalQuotes = quotes;
    }
    return _cachedCombinedGrandTotal;
  }

  CheckoutGrandTotal _computeCombinedGrandTotal() {
    var cashCents = 0;
    var hasCash = false;
    var totalPoints = 0;
    var hasPoints = false;

    for (final quote in quotes) {
      final quoteCashCents = parseMoneyCents(quote.totalAmount) ?? 0;
      if (quote.cashPayable) {
        hasCash = true;
        cashCents += quoteCashCents;
      } else if (!quote.pointsPayable && quoteCashCents > 0) {
        hasCash = true;
        cashCents += quoteCashCents;
      }

      if (quote.pointsPayable) {
        hasPoints = true;
        totalPoints += quote.totalPoints;
      } else if (!quote.cashPayable && quote.totalPoints > 0) {
        hasPoints = true;
        totalPoints += quote.totalPoints;
      }
    }

    return CheckoutGrandTotal(
      amount: hasCash ? formatMoneyCents(cashCents) : null,
      points: hasPoints ? totalPoints : 0,
      cashPayable: hasCash,
      pointsPayable: hasPoints,
    );
  }

  /// Returns a free-shipping status or remaining-gap notice for [quote] when
  /// the merchant defines a cash or points free-shipping threshold.
  static String? freeShippingNoticeFor(OrderQuote quote) {
    final notices = <String>[];
    if (quote.cashPayable && quote.freeShippingOverAmount != null) {
      final thresholdCents = parseMoneyCents(quote.freeShippingOverAmount);
      if (thresholdCents != null && thresholdCents > 0) {
        final shippingCents = parseMoneyCents(quote.shippingAmount) ?? 0;
        if (shippingCents <= 0) {
          notices.add('已满 ¥${formatMoneyCents(thresholdCents)}，享包邮');
        } else {
          final goodsCents = parseMoneyCents(quote.goodsAmount) ?? 0;
          final discountCents = parseMoneyCents(quote.discountAmount) ?? 0;
          final paidGoods = goodsCents - discountCents;
          final gap = thresholdCents - paidGoods;
          if (gap > 0) {
            notices.add(
              '满 ¥${formatMoneyCents(thresholdCents)} 包邮，还差 ¥${formatMoneyCents(gap)}',
            );
          } else {
            notices.add('满 ¥${formatMoneyCents(thresholdCents)} 包邮');
          }
        }
      }
    }
    if (quote.pointsPayable &&
        quote.freeShippingOverPoints != null &&
        quote.freeShippingOverPoints! > 0) {
      final thresholdPoints = quote.freeShippingOverPoints!;
      if (quote.shippingPoints <= 0) {
        notices.add('已满 $thresholdPoints 积分，享包邮');
      } else {
        final gap = thresholdPoints - quote.goodsPoints;
        if (gap > 0) {
          notices.add('满 $thresholdPoints 积分包邮，还差 $gap 积分');
        } else {
          notices.add('满 $thresholdPoints 积分包邮');
        }
      }
    }
    return notices.isEmpty ? null : notices.join(' · ');
  }

  @override
  void onIdentityChanged() {
    // Never transfer the old buyer's cart IDs or confirmation to a new session.
    invalid = true;
    quotes = const [];
    addresses = const [];
    selectedAddressId = null;
    loading = submitting = uncertain = false;
    error = '登录状态已改变，请返回后重新结算';
  }

  Future<void> load() async {
    if (!editable) return;
    final token = revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final (offers, locations) = await (
        repository.quoteOrders(items: items, cartItemIds: cartItemIds),
        repository.addresses(),
      ).wait;
      if (token != revision) return;
      quotes = List.unmodifiable(offers);
      addresses = List.unmodifiable(locations);
      selectedAddressId =
          (addresses.where((a) => a.defaultAddress).firstOrNull ??
                  addresses.firstOrNull)
              ?.id;
      if (quotes.isEmpty) error = '暂无可结算的商品';
    } catch (e) {
      if (token == revision) {
        error = formatUserError(e, fallback: '加载结算信息失败，请稍后重试');
      }
    } finally {
      if (token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void selectAddress(int id) {
    if (!editable || !addresses.any((a) => a.id == id)) return;
    selectedAddressId = id;
    error = null;
    notifyListeners();
  }

  Future<ShippingAddress?> add(ShippingAddressDraft draft) async {
    if (!editable) return null;
    final token = revision;
    final saved = await repository.saveAddress(draft);
    if (token != revision || !editable) return null;
    addresses = [saved, ...addresses];
    selectAddress(saved.id);
    return saved;
  }

  Future<void> refreshAddresses() async {
    if (!editable) return;
    final token = revision;
    try {
      final locations = await repository.addresses();
      if (token != revision || !editable) return;
      addresses = List.unmodifiable(locations);
      final currentId = selectedAddressId;
      if (currentId == null || !addresses.any((a) => a.id == currentId)) {
        selectedAddressId =
            (addresses.where((a) => a.defaultAddress).firstOrNull ??
                    addresses.firstOrNull)
                ?.id;
      }
      notifyListeners();
    } catch (_) {
      /* Preserve existing checkout state if address refresh fails transiently. */
    }
  }

  Future<List<CheckoutReceipt>?> submit() async {
    if (disposed ||
        invalid ||
        !isLoggedIn ||
        submitting ||
        completed ||
        loading ||
        quotes.isEmpty) {
      return null;
    }
    if (selectedAddressId == null) {
      error = '请先添加并选择收货地址';
      notifyListeners();
      return null;
    }
    final token = revision;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final results = await repository.checkout(
        items: items,
        cartItemIds: cartItemIds,
        addressId: selectedAddressId,
        quotes: quotes,
      );
      if (token != revision) return null;
      if (results.isEmpty) {
        uncertain = true;
        error = '未收到订单回执，请先核对我的订单';
        return null;
      }
      completed = true;
      return List.unmodifiable(results);
    } on PurchaseRejected catch (e) {
      if (token == revision) {
        uncertain = false;
        quotes = const [];
        error = e.message;
      }
      return null;
    } catch (_) {
      if (token == revision) {
        uncertain = true;
        error = '订单结果尚未确认，请先查看我的订单。若没有找到订单，可按原信息重试。';
      }
      return null;
    } finally {
      if (token == revision) {
        submitting = false;
        notifyListeners();
      }
    }
  }
}
