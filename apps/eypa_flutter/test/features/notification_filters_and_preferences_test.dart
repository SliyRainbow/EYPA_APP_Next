import 'dart:convert';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/features/messaging/messages_screen.dart';
import 'package:eypa/features/messaging/messages_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

class _FilterableTestMessageRepository extends PreviewMessages
    implements MessageCapabilities, UnreadMessageCountRepository {
  final requestedFolders = <MessageFolder>[];
  final markReadFolders = <MessageFolder>[];
  int preferenceFetches = 0;
  final savedPreferences = <NotificationPreferences>[];

  NotificationPreferences currentPreferences = const NotificationPreferences(
    muteLikes: true,
  );
  MessageUnreadCounts currentUnread = const MessageUnreadCounts(
    privateMessages: 1,
    notifications: 11,
    systemUnreadCount: 2,
    interactionsUnreadCount: 9,
    repliesUnreadCount: 4,
    mentionsUnreadCount: 2,
    likesUnreadCount: 3,
  );

  @override
  bool get canFilterNotifications => true;

  @override
  Future<MessageUnreadCounts> fetchUnreadCounts() async => currentUnread;

  @override
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.all,
  }) async {
    if (private) {
      return super.page(page, private: true, folder: folder);
    }
    requestedFolders.add(folder);
    return PageSlice([
      MessageSummary(
        'notice-${folder.apiValue}-$page',
        '通知-${folder.apiValue}',
        '分类 ${folder.apiValue} 内容',
        '刚刚',
        unread: true,
      ),
    ], false);
  }

  @override
  Future<void> markRead({
    String? id,
    MessageFolder folder = MessageFolder.all,
  }) async {
    markReadFolders.add(folder);
    if (id == null && folder == MessageFolder.likes) {
      currentUnread = currentUnread.copyWith(
        notifications:
            currentUnread.notifications - currentUnread.likesUnreadCount,
        interactionsUnreadCount:
            currentUnread.interactionsUnreadCount -
            currentUnread.likesUnreadCount,
        likesUnreadCount: 0,
      );
    }
  }

  @override
  Future<NotificationPreferences> fetchNotificationPreferences() async {
    preferenceFetches++;
    return currentPreferences;
  }

  @override
  Future<NotificationPreferences> updateNotificationPreferences(
    NotificationPreferences preferences,
  ) async {
    savedPreferences.add(preferences);
    currentPreferences = preferences;
    return currentPreferences;
  }
}

void main() {
  group('NextMessageRepository notification filters and mute preferences', () {
    test(
      'passes category query parameter and isolates cursors per category',
      () async {
        final fixture = NextFixture((request) {
          if (request.url.path == '/api/v1/messages/notifications') {
            final category = request.url.queryParameters['category'] ?? '';
            final cursor = request.url.queryParameters['cursor'];
            return {
              'list': [
                {
                  'id': cursor == null ? 101 : 102,
                  'type': 'FORUM_REPLY',
                  'actorName': '用户-$category',
                  'createdAt': '2026-12-30T10:00:00Z',
                  'read': false,
                  'payload': {'content': '$category-${cursor ?? 'page1'}'},
                },
              ],
              'hasMore': cursor == null,
              'nextCursor': cursor == null ? 'cursor-$category-2' : null,
            };
          }
          return {};
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'secret');
        final repo = NextMessageRepository(fixture.client);
        addTearDown(repo.dispose);

        expect(repo.canFilterNotifications, isTrue);

        // Page 1 & 2 for replies
        final repliesPage1 = await repo.page(
          1,
          private: false,
          folder: MessageFolder.replies,
        );
        expect(repliesPage1.items.single.body, 'replies-page1');
        expect(
          fixture.requests.last.url.queryParameters['category'],
          'replies',
        );
        expect(fixture.requests.last.url.queryParameters['cursor'], isNull);

        final repliesPage2 = await repo.page(
          2,
          private: false,
          folder: MessageFolder.replies,
        );
        expect(repliesPage2.items.single.body, 'replies-cursor-replies-2');
        expect(
          fixture.requests.last.url.queryParameters['category'],
          'replies',
        );
        expect(
          fixture.requests.last.url.queryParameters['cursor'],
          'cursor-replies-2',
        );

        // Switching to likes starts fresh with its own isolated cursor
        final likesPage1 = await repo.page(
          1,
          private: false,
          folder: MessageFolder.likes,
        );
        expect(likesPage1.items.single.body, 'likes-page1');
        expect(fixture.requests.last.url.queryParameters['category'], 'likes');
        expect(fixture.requests.last.url.queryParameters['cursor'], isNull);

        final likesPage2 = await repo.page(
          2,
          private: false,
          folder: MessageFolder.likes,
        );
        expect(likesPage2.items.single.body, 'likes-cursor-likes-2');
        expect(fixture.requests.last.url.queryParameters['category'], 'likes');
        expect(
          fixture.requests.last.url.queryParameters['cursor'],
          'cursor-likes-2',
        );

        // Mentions page 2 without page 1 must fail closed rather than reuse another category cursor
        await expectLater(
          () => repo.page(2, private: false, folder: MessageFolder.mentions),
          throwsA(isA<ApiException>()),
        );

        // Verify remaining categories pass exact backend category names
        for (final folder in const [
          MessageFolder.all,
          MessageFolder.interactions,
          MessageFolder.mentions,
          MessageFolder.system,
        ]) {
          await repo.page(1, private: false, folder: folder);
          expect(
            fixture.requests.last.url.queryParameters['category'],
            folder.apiValue,
          );
        }
      },
    );

    test('decodes split unread counts in fetchUnreadCounts', () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/messages/unread') {
          return {'total': 4};
        }
        if (request.url.path == '/api/v1/messages/notifications/unread') {
          return {
            'total': 15,
            'systemUnreadCount': 3,
            'interactionsUnreadCount': 12,
            'repliesUnreadCount': 5,
            'mentionsUnreadCount': 2,
            'likesUnreadCount': 5,
          };
        }
        return {};
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final repo = NextMessageRepository(fixture.client);
      addTearDown(repo.dispose);

      final counts = await repo.fetchUnreadCounts();
      expect(counts.privateMessages, 4);
      expect(counts.notifications, 15);
      expect(counts.total, 19);
      expect(counts.systemUnreadCount, 3);
      expect(counts.interactionsUnreadCount, 12);
      expect(counts.repliesUnreadCount, 5);
      expect(counts.mentionsUnreadCount, 2);
      expect(counts.likesUnreadCount, 5);
      expect(counts.countForFolder(MessageFolder.all), 15);
      expect(counts.countForFolder(MessageFolder.system), 3);
      expect(counts.countForFolder(MessageFolder.interactions), 12);
      expect(counts.countForFolder(MessageFolder.replies), 5);
      expect(counts.countForFolder(MessageFolder.mentions), 2);
      expect(counts.countForFolder(MessageFolder.likes), 5);
    });

    test(
      'passes category on scoped mark-all-read and omits it on single mark-read',
      () async {
        final fixture = NextFixture((_) => {});
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'secret');
        final repo = NextMessageRepository(fixture.client);
        addTearDown(repo.dispose);

        await repo.markRead(folder: MessageFolder.likes);
        expect(fixture.requests.last.method, 'POST');
        expect(
          fixture.requests.last.url.path,
          '/api/v1/messages/notifications/read',
        );
        expect(fixture.requests.last.url.queryParameters['category'], 'likes');

        await repo.markRead(id: '42', folder: MessageFolder.likes);
        expect(fixture.requests.last.method, 'POST');
        expect(
          fixture.requests.last.url.path,
          '/api/v1/messages/notifications/42/read',
        );
        expect(fixture.requests.last.url.queryParameters['category'], isNull);
      },
    );

    test('loads and updates notification mute preferences', () async {
      Map<String, dynamic>? lastPutBody;
      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/messages/notifications/preferences');
        if (request.method == 'GET') {
          return {
            'muteReplies': true,
            'muteMentions': false,
            'muteLikes': true,
            'muteSystem': false,
          };
        }
        if (request.method == 'PUT') {
          lastPutBody = jsonDecode(request.body) as Map<String, dynamic>;
          return lastPutBody!;
        }
        return {};
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final repo = NextMessageRepository(fixture.client);
      addTearDown(repo.dispose);

      final loaded = await repo.fetchNotificationPreferences();
      expect(loaded.muteReplies, isTrue);
      expect(loaded.muteMentions, isFalse);
      expect(loaded.muteLikes, isTrue);
      expect(loaded.muteSystem, isFalse);

      final updated = await repo.updateNotificationPreferences(
        loaded.copyWith(muteMentions: true, muteSystem: true),
      );
      expect(lastPutBody, {
        'muteReplies': true,
        'muteMentions': true,
        'muteLikes': true,
        'muteSystem': true,
      });
      expect(updated.muteReplies, isTrue);
      expect(updated.muteMentions, isTrue);
      expect(updated.muteLikes, isTrue);
      expect(updated.muteSystem, isTrue);
    });
  });

  group('MessagesScreen notification filters and mute preferences UI', () {
    testWidgets(
      'renders category chips with split unread badges, scopes mark-all-read, and saves mute preferences',
      (tester) async {
        tester.view.physicalSize = const Size(430, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FilterableTestMessageRepository();
        final deps = testDependencies(messages: repo);
        addTearDown(deps.dispose);
        await deps.session.login('first', 'secret');

        final model = MessagesViewModel(repo, deps.session);
        model.selectPrivate(false);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true),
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

        // Category chips and split unread counts
        expect(find.text('全部'), findsOneWidget);
        expect(find.text('互动'), findsOneWidget);
        expect(find.text('回复'), findsOneWidget);
        expect(find.text('@我'), findsOneWidget);
        expect(find.text('点赞'), findsOneWidget);
        expect(find.text('系统'), findsOneWidget);
        expect(find.text('11'), findsOneWidget);
        expect(find.text('9'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(find.text('通知-all'), findsOneWidget);

        // Switch to 点赞 category
        await tester.ensureVisible(find.text('点赞'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('点赞'));
        await tester.pumpAndSettle();
        expect(repo.requestedFolders.last, MessageFolder.likes);
        expect(find.text('通知-likes'), findsOneWidget);

        // Scoped mark-all-read on 点赞
        await tester.tap(find.byTooltip('将点赞标为已读'));
        await tester.pumpAndSettle();
        expect(repo.markReadFolders.last, MessageFolder.likes);
        expect(model.unreadCountForFolder(MessageFolder.likes), 0);
        expect(model.unreadCountForFolder(MessageFolder.replies), 4);
        expect(model.unreadCountForFolder(MessageFolder.system), 2);

        // Open notification mute preferences bottom sheet
        await tester.tap(find.byTooltip('通知偏好设置'));
        await tester.pumpAndSettle();
        expect(repo.preferenceFetches, 1);
        expect(find.text('通知偏好设置'), findsOneWidget);
        expect(find.text('静音回复通知'), findsOneWidget);
        expect(find.text('静音 @提及通知'), findsOneWidget);
        expect(find.text('静音点赞通知'), findsOneWidget);
        expect(find.text('静音非关键系统通知'), findsOneWidget);
        expect(find.textContaining('不可静音'), findsOneWidget);

        // Toggle 静音回复通知 -> true
        await tester.tap(find.text('静音回复通知'));
        await tester.pumpAndSettle();
        expect(repo.savedPreferences.length, 1);
        expect(repo.savedPreferences.last.muteReplies, isTrue);
        expect(repo.savedPreferences.last.muteLikes, isTrue);
        expect(repo.savedPreferences.last.muteMentions, isFalse);
        expect(repo.savedPreferences.last.muteSystem, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
