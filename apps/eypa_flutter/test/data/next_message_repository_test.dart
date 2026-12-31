import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  group('NextMessageRepository like notification decoding', () {
    test(
      'decodes ARTICLE_LIKE notifications with and without articleTitle',
      () async {
        final queries = <Map<String, String>>[];
        final fixture = NextFixture((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/messages/notifications');
          queries.add(request.url.queryParameters);
          return {
            'list': [
              {
                'id': '4001',
                'type': 'ARTICLE_LIKE',
                'targetType': 'ARTICLE',
                'targetId': '45',
                'read': false,
                'createdAt': '2026-12-31T08:00:00Z',
                'actorAvatar': '/api/v1/media/10/content',
                'payload': {
                  'articleTitle': '星空下的独奏',
                  'articleType': 'MUSIC',
                  'actorName': '小马粉丝',
                },
              },
              {
                'id': '4002',
                'type': 'ARTICLE_LIKE',
                'targetType': 'ARTICLE',
                'targetId': '46',
                'read': true,
                'createdAt': '2026-12-31T08:05:00Z',
                'payload': {
                  'articleTitle': '',
                  'articleType': 'LITERATURE',
                  'actorName': '热心读者',
                },
              },
            ],
            'hasMore': false,
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();
        final repo = NextMessageRepository(fixture.client);
        addTearDown(repo.dispose);

        final slice = await repo.page(
          1,
          private: false,
          folder: MessageFolder.likes,
        );
        expect(queries.single['category'], 'likes');
        expect(slice.items, hasLength(2));

        final withTitle = slice.items[0];
        expect(withTitle.id, '4001');
        expect(withTitle.title, '小马粉丝 · 星空下的独奏');
        expect(withTitle.body, '赞了你的作品《星空下的独奏》');
        expect(withTitle.targetKind, NotificationTargetKind.article);
        expect(withTitle.targetId, 45);
        expect(withTitle.avatar, '/api/v1/media/10/content');
        expect(withTitle.unread, isTrue);

        final withoutTitle = slice.items[1];
        expect(withoutTitle.id, '4002');
        expect(withoutTitle.title, '热心读者');
        expect(withoutTitle.body, '赞了你的作品');
        expect(withoutTitle.targetKind, NotificationTargetKind.article);
        expect(withoutTitle.targetId, 46);
        expect(withoutTitle.unread, isFalse);
      },
    );

    test(
      'decodes ARTICLE_COMMENT_LIKE notifications with and without excerpt',
      () async {
        final fixture = NextFixture((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/messages/notifications');
          return {
            'list': [
              {
                'id': '4101',
                'type': 'ARTICLE_COMMENT_LIKE',
                'targetType': 'ARTICLE',
                'targetId': '45',
                'read': false,
                'createdAt': '2026-12-31T08:10:00Z',
                'payload': {
                  'articleTitle': '星空下的独奏',
                  'articleType': 'MUSIC',
                  'commentId': '301',
                  'excerpt': '<p>旋律太棒了</p>',
                  'actorName': '小马粉丝',
                },
              },
              {
                'id': '4102',
                'type': 'ARTICLE_COMMENT_LIKE',
                'targetType': 'ARTICLE',
                'targetId': '45',
                'read': false,
                'createdAt': '2026-12-31T08:15:00Z',
                'payload': {
                  'articleTitle': '星空下的独奏',
                  'articleType': 'MUSIC',
                  'commentId': '302',
                  'excerpt': '   ',
                  'actorName': '听众甲',
                },
              },
            ],
            'hasMore': false,
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();
        final repo = NextMessageRepository(fixture.client);
        addTearDown(repo.dispose);

        final slice = await repo.page(
          1,
          private: false,
          folder: MessageFolder.likes,
        );
        expect(slice.items, hasLength(2));

        final withExcerpt = slice.items[0];
        expect(withExcerpt.id, '4101');
        expect(withExcerpt.title, '小马粉丝 · 星空下的独奏');
        expect(withExcerpt.body, '赞了你的评论：旋律太棒了');
        expect(withExcerpt.targetKind, NotificationTargetKind.article);
        expect(withExcerpt.targetId, 45);
        expect(withExcerpt.unread, isTrue);

        final emptyExcerpt = slice.items[1];
        expect(emptyExcerpt.id, '4102');
        expect(emptyExcerpt.title, '听众甲 · 星空下的独奏');
        expect(emptyExcerpt.body, '赞了你的评论');
        expect(emptyExcerpt.targetKind, NotificationTargetKind.article);
        expect(emptyExcerpt.targetId, 45);
      },
    );

    test(
      'decodes realtime ARTICLE_LIKE and ARTICLE_COMMENT_LIKE push notifications',
      () async {
        final fixture = NextFixture((_) => {'ticket': 'ticket'});
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'password');
        final socket = SocketFixture(echo: false);
        final connection = NextMessageConnection(
          fixture.client,
          connect: (_) async => socket,
          timeout: const Duration(seconds: 20),
        );
        final repo = NextMessageRepository(
          fixture.client,
          connection: connection,
        );
        addTearDown(repo.dispose);

        final events = <MessageEvent>[];
        final sub = repo.events.listen(events.add);
        addTearDown(sub.cancel);

        repo.setForeground(true);
        await waitForMessageCondition(
          () => repo.connectionState == MessageConnectionState.connected,
        );

        socket.message('notifications', {
          'id': '4201',
          'type': 'ARTICLE_LIKE',
          'targetType': 'ARTICLE',
          'targetId': '45',
          'read': false,
          'createdAt': '2026-12-31T08:20:00Z',
          'payload': {
            'articleTitle': '星空下的独奏',
            'articleType': 'MUSIC',
            'actorName': '小马粉丝',
          },
        });
        socket.message('notifications', {
          'id': '4202',
          'type': 'ARTICLE_COMMENT_LIKE',
          'targetType': 'ARTICLE',
          'targetId': '45',
          'read': false,
          'createdAt': '2026-12-31T08:21:00Z',
          'payload': {
            'articleTitle': '星空下的独奏',
            'articleType': 'MUSIC',
            'commentId': '301',
            'excerpt': '旋律太棒了',
            'actorName': '小马粉丝',
          },
        });

        await waitForMessageCondition(
          () => events.whereType<NotificationArrived>().length == 2,
        );
        final arrived = events.whereType<NotificationArrived>().toList();

        expect(arrived[0].notification.id, '4201');
        expect(arrived[0].notification.title, '小马粉丝 · 星空下的独奏');
        expect(arrived[0].notification.body, '赞了你的作品《星空下的独奏》');
        expect(
          arrived[0].notification.targetKind,
          NotificationTargetKind.article,
        );
        expect(arrived[0].notification.targetId, 45);

        expect(arrived[1].notification.id, '4202');
        expect(arrived[1].notification.title, '小马粉丝 · 星空下的独奏');
        expect(arrived[1].notification.body, '赞了你的评论：旋律太棒了');
        expect(
          arrived[1].notification.targetKind,
          NotificationTargetKind.article,
        );
        expect(arrived[1].notification.targetId, 45);
      },
    );
  });
}
