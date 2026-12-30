import '../models/message_summary.dart';
import '../models/message_event.dart';
import '../models/page_slice.dart';
import '../models/message_content.dart';
import '../models/user_center.dart';

class MessageUnreadCounts {
  const MessageUnreadCounts({this.privateMessages = 0, this.notifications = 0});

  final int privateMessages;
  final int notifications;

  int get total => privateMessages + notifications;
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
    MessageFolder folder = MessageFolder.unread,
  });
  Future<PageSlice<ChatMessage>> conversation(int userId, int page);
  Future<ChatMessage> send(int userId, String content);
  Future<void> markRead({
    String? id,
    MessageFolder folder = MessageFolder.unread,
  });
}
