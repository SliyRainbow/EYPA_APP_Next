import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/messages_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';
import '../support/realtime_message_fixture.dart';

ChatMessage row(int id, {bool me = false, bool read = false}) => ChatMessage(
  id,
  'message $id',
  '2026-11-05T08:50:59.093140Z',
  isMe: me,
  isRead: read,
);
Future<void> flushMessages() => Future<void>.delayed(Duration.zero);

void main() {
  late Session session;
  late RealtimeMessageFixture repository;
  setUp(() async {
    session = Session(AccountFixture(), MemoryTokenStore());
    repository = RealtimeMessageFixture();
    await session.login('first', 'fixture');
  });
  tearDown(() {
    repository.dispose();
    session.dispose();
  });

  test(
    'idle chat receives messages in order, deduplicates echoes and isolates peers',
    () async {
      repository.history = [row(2), row(1)];
      final model = ChatViewModel(repository, 2, session);
      addTearDown(model.dispose);
      await model.initialize();
      repository.emit(MessageArrived(2, row(4)));
      repository.emit(MessageArrived(3, row(6)));
      repository.emit(MessageArrived(2, row(3)));
      repository.emit(MessageArrived(2, row(4)));
      await flushMessages();
      expect(model.messages.items.map((m) => m.id), [4, 3, 2, 1]);
      expect(repository.historyCalls, 1);
      expect(repository.acknowledged, isEmpty);
    },
  );

  test(
    'single, bulk and monotonic watermarks update only outgoing messages for this peer',
    () async {
      repository.history = [
        row(6, me: true),
        row(5),
        row(4, me: true),
        row(3, me: true),
        row(2, me: true),
      ];
      final model = ChatViewModel(repository, 2, session);
      addTearDown(model.dispose);
      await model.initialize();
      repository.emit(MessagesRead([6, 5]));
      repository.emit(MessagesRead([], userId: 3, throughId: 100));
      repository.emit(MessagesRead([], userId: 2, throughId: 3));
      repository.emit(MessagesRead([], userId: 2, throughId: 1));
      await flushMessages();
      expect(model.messages.items.map((m) => m.isRead), [
        true,
        false,
        false,
        true,
        true,
      ]);
      repository.emit(MessagesRead([4]));
      await flushMessages();
      expect(
        model.messages.items.where((m) => m.isMe).every((m) => m.isRead),
        isTrue,
      );
    },
  );

  test(
    'receipts arriving before history or echo remain effective after stale duplicate events',
    () async {
      final history = Completer<PageSlice<ChatMessage>>();
      repository.fetchHistory = (_) => history.future;
      final model = ChatViewModel(repository, 2, session);
      addTearDown(model.dispose);
      final pending = model.initialize();
      repository.emit(MessagesRead([], userId: 2, throughId: 8));
      repository.emit(MessageArrived(2, row(8, me: true)));
      await flushMessages();
      history.complete(PageSlice([row(7, me: true), row(6)], false));
      await pending;
      repository.emit(MessageArrived(2, row(8, me: true)));
      await flushMessages();
      expect(model.messages.items.map((m) => m.id), [8, 7, 6]);
      expect(model.messages.items.take(2).every((m) => m.isRead), isTrue);
    },
  );

  test(
    'read acknowledgements require a visible foreground conversation',
    () async {
      repository.history = [row(1)];
      final model = ChatViewModel(repository, 2, session);
      addTearDown(model.dispose);
      await model.initialize();
      expect(repository.readUsers, isEmpty);
      model.setActive(true);
      await flushMessages();
      expect(repository.readUsers, [2]);
      repository.emit(MessageArrived(2, row(2)));
      repository.emit(MessageArrived(3, row(3)));
      repository.emit(MessageArrived(2, row(4, me: true)));
      await flushMessages();
      expect(repository.acknowledged, [2]);
      model.setActive(false);
      repository.emit(MessageArrived(2, row(5)));
      await flushMessages();
      expect(repository.acknowledged, [2]);
      model.setActive(true);
      await flushMessages();
      expect(repository.readUsers, [2, 2]);
    },
  );

  test(
    'reconnect reloads history and preserves events arriving during that refresh',
    () async {
      repository.history = [row(1, me: true)];
      final model = ChatViewModel(repository, 2, session);
      addTearDown(model.dispose);
      model.setActive(true);
      await model.initialize();
      repository.emit(MessageArrived(2, row(1, me: true)));
      await flushMessages();
      final refreshed = Completer<PageSlice<ChatMessage>>();
      repository.fetchHistory = (_) => refreshed.future;
      repository.emit(
        const MessageConnectionChanged(MessageConnectionState.connected),
      );
      await flushMessages();
      repository.emit(MessageArrived(2, row(4)));
      await flushMessages();
      refreshed.complete(
        PageSlice([row(3), row(2), row(1, me: true, read: true)], false),
      );
      await flushMessages();
      expect(model.messages.items.map((m) => m.id), [4, 3, 2, 1]);
      expect(model.messages.items.last.isRead, isTrue);
      expect(repository.readUsers, [2, 2]);
    },
  );

  test('a ready connection retries an initial history failure', () async {
    var offline = true;
    repository.fetchHistory = (_) async {
      if (offline) throw StateError('offline');
      return PageSlice([row(1)], false);
    };
    final model = ChatViewModel(repository, 2, session);
    addTearDown(model.dispose);
    model.setActive(true);
    await model.initialize();
    expect(model.messages.error, isNotNull);
    offline = false;
    repository.emit(
      const MessageConnectionChanged(MessageConnectionState.connected),
    );
    await flushMessages();
    expect(model.messages.items, hasLength(1));
    expect(model.messages.error, isNull);
    expect(repository.readUsers, [2]);
  });

  test(
    'read update failures preserve messages and account changes discard private state',
    () async {
      repository.history = [row(1)];
      repository.failRead = true;
      final model = ChatViewModel(repository, 2, session);
      addTearDown(model.dispose);
      model.setActive(true);
      await model.initialize();
      expect(model.messages.items, hasLength(1));
      expect(model.error, contains('未能更新已读状态'));
      await session.login('second', 'fixture');
      repository.emit(MessageArrived(2, row(2)));
      repository.emit(MessagesRead([1]));
      await flushMessages();
      expect(model.identityInvalid, isTrue);
      expect(model.messages.items, isEmpty);
      expect(repository.acknowledged, isEmpty);
    },
  );

  test(
    'conversation previews move to the top and clear unread after reading',
    () async {
      final model = MessagesViewModel(repository, session);
      addTearDown(model.dispose);
      await model.conversations.loadNext();
      repository.emit(MessageArrived(3, row(8)));
      await flushMessages();
      expect(model.conversations.items.first.targetId, 3);
      expect(model.conversations.items.first.unread, isTrue);
      expect(model.conversations.items.first.body, 'message 8');
      repository.emit(const ConversationRead(3));
      await flushMessages();
      expect(model.conversations.items.first.unread, isFalse);
      repository.emit(MessageArrived(2, row(9, me: true)));
      await flushMessages();
      expect(model.conversations.items.first.targetId, 2);
      expect(model.conversations.items.first.unread, isFalse);
    },
  );
}
