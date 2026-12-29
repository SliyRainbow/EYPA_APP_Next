enum ModerationReportStatus {
  open('待处理'),
  resolved('已受理'),
  dismissed('已驳回'),
  unknown('未知状态');

  const ModerationReportStatus(this.label);
  final String label;
}

enum SanctionAppealStatus {
  pending('审核中'),
  approved('申诉通过'),
  rejected('申诉驳回'),
  unknown('未知状态');

  const SanctionAppealStatus(this.label);
  final String label;
}

class SanctionAppealSummary {
  const SanctionAppealSummary({
    required this.id,
    required this.status,
    required this.reason,
    this.reviewNote = '',
    this.createdAt = '',
    this.reviewedAt = '',
  });

  final String id;
  final SanctionAppealStatus status;
  final String reason;
  final String reviewNote;
  final String createdAt;
  final String reviewedAt;
}

class MyModerationReport {
  const MyModerationReport({
    required this.id,
    required this.targetType,
    required this.targetId,
    this.targetExcerpt = '',
    this.targetLink = '',
    this.targetMissing = false,
    required this.reason,
    this.detail = '',
    required this.status,
    this.handleNote = '',
    this.createdAt = '',
    this.handledAt = '',
  });

  final String id;
  final String targetType;
  final String targetId;
  final String targetExcerpt;
  final String targetLink;
  final bool targetMissing;
  final String reason;
  final String detail;
  final ModerationReportStatus status;
  final String handleNote;
  final String createdAt;
  final String handledAt;

  String get targetTypeLabel => switch (targetType.toUpperCase()) {
    'USER' => '用户',
    'ARTICLE' => '作品',
    'TOPIC' => '帖子',
    'REPLY' => '回复',
    'COMMENT' => '评论',
    _ => targetType.isEmpty ? '内容' : targetType,
  };

  String get reasonLabel => switch (reason.toUpperCase()) {
    'SPAM' => '垃圾广告',
    'ABUSE' => '骚扰辱骂',
    'ILLEGAL' => '违规内容',
    'PORN' => '色情内容',
    'OTHER' => '其他',
    _ => reason.isEmpty ? '其他' : reason,
  };
}

class MySanction {
  const MySanction({
    required this.id,
    required this.type,
    this.reason = '',
    this.startsAt = '',
    this.expiresAt = '',
    this.revokedAt = '',
    this.active = false,
    this.latestAppealStatus,
    this.latestAppeal,
  });

  final String id;
  final String type;
  final String reason;
  final String startsAt;
  final String expiresAt;
  final String revokedAt;
  final bool active;
  final SanctionAppealStatus? latestAppealStatus;
  final SanctionAppealSummary? latestAppeal;

  bool get isPermanent => expiresAt.isEmpty;
  bool get isRevoked => revokedAt.isNotEmpty;

  SanctionAppealStatus? get effectiveAppealStatus =>
      latestAppeal?.status ?? latestAppealStatus;

  bool get hasPendingAppeal =>
      effectiveAppealStatus == SanctionAppealStatus.pending;

  bool get canAppeal => !hasPendingAppeal;

  String get typeLabel => switch (type.toUpperCase()) {
    'MUTE' => '禁言处罚',
    _ => type.isEmpty ? '社区处罚' : type,
  };

  String get stateLabel {
    if (active) return '生效中';
    if (isRevoked) return '已解除';
    return '已结束';
  }

  MySanction copyWith({
    SanctionAppealStatus? latestAppealStatus,
    SanctionAppealSummary? latestAppeal,
  }) => MySanction(
    id: id,
    type: type,
    reason: reason,
    startsAt: startsAt,
    expiresAt: expiresAt,
    revokedAt: revokedAt,
    active: active,
    latestAppealStatus: latestAppealStatus ?? this.latestAppealStatus,
    latestAppeal: latestAppeal ?? this.latestAppeal,
  );
}
