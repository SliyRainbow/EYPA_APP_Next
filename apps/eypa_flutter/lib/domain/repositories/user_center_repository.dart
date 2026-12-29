import '../models/page_slice.dart';
import '../models/resource.dart';
import '../models/user_center.dart';

abstract interface class UserCenterRepository {
  Future<UserGrowthSummary> growthSummary();
  Future<SignInReward> signIn();
  Future<PageSlice<WalletRecord>> walletRecords(
    int page, {
    required WalletRecordType type,
  });
  Future<PageSlice<ViewHistoryItem>> history(
    int page, {
    ResourceKind? type,
    String? keyword,
  });
  Future<void> recordHistory(int articleId);
  Future<void> removeHistoryItem(int articleId);
  Future<void> clearHistory();
  Future<List<DocCategory>> documentCategories();
  Future<PageSlice<DocSummary>> documents(
    int page, {
    int? categoryId,
    String? keyword,
  });
  Future<DocDetail> documentDetail(String slug);
  Future<AccessPassOverview> passOverview();
  Future<WalletPurchaseReceipt> purchasePass({
    required int planId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
    required bool acceptShorterPass,
    required bool ageAttested,
  });
  Future<PageSlice<DecorationItem>> decorationShop(
    int page, {
    DecorationKind? kind,
  });
  Future<List<WardrobeItem>> myWardrobe();
  Future<WalletPurchaseReceipt> purchaseDecoration({
    required int itemId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
  });
  Future<EquippedAppearance> equipDecoration(int itemId);
  Future<EquippedAppearance> unequipDecoration(DecorationKind kind);
  void clear();
}
