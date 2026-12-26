import 'dart:async';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'ui_dependencies.dart';

class RealtimeMessageFixture extends PreviewMessages
    implements RealtimeMessageRepository, ConversationReadRepository {
  final controller = StreamController<MessageEvent>.broadcast();
  @override
  Stream<MessageEvent> get events => controller.stream;
  @override
  MessageConnectionState connectionState = MessageConnectionState.connected;
  final foreground = <bool>[], acknowledged = <int>[], readUsers = <int>[];
  bool failRead = false;
  int historyCalls = 0;
  List<ChatMessage> history = [];
  Future<PageSlice<ChatMessage>> Function(int page)? fetchHistory;
  void emit(MessageEvent event) => controller.add(event);
  @override
  void setForeground(bool value) => foreground.add(value);
  @override
  bool acknowledge(int messageId, {required int userId}) {
    acknowledged.add(messageId);
    return true;
  }

  @override
  Future<void> markConversationRead(int userId) async {
    readUsers.add(userId);
    if (failRead) throw StateError('offline');
  }

  @override
  Future<PageSlice<ChatMessage>> conversation(int userId, int page) {
    historyCalls++;
    return fetchHistory?.call(page) ??
        Future.value(PageSlice(page == 1 ? history : [], false));
  }

  @override
  void dispose() {
    unawaited(controller.close());
  }
}
