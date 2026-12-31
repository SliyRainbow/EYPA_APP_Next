import '../models/commerce.dart';
import '../models/page_slice.dart';
import '../models/user_center.dart';

abstract interface class CommerceRepository {
  Future<List<ProductCategory>> categories();
  Future<StorefrontDiscovery> discovery();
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
  });
  Future<List<String>> searchSuggestions(String keyword);
  Future<StorefrontProduct> productDetail(int productId);
  Future<StorefrontShop?> getShop(String merchantId);
  Future<StorefrontShop?> shopProfile(int merchantId);
  Future<ShopOffers?> shopOffers(int merchantId);
  Future<ProductEvaluationSummary> evaluationSummary(int productId);
  Future<List<ProductEvaluationItem>> topEvaluations(int productId);
  Future<PageSlice<ProductEvaluationItem>> evaluations(
    int productId,
    int page, {
    ProductEvaluationFilter filter = ProductEvaluationFilter.all,
  });
  Future<ShopContactTarget?> shopContact(
    int merchantId, {
    int? productId,
    int? orderId,
  });
  Future<PageSlice<StorefrontProduct>> favoriteProducts(int page);
  Future<Set<int>> favoritedProductIds(List<int> productIds);
  Future<bool> setProductFavorite(int productId, bool active);
  Future<List<CartItem>> cart();
  Future<CartItem> addToCart({required int skuId, required int quantity});
  Future<CartItem> updateCartQuantity(int itemId, int quantity);
  Future<void> removeCartItems(List<int> itemIds);
  Future<List<ShippingAddress>> addresses();
  Future<ShippingAddress> saveAddress(
    ShippingAddressDraft draft, {
    int? addressId,
  });
  Future<ShippingAddress> markAddressDefault(int addressId);
  Future<void> deleteAddress(int addressId);
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  });
  Future<List<CheckoutReceipt>> checkout({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    int? addressId,
    required List<OrderQuote> quotes,
  });
  Future<PageSlice<ShopOrder>> orders(
    int page, {
    OrderStatus? status,
    String? keyword,
  });
  Future<ShopOrder> orderDetail(int orderId);
  Future<ShopOrder> payOrderWithWallet(int orderId, {required bool usePoints});
  Future<List<OnlinePaymentChannel>> paymentChannels();
  Future<CashOrderPayment> payOrderOnline(
    int orderId, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  });
  Future<ShopOrder> syncOrderPayment(int orderId);
  Future<PaymentGroupLaunchResult> payOrdersBatch(
    List<int> orderIds, {
    required OnlinePaymentChannel channel,
    String? returnTarget,
  });
  Future<PaymentGroupSyncResult> syncPaymentGroup(int groupId);
  Future<WalletRechargeInitiation> initiateWalletRecharge({
    required String amount,
    required OnlinePaymentChannel channel,
    String? returnTarget,
  });
  Future<WalletRechargeResult> syncWalletRecharge(String payNo);
  Future<ShopOrder> cancelOrder(int orderId);
  Future<ShopOrder> confirmReceipt(int orderId);
  Future<List<MyOrderEvaluation>> orderEvaluations(int orderId);
  Future<MyOrderEvaluation> submitOrderLineEvaluation(
    int orderId,
    int lineId, {
    required int score,
    required String content,
    List<String> imageUrls = const [],
    bool anonymous = false,
  });
  Future<String> uploadEvaluationImage(UploadableImage image);
  Future<PageSlice<AfterSaleClaim>> afterSales(int page);
  Future<List<AfterSaleClaim>> orderAfterSales(int orderId);
  Future<AfterSaleDetail> afterSaleDetail(int afterSaleId);
  Future<AfterSaleEvidence> uploadAfterSaleEvidence(UploadableImage image);
  Future<AfterSaleClaim> applyAfterSale({
    required int orderId,
    required AfterSaleType type,
    required String reason,
    List<int> evidenceAssetIds = const [],
  });
  Future<AfterSaleClaim> withdrawAfterSale(int afterSaleId);
  Future<AfterSaleClaim> shipAfterSaleReturn(
    int afterSaleId, {
    required String carrier,
    required String trackingNo,
  });
  Future<AfterSaleClaim> escalateAfterSale(
    int afterSaleId, {
    String? rebuttalNote,
    List<int> evidenceAssetIds = const [],
  });
  void clear();
}
