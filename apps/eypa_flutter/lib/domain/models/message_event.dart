import 'message_summary.dart';

enum MessageConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
}

sealed class MessageEvent {
  const MessageEvent();
}

class MessageArrived extends MessageEvent {
  const MessageArrived(this.userId, this.message);
  final int userId;
  final ChatMessage message;
}

class MessageRecalled extends MessageEvent {
  const MessageRecalled(this.userId, this.message);
  final int userId;
  final ChatMessage message;
}

class NotificationArrived extends MessageEvent {
  const NotificationArrived(this.notification);
  final MessageSummary notification;
}

class MessagesRead extends MessageEvent {
  MessagesRead(Iterable<int> ids, {this.userId, this.throughId})
    : ids = List.unmodifiable(ids);
  final List<int> ids;
  final int? userId, throughId;
}

class MessageConnectionChanged extends MessageEvent {
  const MessageConnectionChanged(this.state);
  final MessageConnectionState state;
}

class ConversationRead extends MessageEvent {
  const ConversationRead(this.userId);
  final int userId;
}
