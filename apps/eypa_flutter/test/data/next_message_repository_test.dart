import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/resource.dart';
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
        expect(arrived[1].notification.targetResourceKind, ResourceKind.music);
        expect(arrived[1].notification.targetCommentId, 301);
      },
    );
  });

  group(
    'NextMessageRepository commerce, after-sale, merchant, withdrawal, and review decoding',
    () {
      test(
        'formats ORDER_* and AFTER_SALE_* notices and routes buyer after-sale notices to afterSale with order fallback',
        () async {
          final fixture = NextFixture((_) {
            return {
              'list': [
                {
                  'id': '5001',
                  'type': 'ORDER_SHIPPED',
                  'targetType': 'ORDER',
                  'targetId': '801',
                  'read': false,
                  'createdAt': '2026-12-31T08:00:00Z',
                  'payload': {
                    'orderNo': 'ORD-801',
                    'carrier': '顺丰速运',
                    'trackingNo': 'SF123456',
                  },
                },
                {
                  'id': '5002',
                  'type': 'ORDER_PAYMENT_UNAPPLIED',
                  'targetType': 'ORDER',
                  'targetId': '802',
                  'read': false,
                  'createdAt': '2026-12-31T08:01:00Z',
                  'payload': {
                    'orderNo': 'ORD-802',
                    'amount': '88.50',
                    'tradeNo': 'PAY-999',
                  },
                },
                {
                  'id': '5003',
                  'type': 'AFTER_SALE_APPROVED',
                  'targetType': 'ORDER',
                  'targetId': '803',
                  'read': false,
                  'createdAt': '2026-12-31T08:02:00Z',
                  'payload': {'orderNo': 'ORD-803', 'afterSaleId': '901'},
                },
                {
                  'id': '5004',
                  'type': 'AFTER_SALE_REJECTED',
                  'targetType': 'ORDER',
                  'targetId': '804',
                  'read': false,
                  'createdAt': '2026-12-31T08:03:00Z',
                  'payload': {
                    'orderNo': 'ORD-804',
                    'afterSaleId': '902',
                    'note': '商品已拆封影响二次销售',
                  },
                },
                {
                  'id': '5005',
                  'type': 'AFTER_SALE_CLOSED',
                  'targetType': 'ORDER',
                  'targetId': '805',
                  'read': true,
                  'createdAt': '2026-12-31T08:04:00Z',
                  'payload': {'orderNo': 'ORD-805', 'note': '逾期未寄回'},
                },
                {
                  'id': '5006',
                  'type': 'ORDER_REFUNDED',
                  'targetType': 'ORDER',
                  'targetId': '806',
                  'read': false,
                  'createdAt': '2026-12-31T08:05:00Z',
                  'payload': {
                    'orderNo': 'ORD-806',
                    'afterSaleId': '906',
                    'points': '320',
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
            folder: MessageFolder.system,
          );
          expect(slice.items, hasLength(6));

          final shipped = slice.items[0];
          expect(shipped.title, '订单已发货');
          expect(shipped.body, contains('订单号 ORD-801'));
          expect(shipped.body, contains('物流：顺丰速运 SF123456'));
          expect(shipped.targetKind, NotificationTargetKind.order);
          expect(shipped.targetId, 801);

          final unapplied = slice.items[1];
          expect(unapplied.title, '付款未入账提醒');
          expect(unapplied.body, contains('金额：¥88.50'));
          expect(unapplied.body, contains('支付流水号：PAY-999'));
          expect(unapplied.targetKind, NotificationTargetKind.order);
          expect(unapplied.targetId, 802);

          final approved = slice.items[2];
          expect(approved.title, '售后申请已通过');
          expect(approved.body, contains('订单号 ORD-803'));
          expect(approved.targetKind, NotificationTargetKind.afterSale);
          expect(approved.targetId, 901);

          final rejected = slice.items[3];
          expect(rejected.title, '售后申请被拒绝');
          expect(rejected.body, contains('拒绝原因：商品已拆封影响二次销售'));
          expect(rejected.targetKind, NotificationTargetKind.afterSale);
          expect(rejected.targetId, 902);

          // Missing afterSaleId falls back to order detail.
          final closedFallback = slice.items[4];
          expect(closedFallback.title, '售后已关闭');
          expect(closedFallback.body, contains('说明：逾期未寄回'));
          expect(closedFallback.targetKind, NotificationTargetKind.order);
          expect(closedFallback.targetId, 805);

          final refundedPoints = slice.items[5];
          expect(refundedPoints.title, '售后退款已退回');
          expect(refundedPoints.body, contains('积分：320'));
          expect(refundedPoints.targetKind, NotificationTargetKind.afterSale);
          expect(refundedPoints.targetId, 906);
        },
      );

      test(
        'formats MERCHANT_* and WITHDRAWAL_* notices and sets targetKind to none',
        () async {
          final fixture = NextFixture((_) {
            return {
              'list': [
                {
                  'id': '5101',
                  'type': 'MERCHANT_ORDER_PAID',
                  'targetType': 'ORDER',
                  'targetId': '811',
                  'read': false,
                  'createdAt': '2026-12-31T08:10:00Z',
                  'payload': {'orderNo': 'ORD-811'},
                },
                {
                  'id': '5102',
                  'type': 'MERCHANT_AFTER_SALE_RETURN_SHIPPED',
                  'targetType': 'ORDER',
                  'targetId': '812',
                  'read': false,
                  'createdAt': '2026-12-31T08:11:00Z',
                  'payload': {
                    'orderNo': 'ORD-812',
                    'afterSaleId': '912',
                    'carrier': '中通快递',
                    'trackingNo': 'ZT888',
                  },
                },
                {
                  'id': '5103',
                  'type': 'MERCHANT_WITHDRAWAL_PAID',
                  'targetType': 'WITHDRAWAL',
                  'targetId': '701',
                  'read': false,
                  'createdAt': '2026-12-31T08:12:00Z',
                  'payload': {
                    'withdrawalNo': 'WD-701',
                    'amount': '500.00',
                    'paymentReference': 'BANK-REF-1',
                  },
                },
                {
                  'id': '5104',
                  'type': 'MERCHANT_WITHDRAWAL_REJECTED',
                  'targetType': 'WITHDRAWAL',
                  'targetId': '702',
                  'read': false,
                  'createdAt': '2026-12-31T08:13:00Z',
                  'payload': {
                    'withdrawalNo': 'WD-702',
                    'amount': '200.00',
                    'reason': '收款账号信息有误',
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
            folder: MessageFolder.system,
          );
          expect(slice.items, hasLength(4));

          expect(slice.items[0].title, '新订单已付款');
          expect(slice.items[0].body, contains('订单号 ORD-811'));
          expect(slice.items[0].targetKind, NotificationTargetKind.none);

          expect(slice.items[1].title, '买家已寄回退货');
          expect(slice.items[1].body, contains('物流：中通快递 ZT888'));
          expect(slice.items[1].targetKind, NotificationTargetKind.none);

          expect(slice.items[2].title, '提现已打款');
          expect(slice.items[2].body, contains('提现单号 WD-701'));
          expect(slice.items[2].body, contains('金额：¥500.00'));
          expect(slice.items[2].body, contains('打款流水号：BANK-REF-1'));
          expect(slice.items[2].targetKind, NotificationTargetKind.none);

          expect(slice.items[3].title, '提现申请被驳回');
          expect(slice.items[3].body, contains('驳回原因：收款账号信息有误'));
          expect(slice.items[3].targetKind, NotificationTargetKind.none);
        },
      );

      test(
        'formats CONTENT_* review notices, suppresses routing for CONTENT_DELETED, and preserves ResourceKind + commentId',
        () async {
          final fixture = NextFixture((_) {
            return {
              'list': [
                {
                  'id': '5201',
                  'type': 'CONTENT_APPROVED',
                  'targetType': 'ARTICLE',
                  'targetId': '45',
                  'read': false,
                  'createdAt': '2026-12-31T08:20:00Z',
                  'payload': {'title': '星空下的独奏', 'articleType': 'MUSIC'},
                },
                {
                  'id': '5202',
                  'type': 'CONTENT_REJECTED',
                  'targetType': 'ARTICLE',
                  'targetId': '46',
                  'read': false,
                  'createdAt': '2026-12-31T08:21:00Z',
                  'payload': {
                    'title': '未完成曲目',
                    'articleType': 'VIDEO',
                    'reason': '封面清晰度不足',
                  },
                },
                {
                  'id': '5203',
                  'type': 'CONTENT_TAKEN_DOWN',
                  'targetType': 'ARTICLE',
                  'targetId': '47',
                  'read': false,
                  'createdAt': '2026-12-31T08:22:00Z',
                  'payload': {
                    'title': '测试画集',
                    'articleType': 'GALLERY',
                    'reason': '需补充来源说明',
                  },
                },
                {
                  'id': '5204',
                  'type': 'CONTENT_DELETED',
                  'targetType': 'ARTICLE',
                  'targetId': '48',
                  'read': false,
                  'createdAt': '2026-12-31T08:23:00Z',
                  'payload': {
                    'title': '违规作品',
                    'articleType': 'GAME',
                    'reason': '违反社区规范',
                  },
                },
                {
                  'id': '5205',
                  'type': 'COMMENT_DELETED',
                  'targetType': 'ARTICLE',
                  'targetId': '49',
                  'read': false,
                  'createdAt': '2026-12-31T08:24:00Z',
                  'payload': {
                    'articleTitle': '讨论帖',
                    'articleType': 'MUSIC',
                    'commentId': '777',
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
            folder: MessageFolder.system,
          );
          expect(slice.items, hasLength(5));

          expect(slice.items[0].title, '作品审核通过 · 星空下的独奏');
          expect(slice.items[0].body, '你的作品已通过审核，已经公开');
          expect(slice.items[0].targetKind, NotificationTargetKind.article);
          expect(slice.items[0].targetResourceKind, ResourceKind.music);

          expect(slice.items[1].title, '作品未通过审核 · 未完成曲目');
          expect(slice.items[1].body, contains('原因：封面清晰度不足'));
          expect(slice.items[1].targetKind, NotificationTargetKind.article);
          expect(slice.items[1].targetResourceKind, ResourceKind.video);

          expect(slice.items[2].title, '作品已被下架退回 · 测试画集');
          expect(slice.items[2].body, contains('原因：需补充来源说明'));
          expect(slice.items[2].targetKind, NotificationTargetKind.article);
          expect(slice.items[2].targetResourceKind, ResourceKind.gallery);

          expect(slice.items[3].title, '作品已被删除 · 违规作品');
          expect(slice.items[3].body, contains('原因：违反社区规范'));
          expect(slice.items[3].targetKind, NotificationTargetKind.none);

          // COMMENT_DELETED navigates back to article but drops deleted commentId.
          expect(slice.items[4].title, '评论已被删除 · 讨论帖');
          expect(slice.items[4].body, '你的评论已被管理员删除');
          expect(slice.items[4].targetKind, NotificationTargetKind.article);
          expect(slice.items[4].targetResourceKind, ResourceKind.music);
          expect(slice.items[4].targetCommentId, isNull);
        },
      );
    },
  );

  group('NextMessageRepository forum and comment notification formatting', () {
    test(
      'formats all 9 forum lifecycle and governance notification types via REST',
      () async {
        final fixture = NextFixture((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/messages/notifications');
          return {
            'list': [
              {
                'id': '6001',
                'type': 'FORUM_TOPIC_APPROVED',
                'targetType': 'TOPIC',
                'targetId': '101',
                'read': false,
                'createdAt': '2026-12-31T09:00:00Z',
                'payload': {'topicTitle': '新手作曲指南'},
              },
              {
                'id': '6002',
                'type': 'FORUM_TOPIC_REJECTED',
                'targetType': 'TOPIC',
                'targetId': '102',
                'read': false,
                'createdAt': '2026-12-31T09:01:00Z',
                'payload': {
                  'topicTitle': '转载合集',
                  'reason': '<p>请补充\n  原始出处</p>',
                },
              },
              {
                'id': '6003',
                'type': 'FORUM_TOPIC_REJECTED',
                'targetType': 'TOPIC',
                'targetId': '103',
                'read': false,
                'createdAt': '2026-12-31T09:02:00Z',
                'payload': {'topicTitle': '草稿测试', 'reason': '   '},
              },
              {
                'id': '6004',
                'type': 'FORUM_TOPIC_FEATURED',
                'targetType': 'TOPIC',
                'targetId': '104',
                'read': false,
                'createdAt': '2026-12-31T09:03:00Z',
                'payload': {'topicTitle': '年度同人音乐盘点'},
              },
              {
                'id': '6005',
                'type': 'FORUM_TOPIC_MOVED',
                'targetType': 'TOPIC',
                'targetId': '105',
                'read': false,
                'createdAt': '2026-12-31T09:04:00Z',
                'payload': {
                  'topicTitle': '求助混音插件',
                  'boardName': '<b>音乐</b>  交流区',
                },
              },
              {
                'id': '6006',
                'type': 'FORUM_TOPIC_MOVED',
                'targetType': 'TOPIC',
                'targetId': '106',
                'read': false,
                'createdAt': '2026-12-31T09:05:00Z',
                'payload': {'topicTitle': '旧帖归档', 'boardName': ''},
              },
              {
                'id': '6007',
                'type': 'FORUM_ACCEPT',
                'targetType': 'TOPIC',
                'targetId': '107',
                'read': false,
                'createdAt': '2026-12-31T09:06:00Z',
                'payload': {'topicTitle': '如何配置音频采样率'},
              },
              {
                'id': '6008',
                'type': 'FORUM_TOPIC_SCORED',
                'targetType': 'TOPIC',
                'targetId': '108',
                'read': false,
                'createdAt': '2026-12-31T09:07:00Z',
                'payload': {'topicTitle': '原创编曲分享'},
              },
              {
                'id': '6009',
                'type': 'FORUM_REPLY_HIGHLIGHTED',
                'targetType': 'TOPIC',
                'targetId': '109',
                'read': false,
                'createdAt': '2026-12-31T09:08:00Z',
                'payload': {'topicTitle': '社区活动征集'},
              },
              {
                'id': '6010',
                'type': 'FORUM_MODERATOR_APPROVED',
                'targetType': 'BOARD',
                'targetId': '12',
                'actorId': null,
                'read': false,
                'createdAt': '2026-12-31T09:09:00Z',
                'payload': {'title': '同人音乐区', 'reason': '长期活跃且经验丰富'},
              },
              {
                'id': '6011',
                'type': 'FORUM_MODERATOR_APPROVED',
                'targetType': 'BOARD',
                'targetId': '13',
                'actorId': null,
                'read': true,
                'createdAt': '2026-12-31T09:10:00Z',
                'payload': {'title': '绘画交流区'},
              },
              {
                'id': '6012',
                'type': 'FORUM_MODERATOR_REJECTED',
                'targetType': 'BOARD',
                'targetId': '14',
                'actorId': null,
                'read': false,
                'createdAt': '2026-12-31T09:11:00Z',
                'payload': {'title': '综合讨论区', 'reason': '<p>近期在线时间不足</p>'},
              },
              {
                'id': '6013',
                'type': 'FORUM_MODERATOR_REJECTED',
                'targetType': 'BOARD',
                'targetId': '15',
                'actorId': null,
                'read': false,
                'createdAt': '2026-12-31T09:12:00Z',
                'payload': {'title': '文学创作区', 'reason': ''},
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
          folder: MessageFolder.system,
        );
        expect(slice.items, hasLength(13));

        expect(slice.items[0].title, '帖子审核通过 · 新手作曲指南');
        expect(slice.items[0].body, '你的帖子已通过审核，已经公开');
        expect(slice.items[0].targetKind, NotificationTargetKind.topic);
        expect(slice.items[0].targetId, 101);

        expect(slice.items[1].title, '帖子未通过审核 · 转载合集');
        expect(slice.items[1].body, '你的帖子未通过审核，修改后可以重新提交 · 原因：请补充 原始出处');
        expect(slice.items[1].targetKind, NotificationTargetKind.topic);

        expect(slice.items[2].title, '帖子未通过审核 · 草稿测试');
        expect(slice.items[2].body, '你的帖子未通过审核，修改后可以重新提交');
        expect(slice.items[2].body, isNot(contains('原因：')));

        expect(slice.items[3].title, '帖子已被设为精华 · 年度同人音乐盘点');
        expect(slice.items[3].body, '你的帖子已被设为精华');
        expect(slice.items[3].targetKind, NotificationTargetKind.topic);

        expect(slice.items[4].title, '帖子已被移动板块 · 求助混音插件');
        expect(slice.items[4].body, '你的帖子已被移动至「音乐 交流区」板块');
        expect(slice.items[4].targetKind, NotificationTargetKind.topic);

        expect(slice.items[5].title, '帖子已被移动板块 · 旧帖归档');
        expect(slice.items[5].body, '你的帖子已被移动至其他板块');

        expect(slice.items[6].title, '回复已被采纳 · 如何配置音频采样率');
        expect(slice.items[6].body, '你的回复已被采纳为最佳答案');
        expect(slice.items[6].targetKind, NotificationTargetKind.topic);

        expect(slice.items[7].title, '帖子收到评分 · 原创编曲分享');
        expect(slice.items[7].body, '你的帖子收到了新的评分');
        expect(slice.items[7].targetKind, NotificationTargetKind.topic);

        expect(slice.items[8].title, '回复已被高亮 · 社区活动征集');
        expect(slice.items[8].body, '你的回复已被设为高亮');
        expect(slice.items[8].targetKind, NotificationTargetKind.topic);

        expect(slice.items[9].title, '版主申请已通过 · 同人音乐区');
        expect(slice.items[9].body, '你申请成为「同人音乐区」版主已通过 · 原因：长期活跃且经验丰富');
        expect(slice.items[9].targetKind, NotificationTargetKind.none);

        expect(slice.items[10].title, '版主申请已通过 · 绘画交流区');
        expect(slice.items[10].body, '你申请成为「绘画交流区」版主已通过');
        expect(slice.items[10].body, isNot(contains('原因：')));

        expect(slice.items[11].title, '版主申请未通过 · 综合讨论区');
        expect(slice.items[11].body, '你申请成为「综合讨论区」版主未通过 · 原因：近期在线时间不足');
        expect(slice.items[11].targetKind, NotificationTargetKind.none);

        expect(slice.items[12].title, '版主申请未通过 · 文学创作区');
        expect(slice.items[12].body, '你申请成为「文学创作区」版主未通过');
        expect(slice.items[12].body, isNot(contains('原因：')));
      },
    );

    test(
      'formats FORUM_REPLY_LIKE with sanitized excerpt and blank fallback',
      () async {
        final fixture = NextFixture((_) {
          return {
            'list': [
              {
                'id': '6101',
                'type': 'FORUM_REPLY_LIKE',
                'targetType': 'TOPIC',
                'targetId': '201',
                'read': false,
                'createdAt': '2026-12-31T09:20:00Z',
                'payload': {
                  'topicTitle': '编曲技巧交流',
                  'actorName': '音游玩家',
                  'excerpt': '<p>这个和弦进行\n  太好听了 [g=pony/pp_smile.gif]</p>',
                },
              },
              {
                'id': '6102',
                'type': 'FORUM_REPLY_LIKE',
                'targetType': 'TOPIC',
                'targetId': '202',
                'read': false,
                'createdAt': '2026-12-31T09:21:00Z',
                'payload': {
                  'topicTitle': '编曲技巧交流',
                  'actorName': '路人甲',
                  'excerpt': '<p>   </p>',
                },
              },
              {
                'id': '6103',
                'type': 'FORUM_REPLY_LIKE',
                'targetType': 'TOPIC',
                'targetId': '203',
                'read': true,
                'createdAt': '2026-12-31T09:22:00Z',
                'payload': {},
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
        expect(slice.items, hasLength(3));

        expect(slice.items[0].title, '音游玩家 · 编曲技巧交流');
        expect(slice.items[0].body, '赞了你的回复：这个和弦进行 太好听了 [表情]');
        expect(slice.items[0].targetKind, NotificationTargetKind.topic);
        expect(slice.items[0].targetId, 201);

        expect(slice.items[1].title, '路人甲 · 编曲技巧交流');
        expect(slice.items[1].body, '赞了你的回复');
        expect(slice.items[1].targetKind, NotificationTargetKind.topic);

        expect(slice.items[2].title, '回复收到点赞');
        expect(slice.items[2].body, '赞了你的回复');
      },
    );

    test(
      'formats COMMENT_DELETED preserving both reason and excerpt while keeping article routing and null commentId',
      () async {
        final fixture = NextFixture((_) {
          return {
            'list': [
              {
                'id': '6201',
                'type': 'COMMENT_DELETED',
                'targetType': 'ARTICLE',
                'targetId': '301',
                'actorId': null,
                'read': false,
                'createdAt': '2026-12-31T09:30:00Z',
                'payload': {
                  'title': '星空下的独奏',
                  'articleType': 'MUSIC',
                  'commentId': '9001',
                  'reason': '<b>包含广告引流</b>',
                  'excerpt': '<p>点击链接\n  免费领取</p>',
                },
              },
              {
                'id': '6202',
                'type': 'COMMENT_DELETED',
                'targetType': 'ARTICLE',
                'targetId': '302',
                'actorId': null,
                'read': false,
                'createdAt': '2026-12-31T09:31:00Z',
                'payload': {
                  'title': '画集赏析',
                  'articleType': 'GALLERY',
                  'commentId': '9002',
                  'reason': '违反社区友善规范',
                },
              },
              {
                'id': '6203',
                'type': 'COMMENT_DELETED',
                'targetType': 'ARTICLE',
                'targetId': '303',
                'actorId': null,
                'read': false,
                'createdAt': '2026-12-31T09:32:00Z',
                'payload': {
                  'title': '游戏评测',
                  'articleType': 'GAME',
                  'commentId': '9003',
                  'excerpt': '剧透内容',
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
          folder: MessageFolder.system,
        );
        expect(slice.items, hasLength(3));

        final both = slice.items[0];
        expect(both.title, '评论已被删除 · 星空下的独奏');
        expect(both.body, '你的评论已被管理员删除 · 原因：包含广告引流 · 评论内容：点击链接 免费领取');
        expect(both.targetKind, NotificationTargetKind.article);
        expect(both.targetId, 301);
        expect(both.targetResourceKind, ResourceKind.music);
        expect(both.targetCommentId, isNull);

        final reasonOnly = slice.items[1];
        expect(reasonOnly.title, '评论已被删除 · 画集赏析');
        expect(reasonOnly.body, '你的评论已被管理员删除 · 原因：违反社区友善规范');
        expect(reasonOnly.targetKind, NotificationTargetKind.article);
        expect(reasonOnly.targetResourceKind, ResourceKind.gallery);
        expect(reasonOnly.targetCommentId, isNull);

        final excerptOnly = slice.items[2];
        expect(excerptOnly.title, '评论已被删除 · 游戏评测');
        expect(excerptOnly.body, '你的评论已被管理员删除 · 评论内容：剧透内容');
        expect(excerptOnly.targetKind, NotificationTargetKind.article);
        expect(excerptOnly.targetResourceKind, ResourceKind.game);
        expect(excerptOnly.targetCommentId, isNull);
      },
    );

    test(
      'formats all 11 forum and comment types plus unknown empty-payload fallback via realtime socket stream',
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

        final pushItems = <Map<String, Object?>>[
          {
            'id': '7001',
            'type': 'FORUM_TOPIC_APPROVED',
            'targetType': 'TOPIC',
            'targetId': '401',
            'read': false,
            'createdAt': '2026-12-31T10:00:00Z',
            'payload': {'topicTitle': '实时帖1'},
          },
          {
            'id': '7002',
            'type': 'FORUM_TOPIC_REJECTED',
            'targetType': 'TOPIC',
            'targetId': '402',
            'read': false,
            'createdAt': '2026-12-31T10:01:00Z',
            'payload': {'topicTitle': '实时帖2', 'reason': '标题不清晰'},
          },
          {
            'id': '7003',
            'type': 'FORUM_TOPIC_FEATURED',
            'targetType': 'TOPIC',
            'targetId': '403',
            'read': false,
            'createdAt': '2026-12-31T10:02:00Z',
            'payload': {'topicTitle': '实时帖3'},
          },
          {
            'id': '7004',
            'type': 'FORUM_TOPIC_MOVED',
            'targetType': 'TOPIC',
            'targetId': '404',
            'read': false,
            'createdAt': '2026-12-31T10:03:00Z',
            'payload': {'topicTitle': '实时帖4', 'boardName': '问答求助'},
          },
          {
            'id': '7005',
            'type': 'FORUM_ACCEPT',
            'targetType': 'TOPIC',
            'targetId': '405',
            'read': false,
            'createdAt': '2026-12-31T10:04:00Z',
            'payload': {'topicTitle': '实时帖5'},
          },
          {
            'id': '7006',
            'type': 'FORUM_TOPIC_SCORED',
            'targetType': 'TOPIC',
            'targetId': '406',
            'read': false,
            'createdAt': '2026-12-31T10:05:00Z',
            'payload': {'topicTitle': '实时帖6'},
          },
          {
            'id': '7007',
            'type': 'FORUM_REPLY_HIGHLIGHTED',
            'targetType': 'TOPIC',
            'targetId': '407',
            'read': false,
            'createdAt': '2026-12-31T10:06:00Z',
            'payload': {'topicTitle': '实时帖7'},
          },
          {
            'id': '7008',
            'type': 'FORUM_MODERATOR_APPROVED',
            'targetType': 'BOARD',
            'targetId': '21',
            'actorId': null,
            'read': false,
            'createdAt': '2026-12-31T10:07:00Z',
            'payload': {'title': '音乐板块', 'reason': '欢迎加入'},
          },
          {
            'id': '7009',
            'type': 'FORUM_MODERATOR_REJECTED',
            'targetType': 'BOARD',
            'targetId': '22',
            'actorId': null,
            'read': false,
            'createdAt': '2026-12-31T10:08:00Z',
            'payload': {'title': '视频板块'},
          },
          {
            'id': '7010',
            'type': 'FORUM_REPLY_LIKE',
            'targetType': 'TOPIC',
            'targetId': '410',
            'read': false,
            'createdAt': '2026-12-31T10:09:00Z',
            'payload': {
              'topicTitle': '实时帖10',
              'actorName': '社区成员',
              'excerpt': '写得很清楚',
            },
          },
          {
            'id': '7011',
            'type': 'COMMENT_DELETED',
            'targetType': 'ARTICLE',
            'targetId': '511',
            'actorId': null,
            'read': false,
            'createdAt': '2026-12-31T10:10:00Z',
            'payload': {
              'title': '实时作品',
              'articleType': 'VIDEO',
              'commentId': '999',
              'reason': '刷屏内容',
              'excerpt': '重复评论',
            },
          },
          {
            'id': '7012',
            'type': 'FUTURE_UNKNOWN_EVENT',
            'targetType': 'UNKNOWN',
            'targetId': '0',
            'read': false,
            'createdAt': '2026-12-31T10:11:00Z',
            'payload': <String, Object?>{},
          },
        ];

        for (final item in pushItems) {
          socket.message('notifications', item);
        }

        await waitForMessageCondition(
          () => events.whereType<NotificationArrived>().length == 12,
        );
        final arrived = events
            .whereType<NotificationArrived>()
            .map((e) => e.notification)
            .toList();

        expect(arrived[0].title, '帖子审核通过 · 实时帖1');
        expect(arrived[0].body, '你的帖子已通过审核，已经公开');
        expect(arrived[1].title, '帖子未通过审核 · 实时帖2');
        expect(arrived[1].body, '你的帖子未通过审核，修改后可以重新提交 · 原因：标题不清晰');
        expect(arrived[2].title, '帖子已被设为精华 · 实时帖3');
        expect(arrived[2].body, '你的帖子已被设为精华');
        expect(arrived[3].title, '帖子已被移动板块 · 实时帖4');
        expect(arrived[3].body, '你的帖子已被移动至「问答求助」板块');
        expect(arrived[4].title, '回复已被采纳 · 实时帖5');
        expect(arrived[4].body, '你的回复已被采纳为最佳答案');
        expect(arrived[5].title, '帖子收到评分 · 实时帖6');
        expect(arrived[5].body, '你的帖子收到了新的评分');
        expect(arrived[6].title, '回复已被高亮 · 实时帖7');
        expect(arrived[6].body, '你的回复已被设为高亮');
        expect(arrived[7].title, '版主申请已通过 · 音乐板块');
        expect(arrived[7].body, '你申请成为「音乐板块」版主已通过 · 原因：欢迎加入');
        expect(arrived[8].title, '版主申请未通过 · 视频板块');
        expect(arrived[8].body, '你申请成为「视频板块」版主未通过');
        expect(arrived[9].title, '社区成员 · 实时帖10');
        expect(arrived[9].body, '赞了你的回复：写得很清楚');
        expect(arrived[9].targetKind, NotificationTargetKind.topic);
        expect(arrived[10].title, '评论已被删除 · 实时作品');
        expect(arrived[10].body, '你的评论已被管理员删除 · 原因：刷屏内容 · 评论内容：重复评论');
        expect(arrived[10].targetKind, NotificationTargetKind.article);
        expect(arrived[10].targetResourceKind, ResourceKind.video);
        expect(arrived[10].targetCommentId, isNull);

        // Unknown future type with empty payload still renders non-empty fallback.
        expect(arrived[11].title, '社区通知');
        expect(arrived[11].body, '请查看通知详情');
      },
    );
  });
}
