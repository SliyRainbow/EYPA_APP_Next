import 'dart:convert';
import 'dart:typed_data';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/data/next/next_enum_codec.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';

Map<String, dynamic> _claimJson({
  int id = 501,
  int orderId = 88,
  String type = 'RETURN_AND_REFUND',
  String status = 'REQUESTED',
  String reason = '封面折损',
  String? resolutionNote,
  String? returnCarrier,
  String? returnTrackingNo,
}) => {
  'id': id,
  'orderId': orderId,
  'orderNo': 'EYPA202612290088',
  'buyerUserId': 10,
  'merchantId': 2,
  'merchantName': 'EYPA 周边工坊',
  'type': type,
  'status': status,
  'reason': reason,
  'resolutionNote': resolutionNote,
  'dueAt': '2026-12-31T12:00:00Z',
  'returnReceiverName': '售后仓',
  'returnReceiverPhone': '13900001111',
  'returnReceiverAddress': '上海市徐汇区测试路 1 号',
  'returnCarrier': returnCarrier,
  'returnTrackingNo': returnTrackingNo,
  'paymentMethod': 'BALANCE',
  'refundAmount': '68.00',
  'refundPoints': 0,
  'createdAt': '2026-12-29T08:00:00Z',
};

void main() {
  test(
    'uploadAfterSaleEvidence uses PRIVATE_IMAGE purpose and enforces MIME and 15 MB limits',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/uploads' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['purpose'], 'PRIVATE_IMAGE');
          expect(body['purpose'], isNot('PUBLIC_IMAGE'));
          expect(body['mimeType'], 'image/webp');
          return {
            'sessionId': 'sess-1',
            'status': 'UPLOADING',
            'strategy': 'PROXY',
            'partSize': 1024,
            'totalParts': 1,
          };
        }
        if (request.url.path == '/api/v1/media/uploads/sess-1/parts/1' &&
            request.method == 'PUT') {
          return {'ok': true};
        }
        if (request.url.path == '/api/v1/media/uploads/sess-1/complete' &&
            request.method == 'POST') {
          return {'status': 'COMPLETED', 'assetId': 777};
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      // Unsupported MIME type rejected client-side.
      await expectLater(
        repo.uploadAfterSaleEvidence(
          UploadableImage(
            bytes: Uint8List.fromList(const [1, 2, 3]),
            fileName: 'anim.gif',
            mimeType: 'image/gif',
          ),
        ),
        throwsA(isA<ApiException>()),
      );
      expect(fixture.requests, isEmpty);

      // Oversized (> 15 MB) rejected client-side.
      await expectLater(
        repo.uploadAfterSaleEvidence(
          UploadableImage(
            bytes: Uint8List(15 * 1024 * 1024 + 1),
            fileName: 'huge.jpg',
            mimeType: 'image/jpeg',
          ),
        ),
        throwsA(isA<ApiException>()),
      );
      expect(fixture.requests, isEmpty);

      // Valid WebP upload succeeds with PRIVATE_IMAGE purpose.
      final evidence = await repo.uploadAfterSaleEvidence(
        UploadableImage(
          bytes: Uint8List.fromList(const [0x52, 0x49, 0x46, 0x46]),
          fileName: 'damage.webp',
          mimeType: 'image/webp',
        ),
      );
      expect(evidence.assetId, 777);
      expect(evidence.url, '/api/v1/media/777/content');
      expect(evidence.mimeType, 'image/webp');
      expect(evidence.byteSize, 4);
    },
  );

  test(
    'applyAfterSale sends RETURN_AND_REFUND with optional evidenceAssetIds and enforces max 6',
    () async {
      final capturedBodies = <Map<String, dynamic>>[];
      final fixture = NextFixture((request) {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/commerce/claims');
        capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return _claimJson();
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      await expectLater(
        repo.applyAfterSale(
          orderId: 88,
          type: AfterSaleType.returnAndRefund,
          reason: '太多图',
          evidenceAssetIds: const [1, 2, 3, 4, 5, 6, 7],
        ),
        throwsA(isA<ApiException>()),
      );
      expect(capturedBodies, isEmpty);

      final claim = await repo.applyAfterSale(
        orderId: 88,
        type: AfterSaleType.returnAndRefund,
        reason: '封面折损',
        evidenceAssetIds: const [101, 102],
      );
      expect(claim.id, 501);
      expect(claim.type, AfterSaleType.returnAndRefund);
      expect(claim.status, AfterSaleStatus.requested);
      expect(capturedBodies.single, {
        'orderId': 88,
        'type': 'RETURN_AND_REFUND',
        'reason': '封面折损',
        'evidenceAssetIds': [101, 102],
      });
    },
  );

  test(
    'afterSales, orderAfterSales, and afterSaleDetail decode timeline events and evidences',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/claims') {
          return {
            'content': [_claimJson()],
            'last': true,
          };
        }
        if (request.url.path == '/api/v1/commerce/orders/88/claims') {
          return [_claimJson()];
        }
        if (request.url.path == '/api/v1/commerce/claims/501') {
          return {
            'afterSale': _claimJson(status: 'REJECTED', resolutionNote: '外箱完好'),
            'timeline': [
              {
                'from': null,
                'to': 'REQUESTED',
                'actor': 'BUYER',
                'actorId': 10,
                'note': '封面折损',
                'createdAt': '2026-12-29T08:00:00Z',
                'evidences': [
                  {
                    'assetId': 101,
                    'url': '/api/v1/media/101/content',
                    'mimeType': 'image/jpeg',
                    'byteSize': 4096,
                    'width': 1200,
                    'height': 900,
                  },
                ],
              },
              {
                'from': 'REQUESTED',
                'to': 'REJECTED',
                'actor': 'MERCHANT',
                'actorId': 20,
                'note': '外箱完好',
                'createdAt': '2026-12-29T09:00:00Z',
                'evidences': [],
              },
            ],
            'refunds': [
              {
                'id': 900,
                'refundNo': 'RF001',
                'method': 'BALANCE',
                'amount': '68.00',
                'status': 'SUCCEEDED',
              },
            ],
          };
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      final list = await repo.afterSales(1);
      expect(list.items, hasLength(1));
      expect(list.items.single.id, 501);

      final orderClaims = await repo.orderAfterSales(88);
      expect(orderClaims, hasLength(1));

      final detail = await repo.afterSaleDetail(501);
      expect(detail.claim.status, AfterSaleStatus.rejected);
      expect(detail.claim.resolutionNote, '外箱完好');
      expect(detail.events, hasLength(2));
      expect(detail.events.first.actor, AfterSaleActor.buyer);
      expect(detail.events.first.evidences, hasLength(1));
      expect(detail.events.first.evidences.single.assetId, 101);
      expect(
        detail.events.first.evidences.single.url,
        '/api/v1/media/101/content',
      );
      expect(detail.events.first.evidences.single.width, 1200);
      expect(detail.events.last.actor, AfterSaleActor.merchant);
      expect(detail.refunds, hasLength(1));
      expect(detail.refunds.single.refundNo, 'RF001');
      expect(detail.refunds.single.status, AfterSaleRefundStatus.succeeded);
    },
  );

  test(
    'decodeAfterSaleRefundStatus decodes all backend values, whitespace, and fallbacks',
    () {
      expect(
        decodeAfterSaleRefundStatus('PROCESSING'),
        AfterSaleRefundStatus.processing,
      );
      expect(AfterSaleRefundStatus.processing.label, '退款处理中');
      expect(
        decodeAfterSaleRefundStatus(' processing '),
        AfterSaleRefundStatus.processing,
      );

      expect(
        decodeAfterSaleRefundStatus('SUCCEEDED'),
        AfterSaleRefundStatus.succeeded,
      );
      expect(AfterSaleRefundStatus.succeeded.label, '退款成功');
      expect(
        decodeAfterSaleRefundStatus('succeeded'),
        AfterSaleRefundStatus.succeeded,
      );

      expect(
        decodeAfterSaleRefundStatus('FAILED'),
        AfterSaleRefundStatus.failed,
      );
      expect(AfterSaleRefundStatus.failed.label, '退款失败');
      expect(
        decodeAfterSaleRefundStatus(' failed '),
        AfterSaleRefundStatus.failed,
      );

      expect(
        decodeAfterSaleRefundStatus('UNKNOWN'),
        AfterSaleRefundStatus.pendingConfirmation,
      );
      expect(AfterSaleRefundStatus.pendingConfirmation.label, '结果待确认');
      expect(
        decodeAfterSaleRefundStatus(' unknown '),
        AfterSaleRefundStatus.pendingConfirmation,
      );

      expect(decodeAfterSaleRefundStatus(''), AfterSaleRefundStatus.unknown);
      expect(decodeAfterSaleRefundStatus('   '), AfterSaleRefundStatus.unknown);
      expect(
        decodeAfterSaleRefundStatus('FUTURE_STATUS'),
        AfterSaleRefundStatus.unknown,
      );
      expect(AfterSaleRefundStatus.unknown.label, '未知状态');
    },
  );

  test(
    'afterSaleDetail decodes typed refund statuses and failureReason',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/claims/502') {
          return {
            'afterSale': _claimJson(id: 502, status: 'REFUNDING'),
            'timeline': const [],
            'refunds': [
              {
                'id': 901,
                'refundNo': 'RF-PROC',
                'method': 'ALIPAY',
                'amount': '68.00',
                'status': 'PROCESSING',
              },
              {
                'id': 902,
                'refundNo': 'RF-FAIL',
                'method': 'WECHAT',
                'amount': '68.00',
                'status': 'FAILED',
                'failureReason': '原路退回通道繁忙，请稍后重试',
              },
              {
                'id': 903,
                'refundNo': 'RF-UNK',
                'method': 'ALIPAY',
                'amount': '68.00',
                'status': 'UNKNOWN',
              },
              {
                'id': 904,
                'refundNo': 'RF-NEW',
                'method': 'BALANCE',
                'amount': '68.00',
                'status': 'UNRECOGNIZED_FUTURE',
              },
            ],
          };
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      final detail = await repo.afterSaleDetail(502);
      expect(detail.refunds, hasLength(4));
      expect(detail.refunds[0].status, AfterSaleRefundStatus.processing);
      expect(detail.refunds[1].status, AfterSaleRefundStatus.failed);
      expect(detail.refunds[1].failureReason, '原路退回通道繁忙，请稍后重试');
      expect(
        detail.refunds[2].status,
        AfterSaleRefundStatus.pendingConfirmation,
      );
      expect(detail.refunds[3].status, AfterSaleRefundStatus.unknown);
    },
  );

  test(
    'withdraw, shipAfterSaleReturn, and escalateAfterSale match Backend PR #21 endpoints',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/claims/501/withdraw') {
          return _claimJson(status: 'WITHDRAWN');
        }
        if (request.url.path == '/api/v1/commerce/claims/501/shipment') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {'carrier': '顺丰速运', 'trackingNo': 'SF999'});
          return _claimJson(
            status: 'RETURN_SHIPPED',
            returnCarrier: '顺丰速运',
            returnTrackingNo: 'SF999',
          );
        }
        if (request.url.path == '/api/v1/commerce/claims/501/escalate') {
          return _claimJson(status: 'ESCALATED');
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      final withdrawn = await repo.withdrawAfterSale(501);
      expect(withdrawn.status, AfterSaleStatus.withdrawn);

      final shipped = await repo.shipAfterSaleReturn(
        501,
        carrier: '顺丰速运',
        trackingNo: 'SF999',
      );
      expect(shipped.status, AfterSaleStatus.returnShipped);
      expect(shipped.returnCarrier, '顺丰速运');
      expect(shipped.returnTrackingNo, 'SF999');

      final escalatedWithRebuttal = await repo.escalateAfterSale(
        501,
        rebuttalNote: '开箱视频截图已附',
        evidenceAssetIds: const [301, 302],
      );
      expect(escalatedWithRebuttal.status, AfterSaleStatus.escalated);
      final escalateBody =
          jsonDecode(fixture.requests.last.body) as Map<String, dynamic>;
      expect(escalateBody, {
        'rebuttalNote': '开箱视频截图已附',
        'evidenceAssetIds': [301, 302],
      });

      // Backward-compatible empty escalation sends no body.
      final escalatedEmpty = await repo.escalateAfterSale(501);
      expect(escalatedEmpty.status, AfterSaleStatus.escalated);
      expect(fixture.requests.last.body, isEmpty);
    },
  );
}
