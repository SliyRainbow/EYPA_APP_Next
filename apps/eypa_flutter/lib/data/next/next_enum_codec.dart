import '../../domain/models/active_session.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/content_section.dart';
import '../../domain/models/moderation.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';

extension NextStorefrontSort on StorefrontSort {
  String get wireValue => switch (this) {
    StorefrontSort.latest => 'latest',
    StorefrontSort.salesDesc => 'sales_desc',
    StorefrontSort.ratingDesc => 'rating_desc',
    StorefrontSort.priceAsc => 'price_asc',
    StorefrontSort.priceDesc => 'price_desc',
  };
}

extension NextStorefrontCurrencyType on StorefrontCurrencyType {
  String get wireValue => switch (this) {
    StorefrontCurrencyType.cash => 'CASH',
    StorefrontCurrencyType.points => 'POINTS',
  };
}

extension NextOrderStatus on OrderStatus {
  String get wireValue => switch (this) {
    OrderStatus.pendingPayment => 'PENDING_PAYMENT',
    OrderStatus.paid => 'PAID',
    OrderStatus.shipped => 'SHIPPED',
    OrderStatus.fulfilled => 'FULFILLED',
    OrderStatus.cancelled => 'CANCELLED',
    OrderStatus.refunded => 'REFUNDED',
    OrderStatus.unknown => throw ArgumentError('无法按未知状态查询'),
  };
}

OrderStatus decodeOrderStatus(String raw) => switch (raw.toUpperCase()) {
  'PAID' => OrderStatus.paid,
  'SHIPPED' => OrderStatus.shipped,
  'FULFILLED' => OrderStatus.fulfilled,
  'CANCELLED' => OrderStatus.cancelled,
  'REFUNDED' => OrderStatus.refunded,
  'PENDING_PAYMENT' => OrderStatus.pendingPayment,
  _ => OrderStatus.unknown,
};

extension NextAfterSaleType on AfterSaleType {
  String get wireValue => switch (this) {
    AfterSaleType.refundOnly => 'REFUND_ONLY',
    AfterSaleType.returnAndRefund => 'RETURN_AND_REFUND',
  };
}

AfterSaleType decodeAfterSaleType(String raw) => switch (raw.toUpperCase()) {
  'RETURN_AND_REFUND' => AfterSaleType.returnAndRefund,
  _ => AfterSaleType.refundOnly,
};

AfterSaleStatus decodeAfterSaleStatus(String raw) =>
    switch (raw.toUpperCase()) {
      'REQUESTED' => AfterSaleStatus.requested,
      'REJECTED' => AfterSaleStatus.rejected,
      'ESCALATED' => AfterSaleStatus.escalated,
      'AWAITING_RETURN' => AfterSaleStatus.awaitingReturn,
      'RETURN_SHIPPED' => AfterSaleStatus.returnShipped,
      'REFUNDING' => AfterSaleStatus.refunding,
      'REFUNDED' => AfterSaleStatus.refunded,
      'WITHDRAWN' => AfterSaleStatus.withdrawn,
      'CLOSED' => AfterSaleStatus.closed,
      _ => AfterSaleStatus.unknown,
    };

AfterSaleActor decodeAfterSaleActor(String raw) => switch (raw.toUpperCase()) {
  'BUYER' => AfterSaleActor.buyer,
  'MERCHANT' => AfterSaleActor.merchant,
  'ADMIN' => AfterSaleActor.admin,
  'SYSTEM' => AfterSaleActor.system,
  _ => AfterSaleActor.unknown,
};

AfterSaleRefundStatus decodeAfterSaleRefundStatus(String raw) =>
    switch (raw.trim().toUpperCase()) {
      'PROCESSING' => AfterSaleRefundStatus.processing,
      'SUCCEEDED' => AfterSaleRefundStatus.succeeded,
      'FAILED' => AfterSaleRefundStatus.failed,
      'UNKNOWN' => AfterSaleRefundStatus.pendingConfirmation,
      _ => AfterSaleRefundStatus.unknown,
    };

extension NextOnlinePaymentChannel on OnlinePaymentChannel {
  String get wireValue => switch (this) {
    OnlinePaymentChannel.alipay => 'ALIPAY',
    OnlinePaymentChannel.wechat => 'WECHAT',
  };
}

OnlinePaymentChannel? decodeOnlinePaymentChannel(String raw) =>
    switch (raw.trim().toUpperCase()) {
      'ALIPAY' => OnlinePaymentChannel.alipay,
      'WECHAT' => OnlinePaymentChannel.wechat,
      _ => null,
    };

WalletRechargeStatus decodeWalletRechargeStatus(String raw) =>
    switch (raw.trim().toUpperCase()) {
      'CREATED' => WalletRechargeStatus.pending,
      'PAID' => WalletRechargeStatus.paid,
      'REFUNDED' => WalletRechargeStatus.refunded,
      'CLOSED' => WalletRechargeStatus.closed,
      _ => WalletRechargeStatus.unknown,
    };

PaymentGroupStatus decodePaymentGroupStatus(String raw) =>
    switch (raw.trim().toUpperCase()) {
      'CREATED' => PaymentGroupStatus.created,
      'PAID' => PaymentGroupStatus.paid,
      'CANCELLED' => PaymentGroupStatus.cancelled,
      'UNAPPLIED' => PaymentGroupStatus.unapplied,
      _ => PaymentGroupStatus.unknown,
    };

extension NextCommunitySort on CommunitySort {
  String get wireValue => switch (this) {
    CommunitySort.latestReply => 'latest-reply',
    CommunitySort.newest => 'newest',
    CommunitySort.hot => 'hot',
    CommunitySort.score => 'score',
  };
}

extension NextForumPollKind on ForumPollKind {
  String get wireValue => switch (this) {
    ForumPollKind.single => 'SINGLE',
    ForumPollKind.multiple => 'MULTIPLE',
    ForumPollKind.pk => 'PK',
  };
}

ForumPollKind decodeForumPollKind(String raw) => switch (raw.toUpperCase()) {
  'MULTIPLE' => ForumPollKind.multiple,
  'PK' => ForumPollKind.pk,
  _ => ForumPollKind.single,
};

extension NextCollectionVisibility on CollectionVisibility {
  String get wireValue => switch (this) {
    CollectionVisibility.publicCollection => 'PUBLIC',
    CollectionVisibility.privateCollection => 'PRIVATE',
  };
}

CollectionVisibility decodeCollectionVisibility(String raw) =>
    raw.toUpperCase() == 'PRIVATE'
    ? CollectionVisibility.privateCollection
    : CollectionVisibility.publicCollection;

extension NextWalletPaymentMethod on WalletPaymentMethod {
  String get wireValue => switch (this) {
    WalletPaymentMethod.points => 'POINTS',
    WalletPaymentMethod.balance => 'BALANCE',
  };
}

PassRating decodePassRating(String raw) =>
    raw.toUpperCase() == 'ADULT' ? PassRating.adult : PassRating.teen;

PassChangeKind? decodePassChangeKind(String? raw) =>
    switch ((raw ?? '').toUpperCase()) {
      'GRANT' => PassChangeKind.grant,
      'EXTEND' => PassChangeKind.extend,
      'UPGRADE' => PassChangeKind.upgrade,
      _ => null,
    };

extension NextDecorationKind on DecorationKind {
  String get wireValue => switch (this) {
    DecorationKind.avatarFrame => 'AVATAR_FRAME',
    DecorationKind.userTitle => 'USER_TITLE',
  };
}

DecorationKind decodeDecorationKind(String raw) =>
    raw.toUpperCase() == 'USER_TITLE'
    ? DecorationKind.userTitle
    : DecorationKind.avatarFrame;

extension NextReportTargetKind on ReportTargetKind {
  String get wireValue => switch (this) {
    ReportTargetKind.user => 'USER',
    ReportTargetKind.article => 'ARTICLE',
    ReportTargetKind.topic => 'TOPIC',
    ReportTargetKind.reply => 'REPLY',
    ReportTargetKind.comment => 'COMMENT',
  };
}

extension NextDirectMessagePolicy on DirectMessagePolicy {
  String get wireValue => switch (this) {
    DirectMessagePolicy.all => 'ALL',
    DirectMessagePolicy.followingOnly => 'FOLLOWING_ONLY',
    DirectMessagePolicy.mutualFollow => 'MUTUAL_FOLLOW',
    DirectMessagePolicy.none => 'NONE',
  };
}

DirectMessagePolicy decodeDirectMessagePolicy(String raw) =>
    switch (raw.toUpperCase()) {
      'FOLLOWING_ONLY' => DirectMessagePolicy.followingOnly,
      'MUTUAL_FOLLOW' => DirectMessagePolicy.mutualFollow,
      'NONE' => DirectMessagePolicy.none,
      _ => DirectMessagePolicy.all,
    };

extension NextProfileVisibilityLevel on ProfileVisibilityLevel {
  String get wireValue => switch (this) {
    ProfileVisibilityLevel.publicProfile => 'PUBLIC',
    ProfileVisibilityLevel.friends => 'FRIENDS',
    ProfileVisibilityLevel.privateProfile => 'PRIVATE',
  };
}

ProfileVisibilityLevel decodeProfileVisibilityLevel(String raw) =>
    switch (raw.toUpperCase()) {
      'FRIENDS' => ProfileVisibilityLevel.friends,
      'PRIVATE' => ProfileVisibilityLevel.privateProfile,
      _ => ProfileVisibilityLevel.publicProfile,
    };

SessionChannel decodeSessionChannel(String raw) => switch (raw.toUpperCase()) {
  'WEB' => SessionChannel.web,
  'NATIVE' => SessionChannel.native,
  _ => SessionChannel.unknown,
};

extension NextSearchSort on SearchSort {
  String get wireValue => switch (this) {
    SearchSort.relevance => 'RELEVANCE',
    SearchSort.newest => 'NEWEST',
    SearchSort.popular => 'POPULAR',
  };
}

extension NextSearchPublishedWithin on SearchPublishedWithin {
  String get wireValue => switch (this) {
    SearchPublishedWithin.all => 'ALL',
    SearchPublishedWithin.day => 'DAY',
    SearchPublishedWithin.week => 'WEEK',
    SearchPublishedWithin.month => 'MONTH',
    SearchPublishedWithin.year => 'YEAR',
  };
}

extension NextModerationReportStatus on ModerationReportStatus {
  String get wireValue => switch (this) {
    ModerationReportStatus.open => 'OPEN',
    ModerationReportStatus.resolved => 'RESOLVED',
    ModerationReportStatus.dismissed => 'DISMISSED',
    ModerationReportStatus.unknown => throw ArgumentError('无法按未知举报状态查询'),
  };
}

ModerationReportStatus decodeModerationReportStatus(String raw) =>
    switch (raw.trim().toUpperCase()) {
      'OPEN' => ModerationReportStatus.open,
      'RESOLVED' => ModerationReportStatus.resolved,
      'DISMISSED' => ModerationReportStatus.dismissed,
      _ => ModerationReportStatus.unknown,
    };

SanctionAppealStatus decodeSanctionAppealStatus(String raw) =>
    switch (raw.trim().toUpperCase()) {
      'PENDING' => SanctionAppealStatus.pending,
      'APPROVED' => SanctionAppealStatus.approved,
      'REJECTED' => SanctionAppealStatus.rejected,
      _ => SanctionAppealStatus.unknown,
    };
