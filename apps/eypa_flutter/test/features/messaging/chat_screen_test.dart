import 'dart:async';
import 'dart:typed_data';

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/features/messaging/chat_message_text.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/smiley_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/realtime_message_fixture.dart';
import '../../support/ui_dependencies.dart';

final _samplePngBytes = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

ChatMessage _row(
  int id, {
  String? text,
  bool me = false,
  bool read = false,
  String? recalledAt,
}) => ChatMessage(
  id,
  text ?? 'message $id',
  '2026-11-05T08:50:59.093140Z',
  isMe: me,
  isRead: read,
  recalledAt: recalledAt,
);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

class _SmileyMediaRealtimeFixture extends RealtimeMessageFixture
    implements MessageSmileyRepository, MessageMediaRepository {
  bool failNextSend = false;

  @override
  List<SmileyCategory> get smileys => const [
    SmileyCategory('经典', [
      Smiley('[g=经典/aini.gif]', 'assets/smilies/classic/aini.gif', 'aini.gif'),
    ]),
  ];

  @override
  String messagePreview(String text) => text;

  @override
  Future<ChatMessage> send(int userId, String text) async {
    if (failNextSend) {
      failNextSend = false;
      throw StateError('send failed');
    }
    return super.send(userId, text);
  }

  @override
  Future<int> uploadPrivateImage(UploadableImage image) async => 5001;

  @override
  Future<ChatMessage> sendWithMedia(
    int userId,
    String text, {
    int? mediaAssetId,
  }) => send(userId, text);
}

class _TrackingBlockProfiles extends DemoProfileRepository {
  _TrackingBlockProfiles({this.blocked = false, this.initialBlockedGate});

  bool blocked;
  Completer<bool>? initialBlockedGate;

  @override
  Future<bool> isBlocked(int targetUserId) async {
    final gate = initialBlockedGate;
    if (gate != null) return gate.future;
    return blocked;
  }

  @override
  Future<void> setBlocked(int targetUserId, bool value) async {
    blocked = value;
  }
}

void main() {
  group('ChatScreen rebuild scoping', () {
    testWidgets(
      'composer, smiley drawer, block status, and order banner updates trigger 0 rebuilds of message list items',
      (tester) async {
        final session = Session(AccountFixture(), MemoryTokenStore());
        await session.login('first', 'fixture');
        final repo = _SmileyMediaRealtimeFixture()
          ..history = [
            _row(3, text: '最新消息', me: true),
            _row(2, text: '对方回复'),
            _row(1, text: '较早消息', me: true, read: true),
          ];
        final initialBlockGate = Completer<bool>();
        final profiles = _TrackingBlockProfiles(
          blocked: false,
          initialBlockedGate: initialBlockGate,
        );
        final deps = testDependencies(
          messages: repo,
          profiles: profiles,
          sessionOverride: session,
        );
        final model = ChatViewModel(repo, 2, session, profiles: profiles);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          repo.dispose();
          deps.dispose();
        });

        const order = ShopContactOrder(
          id: 1,
          orderNo: 'ORD-20261105-001',
          summaryTitle: '限定徽章套装',
          status: OrderStatus.paid,
          coverUrl: '',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ChatScreen(
              model: model,
              title: '星野',
              images: deps.images,
              profiles: profiles,
              orderContext: order,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ChatMessageText), findsNWidgets(3));
        final initialMessageWidgets = tester
            .widgetList<ChatMessageText>(find.byType(ChatMessageText))
            .toList();
        final initialListView = tester.widget<ListView>(find.byType(ListView));

        var messageItemRebuilds = 0;
        var listViewRebuilds = 0;
        final previousHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          previousHook?.call(e, builtOnce);
          if (builtOnce) {
            if (e.widget is ChatMessageText) messageItemRebuilds++;
            if (e.widget is ListView) listViewRebuilds++;
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previousHook);

        // 1. Composer state changes: pending image set/clear, connection state,
        //    typing text, and failed send error banner.
        model.setPendingImage(
          UploadableImage(
            bytes: _samplePngBytes,
            fileName: 'pic.png',
            mimeType: 'image/png',
          ),
        );
        await tester.pump();
        expect(find.text('已选择图片（可直接发送或附带文字）'), findsOneWidget);

        model.clearPendingImage();
        await tester.pump();
        expect(find.text('已选择图片（可直接发送或附带文字）'), findsNothing);

        repo.emit(
          const MessageConnectionChanged(MessageConnectionState.reconnecting),
        );
        await tester.pump();
        expect(find.text('连接中断，正在重连…'), findsOneWidget);

        await tester.enterText(find.byType(TextField), '测试草稿');
        await tester.pump();

        repo.failNextSend = true;
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(model.error, isNotNull);

        expect(messageItemRebuilds, 0);
        expect(listViewRebuilds, 0);

        // 2. Smiley drawer toggle open and close.
        await tester.tap(find.byTooltip('表情'));
        await tester.pump();
        expect(find.byType(SmileyPicker), findsOneWidget);

        await tester.tap(find.byTooltip('键盘'));
        await tester.pump();
        expect(find.byType(SmileyPicker), findsNothing);

        expect(messageItemRebuilds, 0);
        expect(listViewRebuilds, 0);

        // 3. Async initial block load + blocking and unblocking user.
        initialBlockGate.complete(true);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('chat-blocked-banner')),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('chat-blocked-banner')),
            matching: find.text('解除拉黑'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-blocked-banner')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('拉黑用户'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认拉黑'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('chat-blocked-banner')),
          findsOneWidget,
        );

        expect(messageItemRebuilds, 0);
        expect(listViewRebuilds, 0);

        // 4. Dismiss order context banner.
        await tester.tap(
          find.byKey(const ValueKey('chat-dismiss-order-context')),
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('chat-order-context-banner')),
          findsNothing,
        );

        expect(messageItemRebuilds, 0);
        expect(listViewRebuilds, 0);

        // Rendered message widgets and ListView instance remained untouched.
        final finalMessageWidgets = tester
            .widgetList<ChatMessageText>(find.byType(ChatMessageText))
            .toList();
        expect(finalMessageWidgets.length, initialMessageWidgets.length);
        for (var i = 0; i < initialMessageWidgets.length; i++) {
          expect(
            identical(finalMessageWidgets[i], initialMessageWidgets[i]),
            isTrue,
          );
        }
        expect(
          identical(
            tester.widget<ListView>(find.byType(ListView)),
            initialListView,
          ),
          isTrue,
        );
      },
    );
  });

  group('ChatViewModel._upsert', () {
    late Session session;
    late RealtimeMessageFixture repo;

    setUp(() async {
      session = Session(AccountFixture(), MemoryTokenStore());
      repo = RealtimeMessageFixture();
      await session.login('first', 'fixture');
    });

    tearDown(() {
      repo.dispose();
      session.dispose();
    });

    test('newest-message fast path prepends ascending IDs in order', () async {
      repo.history = [_row(2), _row(1)];
      final model = ChatViewModel(repo, 2, session);
      addTearDown(model.dispose);
      await model.initialize();

      repo.emit(MessageArrived(2, _row(3)));
      repo.emit(MessageArrived(2, _row(4)));
      repo.emit(MessageArrived(2, _row(5)));
      await _flush();

      expect(model.messages.items.map((m) => m.id), [5, 4, 3, 2, 1]);
    });

    test(
      'out-of-order arrivals insert at the exact sorted position without duplicates',
      () async {
        repo.history = [_row(10), _row(6), _row(2)];
        final model = ChatViewModel(repo, 2, session);
        addTearDown(model.dispose);
        await model.initialize();

        // Middle out-of-order insert.
        repo.emit(MessageArrived(2, _row(8)));
        // Older-than-all out-of-order insert.
        repo.emit(MessageArrived(2, _row(1)));
        // Another middle out-of-order insert.
        repo.emit(MessageArrived(2, _row(4)));
        // Newest fast-path insert after out-of-order inserts.
        repo.emit(MessageArrived(2, _row(12)));
        await _flush();

        expect(model.messages.items.map((m) => m.id), [12, 10, 8, 6, 4, 2, 1]);
      },
    );

    test(
      'duplicate arrivals preserve read status from both history and live receipts',
      () async {
        repo.history = [_row(5, me: true, read: true), _row(3, me: true)];
        final model = ChatViewModel(repo, 2, session);
        addTearDown(model.dispose);
        await model.initialize();

        // Live message arrives, gets read, then receives a stale unread echo.
        repo.emit(MessageArrived(2, _row(7, me: true)));
        repo.emit(MessagesRead(const [7]));
        repo.emit(MessageArrived(2, _row(7, me: true, text: 'updated 7')));
        // Stale unread echo for a message that was originally loaded read from history.
        repo.emit(MessageArrived(2, _row(5, me: true, text: 'updated 5')));
        await _flush();

        expect(model.messages.items.map((m) => m.id), [7, 5, 3]);
        expect(model.messages.items[0].isRead, isTrue);
        expect(model.messages.items[0].text, 'updated 7');
        expect(model.messages.items[1].isRead, isTrue);
        expect(model.messages.items[1].text, 'updated 5');
        expect(model.messages.items[2].isRead, isFalse);
      },
    );

    test(
      'recall updates replace items in place and ignore stale non-recalled echoes',
      () async {
        repo.history = [_row(10, me: true), _row(5, me: true)];
        final model = ChatViewModel(repo, 2, session);
        addTearDown(model.dispose);
        await model.initialize();

        repo.emit(
          MessageRecalled(
            2,
            _row(
              10,
              text: '',
              me: true,
              recalledAt: '2026-11-05T08:51:10.000000Z',
            ),
          ),
        );
        // Stale non-recalled echo arrives after recall.
        repo.emit(MessageArrived(2, _row(10, text: 'stale text', me: true)));
        await _flush();

        expect(model.messages.items.map((m) => m.id), [10, 5]);
        expect(model.messages.items.first.isRecalled, isTrue);
        expect(model.messages.items.first.text, isEmpty);
      },
    );
  });
}
