import '../models/message_summary.dart';
import '../models/message_event.dart';
import '../models/page_slice.dart';
import '../models/message_content.dart';
import '../models/user_center.dart';

class MessageUnreadCounts {
  const MessageUnreadCounts({
    this.privateMessages = 0,
    this.notifications = 0,
    this.systemUnreadCount = 0,
    this.interactionsUnreadCount = 0,
    this.repliesUnreadCount = 0,
    this.mentionsUnreadCount = 0,
    this.likesUnreadCount = 0,
  });

  final int privateMessages;
  final int notifications;
  final int systemUnreadCount;
  final int interactionsUnreadCount;
  final int repliesUnreadCount;
  final int mentionsUnreadCount;
  final int likesUnreadCount;

  int get total => privateMessages + notifications;

  int countForFolder(MessageFolder folder) => switch (folder) {
    MessageFolder.all => notifications,
    MessageFolder.interactions => interactionsUnreadCount,
    MessageFolder.replies => repliesUnreadCount,
    MessageFolder.mentions => mentionsUnreadCount,
    MessageFolder.likes => likesUnreadCount,
    MessageFolder.system => systemUnreadCount,
  };

  MessageUnreadCounts copyWith({
    int? privateMessages,
    int? notifications,
    int? systemUnreadCount,
    int? interactionsUnreadCount,
    int? repliesUnreadCount,
    int? mentionsUnreadCount,
    int? likesUnreadCount,
  }) => MessageUnreadCounts(
    privateMessages: privateMessages ?? this.privateMessages,
    notifications: notifications ?? this.notifications,
    systemUnreadCount: systemUnreadCount ?? this.systemUnreadCount,
    interactionsUnreadCount:
        interactionsUnreadCount ?? this.interactionsUnreadCount,
    repliesUnreadCount: repliesUnreadCount ?? this.repliesUnreadCount,
    mentionsUnreadCount: mentionsUnreadCount ?? this.mentionsUnreadCount,
    likesUnreadCount: likesUnreadCount ?? this.likesUnreadCount,
  );

  @override
  bool operator ==(Object other) =>
      other is MessageUnreadCounts &&
      other.privateMessages == privateMessages &&
      other.notifications == notifications &&
      other.systemUnreadCount == systemUnreadCount &&
      other.interactionsUnreadCount == interactionsUnreadCount &&
      other.repliesUnreadCount == repliesUnreadCount &&
      other.mentionsUnreadCount == mentionsUnreadCount &&
      other.likesUnreadCount == likesUnreadCount;

  @override
  int get hashCode => Object.hash(
    privateMessages,
    notifications,
    systemUnreadCount,
    interactionsUnreadCount,
    repliesUnreadCount,
    mentionsUnreadCount,
    likesUnreadCount,
  );
}

abstract interface class MessageCapabilities {
  bool get canFilterNotifications;
}

abstract interface class MessageSmileyRepository implements MessageRepository {
  List<SmileyCategory> get smileys;
  String messagePreview(String text);
}

abstract interface class UnreadMessageCountRepository
    implements MessageRepository {
  Future<MessageUnreadCounts> fetchUnreadCounts();
}

abstract interface class RealtimeMessageRepository
    implements MessageRepository {
  Stream<MessageEvent> get events;
  MessageConnectionState get connectionState;
  void setForeground(bool foreground);
  bool acknowledge(int messageId, {required int userId});
  void dispose();
}

abstract interface class ConversationReadRepository
    implements MessageRepository {
  Future<void> markConversationRead(int userId);
}

abstract interface class MessageMediaRepository implements MessageRepository {
  Future<int> uploadPrivateImage(UploadableImage image);
  Future<ChatMessage> sendWithMedia(
    int userId,
    String content, {
    int? mediaAssetId,
  });
}

abstract interface class MessageRecallRepository implements MessageRepository {
  Future<ChatMessage> recallMessage(int messageId);
}

abstract interface class ConversationHideRepository
    implements MessageRepository {
  Future<void> hideConversation(int otherUserId);
}

abstract interface class MessageRepository {
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.all,
  });
  Future<PageSlice<ChatMessage>> conversation(int userId, int page);
  Future<ChatMessage> send(int userId, String content);
  Future<void> markRead({String? id, MessageFolder folder = MessageFolder.all});
  Future<NotificationPreferences> fetchNotificationPreferences();
  Future<NotificationPreferences> updateNotificationPreferences(
    NotificationPreferences preferences,
  );
}
