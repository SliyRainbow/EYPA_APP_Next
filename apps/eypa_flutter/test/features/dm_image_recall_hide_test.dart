import 'dart:convert';
import 'dart:typed_data';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/messages_screen.dart';
import 'package:eypa/features/messaging/messages_view_model.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

// Valid 1x1 PNG so Image.memory decodes cleanly in widget tests.
final Uint8List _samplePngBytes = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, // IDAT
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, // IEND
  0x42, 0x60, 0x82,
]);

class _FakeImagePicker implements ImagePickerService {
  _FakeImagePicker(this.image);
  UploadableImage? image;
  int pickCount = 0;

  @override
  Future<UploadableImage?> pickEvidenceImage() async {
    pickCount++;
    return image;
  }

  @override
  Future<UploadableImage?> pickGalleryImage() async {
    pickCount++;
    return image;
  }

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      image;
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('ChatMessage model & DTO parsing', () {
    test(
      'parses mediaAssetId and recalledAt from history DTO and clears recalled content',
      () async {
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/messages/history') {
            return {
              'list': [
                {
                  'id': '101',
                  'senderId': '1',
                  'receiverId': '2',
                  'content': '订单截图',
                  'type': 2,
                  'status': 1,
                  'createdAt': '2026-12-30T10:00:00Z',
                  'mediaAssetId': '9007199254740995',
                  'recalledAt': null,
                },
                {
                  'id': '102',
                  'senderId': '2',
                  'receiverId': '1',
                  'content': '',
                  'type': 2,
                  'status': 2,
                  'createdAt': '2026-12-30T10:01:00Z',
                  'mediaAssetId': 888,
                },
                {
                  'id': '103',
                  'senderId': '1',
                  'receiverId': '2',
                  'content': 'stale text',
                  'type': 2,
                  'status': 1,
                  'createdAt': '2026-12-30T10:02:00Z',
                  'mediaAssetId': '999',
                  'recalledAt': '2026-12-30T10:02:30Z',
                },
              ],
              'hasMore': false,
            };
          }
          return {'ticket': 't'};
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'pw');
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => SocketFixture(),
          ),
        );
        addTearDown(repo.dispose);

        final slice = await repo.conversation(2, 1);
        expect(slice.items, hasLength(3));

        final captionImage = slice.items[0];
        expect(captionImage.id, 101);
        expect(captionImage.text, '订单截图');
        expect(captionImage.mediaAssetId, 9007199254740995);
        expect(captionImage.hasImage, isTrue);
        expect(captionImage.mediaUrl, '/api/v1/media/9007199254740995/content');
        expect(captionImage.isRecalled, isFalse);

        final imageOnly = slice.items[1];
        expect(imageOnly.id, 102);
        expect(imageOnly.text, isEmpty);
        expect(imageOnly.mediaAssetId, 888);
        expect(imageOnly.hasImage, isTrue);
        expect(imageOnly.mediaUrl, '/api/v1/media/888/content');

        final recalled = slice.items[2];
        expect(recalled.id, 103);
        expect(recalled.isRecalled, isTrue);
        expect(recalled.recalledAt, '2026-12-30T10:02:30Z');
        expect(recalled.text, isEmpty);
        expect(recalled.parts, isEmpty);
        expect(recalled.mediaAssetId, isNull);
        expect(recalled.hasImage, isFalse);
        expect(recalled.mediaUrl, isNull);
      },
    );

    test(
      'canRecall enforces sender ownership, non-recalled, and 120s window',
      () {
        final createdAt = DateTime.utc(2026, 12, 30, 10, 0, 0);
        final own = ChatMessage(
          1,
          'hi',
          createdAt.toIso8601String(),
          isMe: true,
          isRead: false,
        );
        final peer = ChatMessage(
          2,
          'hi',
          createdAt.toIso8601String(),
          isMe: false,
          isRead: false,
        );
        final recalled = ChatMessage(
          3,
          '',
          createdAt.toIso8601String(),
          isMe: true,
          isRead: false,
          recalledAt: createdAt
              .add(const Duration(seconds: 10))
              .toIso8601String(),
        );

        expect(
          own.canRecall(now: createdAt.add(const Duration(seconds: 120))),
          isTrue,
        );
        expect(
          own.canRecall(now: createdAt.add(const Duration(seconds: 121))),
          isFalse,
        );
        expect(
          peer.canRecall(now: createdAt.add(const Duration(seconds: 10))),
          isFalse,
        );
        expect(
          recalled.canRecall(now: createdAt.add(const Duration(seconds: 10))),
          isFalse,
        );
      },
    );
  });

  group('NextMessageRepository private image upload, recall & hide', () {
    test(
      'uploads PRIVATE_IMAGE and sends image-only and image+caption messages via STOMP',
      () async {
        String? uploadPurpose;
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/auth/socket/ticket') {
            return {'ticket': 'fixture-ticket'};
          }
          if (request.url.path == '/api/v1/media/uploads' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            uploadPurpose = body['purpose'] as String?;
            return {'status': 'COMPLETED', 'assetId': '77701'};
          }
          return {'list': [], 'hasMore': false};
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'pw');
        final socket = SocketFixture();
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => socket,
          ),
        );
        addTearDown(repo.dispose);

        final assetId = await repo.uploadPrivateImage(
          UploadableImage(
            bytes: _samplePngBytes,
            fileName: 'photo.png',
            mimeType: 'image/png',
          ),
        );
        expect(uploadPurpose, 'PRIVATE_IMAGE');
        expect(assetId, 77701);

        // Rejects unsupported MIME type before network call.
        await expectLater(
          () => repo.uploadPrivateImage(
            UploadableImage(
              bytes: _samplePngBytes,
              fileName: 'anim.gif',
              mimeType: 'image/gif',
            ),
          ),
          throwsA(isA<ApiException>()),
        );

        // Image-only send
        final imageOnly = await repo.sendWithMedia(2, '', mediaAssetId: 77701);
        expect(imageOnly.hasImage, isTrue);
        expect(imageOnly.mediaAssetId, 77701);
        expect(imageOnly.text, isEmpty);

        // Image + caption send
        final withCaption = await repo.sendWithMedia(
          2,
          '请查收',
          mediaAssetId: 77701,
        );
        expect(withCaption.hasImage, isTrue);
        expect(withCaption.text, '请查收');

        expect(socket.sends, hasLength(2));
        final firstPayload =
            jsonDecode(
                  socket.sends[0].substring(
                    socket.sends[0].indexOf('\n\n') + 2,
                    socket.sends[0].length - 1,
                  ),
                )
                as Map<String, dynamic>;
        expect(firstPayload['content'], '');
        expect(firstPayload['mediaAssetId'], '77701');
        final secondPayload =
            jsonDecode(
                  socket.sends[1].substring(
                    socket.sends[1].indexOf('\n\n') + 2,
                    socket.sends[1].length - 1,
                  ),
                )
                as Map<String, dynamic>;
        expect(secondPayload['content'], '请查收');
        expect(secondPayload['mediaAssetId'], '77701');
      },
    );

    test(
      'recallMessage calls POST /api/v1/messages/{id}/recall and STOMP recall emits MessageRecalled',
      () async {
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/auth/socket/ticket') {
            return {'ticket': 'fixture-ticket'};
          }
          if (request.url.path == '/api/v1/messages/55/recall' &&
              request.method == 'POST') {
            return {
              'id': '55',
              'senderId': '1',
              'receiverId': '2',
              'content': '',
              'type': 2,
              'status': 1,
              'createdAt': '2026-12-30T10:00:00Z',
              'mediaAssetId': null,
              'recalledAt': '2026-12-30T10:00:30Z',
            };
          }
          return {'list': [], 'hasMore': false};
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'pw');
        final socket = SocketFixture();
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => socket,
          ),
        );
        addTearDown(repo.dispose);

        final events = <MessageEvent>[];
        final sub = repo.events.listen(events.add);
        addTearDown(sub.cancel);

        final recalled = await repo.recallMessage(55);
        expect(recalled.isRecalled, isTrue);
        expect(recalled.mediaAssetId, isNull);
        expect(recalled.text, isEmpty);
        await _flush();
        expect(events.whereType<MessageRecalled>(), hasLength(1));

        // Incoming STOMP PRIVATE_MESSAGE_RECALLED payload on messages channel
        repo.setForeground(true);
        await waitForMessageCondition(
          () => repo.connectionState == MessageConnectionState.connected,
        );
        socket.message('messages', {
          'id': '66',
          'senderId': '2',
          'receiverId': '1',
          'content': '',
          'type': 1,
          'status': 1,
          'createdAt': '2026-12-30T10:00:00Z',
          'mediaAssetId': null,
          'recalledAt': '2026-12-30T10:01:00Z',
        });
        await _flush();
        final recalledEvents = events.whereType<MessageRecalled>().toList();
        expect(recalledEvents, hasLength(2));
        expect(recalledEvents.last.userId, 2);
        expect(recalledEvents.last.message.id, 66);
        expect(recalledEvents.last.message.isRecalled, isTrue);
        expect(events.whereType<MessageArrived>(), isEmpty);
      },
    );

    test(
      'hideConversation calls DELETE /api/v1/messages/conversations/{otherUserId} and handles 204',
      () async {
        http.Request? deleteReq;
        final fixture = NextFixture((request) {
          if (request.method == 'DELETE' &&
              request.url.path == '/api/v1/messages/conversations/42') {
            deleteReq = request;
            return http.Response('', 204);
          }
          return {'total': 0};
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'pw');
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => SocketFixture(),
          ),
        );
        addTearDown(repo.dispose);

        await repo.hideConversation(42);
        expect(deleteReq, isNotNull);
        expect(deleteReq!.method, 'DELETE');
        expect(deleteReq!.url.path, '/api/v1/messages/conversations/42');
      },
    );
  });

  group('ViewModel & Widget flows', () {
    testWidgets(
      'ChatScreen attaches image, sends image-only DM, opens full-screen viewer, and recalls within 2 min',
      (tester) async {
        final now = DateTime.utc(2026, 12, 30, 10, 1, 0);
        var recalledOnServer = false;
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/auth/socket/ticket') {
            return {'ticket': 'fixture-ticket'};
          }
          if (request.url.path == '/api/v1/media/uploads' &&
              request.method == 'POST') {
            return {'status': 'COMPLETED', 'assetId': '5001'};
          }
          if (request.url.path == '/api/v1/messages/history') {
            return {
              'list': [
                {
                  'id': '2',
                  'senderId': '1',
                  'receiverId': '2',
                  'content': recalledOnServer ? '' : '刚发的文字',
                  'type': 1,
                  'status': 1,
                  'createdAt': '2026-12-30T10:00:00Z',
                  'recalledAt': recalledOnServer
                      ? '2026-12-30T10:01:00Z'
                      : null,
                },
                {
                  'id': '1',
                  'senderId': '1',
                  'receiverId': '2',
                  'content': '超过两分钟的旧消息',
                  'type': 1,
                  'status': 2,
                  'createdAt': '2026-12-30T09:50:00Z',
                },
              ],
              'hasMore': false,
            };
          }
          if (request.url.path == '/api/v1/messages/2/recall' &&
              request.method == 'POST') {
            recalledOnServer = true;
            return {
              'id': '2',
              'senderId': '1',
              'receiverId': '2',
              'content': '',
              'type': 1,
              'status': 1,
              'createdAt': '2026-12-30T10:00:00Z',
              'mediaAssetId': null,
              'recalledAt': '2026-12-30T10:01:00Z',
            };
          }
          if (request.url.path == '/api/v1/messages/conversations/2/read') {
            return {'updated': 0};
          }
          return {'list': [], 'hasMore': false};
        });
        await fixture.session.login('first', 'pw');
        final socket = SocketFixture();
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => socket,
          ),
        );
        final picker = _FakeImagePicker(
          UploadableImage(
            bytes: _samplePngBytes,
            fileName: 'dm.png',
            mimeType: 'image/png',
          ),
        );
        final deps = testDependencies(
          messages: repo,
          sessionOverride: fixture.session,
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
          fixture.api.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: ChatScreen(
              model: ChatViewModel(repo, 2, deps.session, clock: () => now),
              title: '星野',
              images: deps.images,
              imagePicker: picker,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Pick and send image-only DM
        await tester.tap(find.byTooltip('发送图片'));
        await tester.pumpAndSettle();
        expect(picker.pickCount, 1);
        expect(find.text('已选择图片（可直接发送或附带文字）'), findsOneWidget);

        await tester.tap(find.byTooltip('发送'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('已选择图片（可直接发送或附带文字）'), findsNothing);
        expect(find.byType(MediaImage), findsOneWidget);

        // Tap inline image to open full-screen InteractiveViewer
        await tester.tap(find.byType(MediaImage));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // 2. Long-press own recent message -> recall -> shows neutral placeholder
        expect(find.text('刚发的文字'), findsOneWidget);
        await tester.longPress(find.text('刚发的文字'));
        await tester.pumpAndSettle();
        expect(find.text('撤回消息'), findsOneWidget);
        await tester.tap(find.text('撤回消息'));
        await tester.pumpAndSettle();

        expect(recalledOnServer, isTrue);
        expect(find.text('刚发的文字'), findsNothing);
        expect(find.text('你撤回了一条消息'), findsOneWidget);

        // 3. Long-press expired message (> 2 min) does not show recall sheet
        await tester.longPress(find.text('超过两分钟的旧消息'));
        await tester.pumpAndSettle();
        expect(find.text('撤回消息'), findsNothing);

        // 4. Realtime peer recall updates live
        socket.message('messages', {
          'id': '1',
          'senderId': '2',
          'receiverId': '1',
          'content': '',
          'type': 1,
          'status': 2,
          'createdAt': '2026-12-30T09:50:00Z',
          'recalledAt': '2026-12-30T10:01:10Z',
        });
        await tester.pumpAndSettle();
        expect(find.text('超过两分钟的旧消息'), findsNothing);
        expect(find.text('对方撤回了一条消息'), findsOneWidget);
      },
    );

    testWidgets(
      'MessagesScreen hides conversation after confirmation and updates unread counts',
      (tester) async {
        var hiddenCalled = false;
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/messages/conversations') {
            return hiddenCalled
                ? <Object?>[]
                : [
                    {
                      'otherUserId': '2',
                      'otherUserName': '星野',
                      'otherUserAvatar': '',
                      'lastMessage': '[图片]',
                      'time': '2026-12-30T10:00:00Z',
                      'unreadCount': 2,
                    },
                  ];
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/api/v1/messages/conversations/2') {
            hiddenCalled = true;
            return http.Response('', 204);
          }
          if (request.url.path == '/api/v1/messages/unread') {
            return {'total': hiddenCalled ? 0 : 2};
          }
          if (request.url.path == '/api/v1/messages/notifications/unread') {
            return {'total': 0};
          }
          return {'ticket': 't'};
        });
        await fixture.session.login('first', 'pw');
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => SocketFixture(),
          ),
        );
        final deps = testDependencies(
          messages: repo,
          sessionOverride: fixture.session,
        );
        final model = MessagesViewModel(repo, deps.session);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
          fixture.api.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: MessagesScreen(
                model: model,
                images: deps.images,
                onLogin: () {},
                onConversation: (_) {},
                onNotice: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('星野'), findsOneWidget);
        expect(find.text('[图片]'), findsOneWidget);
        expect(model.unreadPrivateCount, 2);

        // Long-press conversation -> action sheet -> confirm dialog -> hidden
        await tester.longPress(find.text('星野'));
        await tester.pumpAndSettle();
        expect(find.text('隐藏会话'), findsOneWidget);
        await tester.tap(find.text('隐藏会话'));
        await tester.pumpAndSettle();
        expect(find.text('隐藏'), findsOneWidget);
        await tester.tap(find.text('隐藏'));
        await tester.pumpAndSettle();

        expect(hiddenCalled, isTrue);
        expect(find.text('星野'), findsNothing);
        expect(model.conversations.items, isEmpty);
        expect(model.unreadPrivateCount, 0);
      },
    );

    test(
      'MessagesViewModel formats image previews and handles MessageRecalled without bumping unread',
      () async {
        var unreadTotal = 0;
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/messages/conversations') {
            return [
              {
                'otherUserId': '2',
                'otherUserName': '星野',
                'otherUserAvatar': '',
                'lastMessage': '你好',
                'time': '2026-12-30T10:00:00Z',
                'unreadCount': unreadTotal,
              },
            ];
          }
          if (request.url.path == '/api/v1/messages/unread') {
            return {'total': unreadTotal};
          }
          if (request.url.path == '/api/v1/messages/notifications/unread') {
            return {'total': 0};
          }
          return {'ticket': 'fixture-ticket'};
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'pw');
        final socket = SocketFixture();
        final repo = NextMessageRepository(
          fixture.client,
          connection: NextMessageConnection(
            fixture.client,
            connect: (_) async => socket,
          ),
        );
        addTearDown(repo.dispose);
        final model = MessagesViewModel(repo, fixture.session);
        addTearDown(model.dispose);

        await model.conversations.loadNext();
        repo.setForeground(true);
        await waitForMessageCondition(
          () => repo.connectionState == MessageConnectionState.connected,
        );

        unreadTotal = 1;
        socket.message('messages', {
          'id': '201',
          'senderId': '2',
          'receiverId': '1',
          'content': '',
          'type': 2,
          'status': 1,
          'createdAt': '2026-12-30T10:01:00Z',
          'mediaAssetId': '888',
        });
        await _flush();
        expect(model.conversations.items.first.body, '[图片]');
        expect(model.unreadPrivateCount, 1);

        unreadTotal = 2;
        socket.message('messages', {
          'id': '202',
          'senderId': '2',
          'receiverId': '1',
          'content': '看这张图',
          'type': 2,
          'status': 1,
          'createdAt': '2026-12-30T10:01:05Z',
          'mediaAssetId': '889',
        });
        await _flush();
        expect(model.conversations.items.first.body, '[图片] 看这张图');
        expect(model.unreadPrivateCount, 2);

        socket.message('messages', {
          'id': '202',
          'senderId': '2',
          'receiverId': '1',
          'content': '',
          'type': 2,
          'status': 1,
          'createdAt': '2026-12-30T10:01:05Z',
          'mediaAssetId': null,
          'recalledAt': '2026-12-30T10:01:20Z',
        });
        await _flush();
        expect(model.conversations.items.first.body, '对方撤回了一条消息');
        expect(model.unreadPrivateCount, 2);
      },
    );
  });
}
