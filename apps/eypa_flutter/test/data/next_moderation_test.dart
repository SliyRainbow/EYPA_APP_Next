import 'dart:async';
import 'dart:convert';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_profile_repository.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/moderation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';

void main() {
  group('NextProfileRepository moderation APIs', () {
    test(
      'myReports decodes paginated report items and passes status filter',
      () async {
        final queries = <Map<String, String>>[];
        final fixture = NextFixture((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/moderation/reports/mine');
          queries.add(request.url.queryParameters);
          return {
            'content': [
              {
                'id': '9001',
                'targetType': 'COMMENT',
                'targetId': '4021',
                'targetExcerpt': '这是一条<b>违规评论</b>',
                'targetLink': '/articles/101#comment-4021',
                'targetMissing': false,
                'reason': 'SPAM',
                'detail': '持续刷广告',
                'status': 'RESOLVED',
                'handleNote': '已清理相关评论',
                'createdAt': '2026-12-28T06:20:00Z',
                'handledAt': '2026-12-28T07:05:00Z',
              },
              {
                'id': '9002',
                'targetType': 'TOPIC',
                'targetId': '518',
                'targetExcerpt': '',
                'targetLink': '',
                'targetMissing': true,
                'reason': 'ABUSE',
                'detail': '',
                'status': 'OPEN',
                'handleNote': null,
                'createdAt': '2026-12-29T01:10:00Z',
                'handledAt': null,
              },
            ],
            'last': false,
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();
        final repo = NextProfileRepository(fixture.client);

        final page1 = await repo.myReports(
          1,
          status: ModerationReportStatus.resolved,
          size: 20,
        );
        expect(queries.single, {
          'page': '1',
          'size': '20',
          'status': 'RESOLVED',
        });
        expect(page1.hasMore, isTrue);
        expect(page1.items, hasLength(2));

        final first = page1.items.first;
        expect(first.id, '9001');
        expect(first.targetType, 'COMMENT');
        expect(first.targetTypeLabel, '评论');
        expect(first.targetId, '4021');
        expect(first.targetExcerpt, '这是一条违规评论');
        expect(first.targetLink, '/articles/101#comment-4021');
        expect(first.targetMissing, isFalse);
        expect(first.reason, 'SPAM');
        expect(first.reasonLabel, '垃圾广告');
        expect(first.detail, '持续刷广告');
        expect(first.status, ModerationReportStatus.resolved);
        expect(first.handleNote, '已清理相关评论');
        expect(first.createdAt, '2026-12-28 14:20');
        expect(first.handledAt, '2026-12-28 15:05');

        final second = page1.items[1];
        expect(second.id, '9002');
        expect(second.targetMissing, isTrue);
        expect(second.status, ModerationReportStatus.open);
        expect(second.handleNote, isEmpty);
        expect(second.handledAt, isEmpty);
      },
    );

    test(
      'mySanctions decodes active/past sanctions and optional latestAppeal',
      () async {
        final fixture = NextFixture((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/moderation/sanctions/mine');
          expect(request.url.queryParameters, {'limit': '50'});
          return [
            {
              'id': '7001',
              'type': 'MUTE',
              'reason': '发表不当言论',
              'startsAt': '2026-12-27T02:00:00Z',
              'expiresAt': '2026-12-30T02:00:00Z',
              'revokedAt': null,
              'active': true,
              'latestAppealStatus': 'PENDING',
              'latestAppeal': {
                'id': '8001',
                'status': 'PENDING',
                'reason': '存在上下文误解，希望复核',
                'reviewNote': '',
                'createdAt': '2026-12-27T04:00:00Z',
                'reviewedAt': null,
              },
            },
            {
              'id': '7002',
              'type': 'MUTE',
              'reason': '历史误封',
              'startsAt': '2026-12-01T00:00:00Z',
              'expiresAt': null,
              'revokedAt': '2026-12-02T00:00:00Z',
              'active': false,
              'latestAppealStatus': null,
              'latestAppeal': null,
            },
          ];
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();
        final repo = NextProfileRepository(fixture.client);

        final list = await repo.mySanctions();
        expect(list, hasLength(2));

        final active = list.first;
        expect(active.id, '7001');
        expect(active.type, 'MUTE');
        expect(active.typeLabel, '禁言处罚');
        expect(active.reason, '发表不当言论');
        expect(active.startsAt, '2026-12-27 10:00');
        expect(active.expiresAt, '2026-12-30 10:00');
        expect(active.active, isTrue);
        expect(active.isPermanent, isFalse);
        expect(active.hasPendingAppeal, isTrue);
        expect(active.canAppeal, isFalse);
        expect(active.latestAppeal?.id, '8001');
        expect(active.latestAppeal?.status, SanctionAppealStatus.pending);
        expect(active.latestAppeal?.reason, '存在上下文误解，希望复核');
        expect(active.latestAppeal?.createdAt, '2026-12-27 12:00');

        final revoked = list[1];
        expect(revoked.id, '7002');
        expect(revoked.active, isFalse);
        expect(revoked.isPermanent, isTrue);
        expect(revoked.isRevoked, isTrue);
        expect(revoked.stateLabel, '已解除');
        expect(revoked.latestAppeal, isNull);
        expect(revoked.canAppeal, isTrue);
      },
    );

    test(
      'submitSanctionAppeal validates input and decodes created appeal',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];
        final fixture = NextFixture((request) {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/moderation/sanctions/7001/appeal');
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return {
            'id': '8009',
            'sanctionId': '7001',
            'reason': '已自查并修正内容，请求复核',
            'status': 'PENDING',
            'reviewNote': '',
            'createdAt': '2026-12-29T05:00:00Z',
            'reviewedAt': null,
          };
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();
        final repo = NextProfileRepository(fixture.client);

        await expectLater(
          repo.submitSanctionAppeal(sanctionId: '7001', reason: '   '),
          throwsA(isA<ApiException>()),
        );
        await expectLater(
          repo.submitSanctionAppeal(sanctionId: '7001', reason: 'a' * 501),
          throwsA(isA<ApiException>()),
        );
        await expectLater(
          repo.submitSanctionAppeal(sanctionId: '', reason: '有效理由'),
          throwsA(isA<ApiException>()),
        );
        expect(capturedBodies, isEmpty);

        final appeal = await repo.submitSanctionAppeal(
          sanctionId: '7001',
          reason: '  已自查并修正内容，请求复核  ',
        );
        expect(capturedBodies.single, {'reason': '已自查并修正内容，请求复核'});
        expect(appeal.id, '8009');
        expect(appeal.status, SanctionAppealStatus.pending);
        expect(appeal.reason, '已自查并修正内容，请求复核');
        expect(appeal.createdAt, '2026-12-29 13:00');
      },
    );

    test(
      'moderation requests abort when Session.generation changes mid-flight',
      () async {
        final gate = Completer<void>();
        final fixture = NextFixture((request) async {
          await gate.future;
          return const [];
        });
        addTearDown(fixture.dispose);
        await fixture.session.authorize();
        final repo = NextProfileRepository(fixture.client);

        final expectation = expectLater(
          repo.mySanctions(),
          throwsA(isA<ApiException>()),
        );
        await fixture.session.logout();
        gate.complete();

        await expectation;
      },
    );
  });

  group('NextMessageRepository moderation notification decoding', () {
    test(
      'maps moderation notifications with /account/moderation link to NotificationTargetKind.moderation',
      () async {
        final fixture = NextFixture((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/messages/notifications');
          return {
            'list': [
              {
                'id': '3001',
                'type': 'MODERATION_REPORT_RESOLVED',
                'targetType': 'REPORT',
                'targetId': '9001',
                'read': false,
                'createdAt': '2026-12-29T08:00:00Z',
                'payload': {
                  'link': '/account/moderation',
                  'section': 'reports',
                  'summary': '您提交的举报已受理并完成处置：已清理违规内容',
                },
              },
              {
                'id': '3002',
                'type': 'MODERATION_SANCTION_MUTED',
                'targetType': 'SANCTION',
                'targetId': '7001',
                'read': false,
                'createdAt': '2026-12-29T08:10:00Z',
                'payload': {
                  'link': '/account/moderation',
                  'section': 'sanctions',
                  'summary': '您因违反社区规范被施加禁言处罚（原因：刷屏）',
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

        final slice = await repo.page(1, private: false);
        expect(slice.items, hasLength(2));

        final reportNotice = slice.items[0];
        expect(reportNotice.title, '举报处理结果');
        expect(reportNotice.body, '您提交的举报已受理并完成处置：已清理违规内容');
        expect(reportNotice.targetKind, NotificationTargetKind.moderation);
        expect(reportNotice.targetSection, 'reports');
        expect(reportNotice.targetId, 9001);

        final sanctionNotice = slice.items[1];
        expect(sanctionNotice.title, '禁言处罚通知');
        expect(sanctionNotice.body, '您因违反社区规范被施加禁言处罚（原因：刷屏）');
        expect(sanctionNotice.targetKind, NotificationTargetKind.moderation);
        expect(sanctionNotice.targetSection, 'sanctions');
        expect(sanctionNotice.targetId, 7001);
      },
    );
  });
}
