import 'message_content.dart';

enum MessageFolder { unread, comments, likes, system }

enum NotificationTargetKind { none, article, topic, order, moderation }

class MessageSummary {
  const MessageSummary(
    this.id,
    this.title,
    this.body,
    this.date, {
    this.avatar = '',
    this.targetId,
    this.targetKind = NotificationTargetKind.none,
    this.targetSection = '',
    this.unread = false,
    this.contentHtml = '',
  });
  final String id, title, body, date, avatar, contentHtml, targetSection;
  final int? targetId;
  final NotificationTargetKind targetKind;
  final bool unread;
}

class ChatMessage {
  const ChatMessage(
    this.id,
    this.text,
    this.date, {
    required this.isMe,
    required this.isRead,
    this.parts = const [],
    this.mediaAssetId,
    this.mediaUrl,
    this.recalledAt,
  });
  final int id;
  final String text, date;
  final bool isMe, isRead;
  final List<MessagePart> parts;
  final int? mediaAssetId;
  final String? mediaUrl;
  final String? recalledAt;

  static const Duration recallWindow = Duration(seconds: 120);

  bool get isRecalled => recalledAt != null && recalledAt!.isNotEmpty;

  bool get hasImage => !isRecalled && mediaUrl != null && mediaUrl!.isNotEmpty;

  bool canRecall({DateTime? now}) {
    if (!isMe || isRecalled) return false;
    final createdAt = _parseTimestamp(date);
    if (createdAt == null) return false;
    final current = (now ?? DateTime.now()).toUtc();
    return current.difference(createdAt.toUtc()) <= recallWindow;
  }

  static final RegExp _tzSuffix = RegExp(
    r'(Z|[+-]\d{2}:?\d{2})$',
    caseSensitive: false,
  );

  static DateTime? _parseTimestamp(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final normalized = _tzSuffix.hasMatch(trimmed) ? trimmed : '$trimmed+08:00';
    return DateTime.tryParse(normalized);
  }

  ChatMessage get read => isRead
      ? this
      : ChatMessage(
          id,
          text,
          date,
          isMe: isMe,
          isRead: true,
          parts: parts,
          mediaAssetId: mediaAssetId,
          mediaUrl: mediaUrl,
          recalledAt: recalledAt,
        );
}
