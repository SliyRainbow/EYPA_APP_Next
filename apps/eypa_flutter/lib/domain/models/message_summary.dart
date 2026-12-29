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
  });
  final int id;
  final String text, date;
  final bool isMe, isRead;
  final List<MessagePart> parts;

  ChatMessage get read => isRead
      ? this
      : ChatMessage(id, text, date, isMe: isMe, isRead: true, parts: parts);
}
