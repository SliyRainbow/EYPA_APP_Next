import 'dart:typed_data';
import 'resource.dart';

enum WalletRecordType { points, balance }

enum WalletPaymentMethod {
  points('积分支付'),
  balance('余额支付');

  const WalletPaymentMethod(this.label);
  final String label;
}

enum PassRating {
  teen('全年龄会员'),
  adult('成人通行证');

  const PassRating(this.label);
  final String label;
}

enum PassChangeKind {
  grant('立即开通'),
  extend('续期'),
  upgrade('升级');

  const PassChangeKind(this.label);
  final String label;
}

class MyAccessPass {
  const MyAccessPass({
    required this.rating,
    this.name = '',
    this.grantedAt = '',
    this.expiresAt,
    this.active = false,
  });

  final PassRating rating;
  final String name;
  final String grantedAt;
  final String? expiresAt;
  final bool active;

  bool get isPermanent => expiresAt == null || expiresAt!.isEmpty;
}

class AccessPassPlan {
  const AccessPassPlan({
    required this.id,
    required this.name,
    required this.rating,
    this.description = '',
    this.durationDays,
    this.pricePoints,
    this.priceAmount,
    this.ageAttestationRequired = false,
    this.change,
    this.currentExpiresAt,
    this.resultingExpiresAt,
    this.shortensCurrent = false,
    this.unavailableReason,
  });

  final int id;
  final String name;
  final String description;
  final PassRating rating;
  final int? durationDays;
  final int? pricePoints;
  final String? priceAmount;
  final bool ageAttestationRequired;
  final PassChangeKind? change;
  final String? currentExpiresAt;
  final String? resultingExpiresAt;
  final bool shortensCurrent;
  final String? unavailableReason;

  bool get available => change != null && unavailableReason == null;
}

class AccessPassOverview {
  AccessPassOverview({this.pass, Iterable<AccessPassPlan> plans = const []})
    : plans = List.unmodifiable(plans);

  final MyAccessPass? pass;
  final List<AccessPassPlan> plans;
}

enum DecorationKind {
  avatarFrame('头像框'),
  userTitle('专属头衔');

  const DecorationKind(this.label);
  final String label;
}

class DecorationItem {
  const DecorationItem({
    required this.id,
    required this.kind,
    required this.name,
    this.description = '',
    this.imageUrl = '',
    this.titleText = '',
    this.colorHex = '',
    this.pricePoints,
    this.priceAmount,
    this.durationDays,
  });

  final int id;
  final DecorationKind kind;
  final String name;
  final String description;
  final String imageUrl;
  final String titleText;
  final String colorHex;
  final int? pricePoints;
  final String? priceAmount;
  final int? durationDays;
}

class WardrobeItem {
  const WardrobeItem({
    required this.item,
    this.acquiredAt = '',
    this.expiresAt,
    this.active = true,
    this.equipped = false,
  });

  final DecorationItem item;
  final String acquiredAt;
  final String? expiresAt;
  final bool active;
  final bool equipped;

  bool get isPermanent => expiresAt == null || expiresAt!.isEmpty;
}

class EquippedAppearance {
  const EquippedAppearance({
    this.avatarFrameUrl = '',
    this.titleText = '',
    this.titleColor = '',
  });

  final String avatarFrameUrl;
  final String titleText;
  final String titleColor;
}

class WalletPurchaseReceipt {
  const WalletPurchaseReceipt({
    required this.purchaseNo,
    required this.itemOrPlanId,
    required this.paymentMethod,
    this.paidPoints,
    this.paidAmount,
    this.expiresAt,
  });

  final String purchaseNo;
  final int itemOrPlanId;
  final WalletPaymentMethod paymentMethod;
  final int? paidPoints;
  final String? paidAmount;
  final String? expiresAt;
}

class WalletRecord {
  const WalletRecord({
    required this.id,
    required this.type,
    required this.amountText,
    required this.isPositive,
    required this.description,
    required this.createdAt,
    this.isPending = false,
    this.subtitle = '',
  });

  final String id;
  final WalletRecordType type;
  final String amountText;
  final bool isPositive;
  final bool isPending;
  final String description;
  final String subtitle;
  final String createdAt;
}

enum ProfileImageSlot { avatar, banner }

class UploadableImage {
  const UploadableImage({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

class GrowthTask {
  const GrowthTask({
    required this.name,
    required this.description,
    required this.rewardExp,
    required this.rewardPoints,
    required this.doneCount,
    required this.totalCount,
    required this.finished,
  });

  final String name;
  final String description;
  final int rewardExp;
  final int rewardPoints;
  final int doneCount;
  final int totalCount;
  final bool finished;
}

class SignInCalendar {
  SignInCalendar({
    required this.year,
    required this.month,
    required this.daysInMonth,
    required this.todayDay,
    required this.signedToday,
    required this.continueDays,
    required this.nextRewardPoints,
    required this.nextRewardExp,
    this.firstDayOfWeekMonday = 1,
    Iterable<int> signedDays = const [],
  }) : signedDays = List.unmodifiable(signedDays);

  final int year;
  final int month;
  final int daysInMonth;
  final int todayDay;
  final int firstDayOfWeekMonday;
  final bool signedToday;
  final int continueDays;
  final int nextRewardPoints;
  final int nextRewardExp;
  final List<int> signedDays;
}

class SignInReward {
  const SignInReward({
    required this.signInDate,
    required this.cycleDay,
    required this.rewardPoints,
    required this.rewardExp,
    required this.continueDays,
  });

  final String signInDate;
  final int cycleDay;
  final int rewardPoints;
  final int rewardExp;
  final int continueDays;
}

class UserGrowthSummary {
  UserGrowthSummary({
    required this.currentLevel,
    required this.currentExp,
    required this.nextLevelExp,
    required this.expToNextLevel,
    required this.calendar,
    Iterable<GrowthTask> dailyTasks = const [],
    Iterable<GrowthTask> onceTasks = const [],
  }) : dailyTasks = List.unmodifiable(dailyTasks),
       onceTasks = List.unmodifiable(onceTasks);

  final int currentLevel;
  final int currentExp;
  final int nextLevelExp;
  final int expToNextLevel;
  final SignInCalendar calendar;
  final List<GrowthTask> dailyTasks;
  final List<GrowthTask> onceTasks;
}

class ViewHistoryItem {
  const ViewHistoryItem({required this.viewedAt, required this.resource});

  final String viewedAt;
  final Resource resource;
}

class DocCategory {
  const DocCategory({
    required this.id,
    required this.slug,
    required this.title,
    this.description = '',
  });

  final int id;
  final String slug;
  final String title;
  final String description;
}

class DocSummary {
  const DocSummary({
    required this.id,
    required this.categoryId,
    required this.categoryTitle,
    required this.slug,
    required this.title,
    this.summary = '',
    this.updatedAt = '',
  });

  final int id;
  final int categoryId;
  final String categoryTitle;
  final String slug;
  final String title;
  final String summary;
  final String updatedAt;
}

class DocDetail {
  const DocDetail({
    required this.id,
    required this.categoryTitle,
    required this.slug,
    required this.title,
    required this.bodyHtml,
    this.summary = '',
    this.updatedAt = '',
  });

  final int id;
  final String categoryTitle;
  final String slug;
  final String title;
  final String summary;
  final String bodyHtml;
  final String updatedAt;
}
