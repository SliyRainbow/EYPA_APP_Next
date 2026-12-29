import 'dart:convert';
import 'dart:typed_data';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';

void main() {
  test(
    'orderEvaluations fetches GET /api/v1/commerce/orders/{id}/evaluations and decodes full payload',
    () async {
      final fixture = NextFixture((request) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/commerce/orders/88/evaluations');
        return [
          {
            'id': 301,
            'orderLineId': 12,
            'score': 4,
            'content': '印刷很清晰，包装严实',
            'imageUrls': ['/api/v1/media/901/content'],
            'anonymous': true,
            'systemDefault': false,
            'createdAt': '2026-12-29T08:00:00Z',
            'reply': {'content': '感谢支持！', 'repliedAt': '2026-12-29T09:30:00Z'},
            'hidden': true,
            'hiddenReason': '包含站外广告信息',
          },
          {
            'id': 302,
            'orderLineId': 13,
            'score': 5,
            'content': null,
            'imageUrls': [],
            'anonymous': false,
            'systemDefault': true,
            'createdAt': '2026-12-28T10:00:00Z',
            'reply': null,
            'hidden': false,
            'hiddenReason': null,
          },
        ];
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      final items = await repo.orderEvaluations(88);
      expect(items, hasLength(2));

      final first = items.first;
      expect(first.id, 301);
      expect(first.orderLineId, 12);
      expect(first.score, 4);
      expect(first.content, '印刷很清晰，包装严实');
      expect(first.imageUrls, ['/api/v1/media/901/content']);
      expect(first.anonymous, isTrue);
      expect(first.systemDefault, isFalse);
      expect(first.replyContent, '感谢支持！');
      expect(first.hidden, isTrue);
      expect(first.hiddenReason, '包含站外广告信息');

      final second = items.last;
      expect(second.id, 302);
      expect(second.orderLineId, 13);
      expect(second.score, 5);
      expect(second.content, isEmpty);
      expect(second.systemDefault, isTrue);
      expect(second.hidden, isFalse);
      expect(second.hiddenReason, isEmpty);
      expect(second.replyContent, isEmpty);
    },
  );

  test(
    'submitOrderLineEvaluation posts expected payload and validates inputs client-side',
    () async {
      final capturedBodies = <Map<String, dynamic>>[];
      final capturedPaths = <String>[];
      final fixture = NextFixture((request) {
        expect(request.method, 'POST');
        capturedPaths.add(request.url.path);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        capturedBodies.add(body);
        return {
          'id': 401,
          'orderLineId': 12,
          'score': body['score'],
          'content': body['content'],
          'imageUrls': body['imageUrls'],
          'anonymous': body['anonymous'],
          'systemDefault': false,
          'createdAt': '2026-12-29T10:00:00Z',
          'reply': null,
          'hidden': false,
          'hiddenReason': null,
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      // Invalid score rejected client-side.
      await expectLater(
        repo.submitOrderLineEvaluation(88, 12, score: 0, content: 'bad'),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        repo.submitOrderLineEvaluation(88, 12, score: 6, content: 'bad'),
        throwsA(isA<ApiException>()),
      );

      // Content > 500 chars rejected client-side.
      await expectLater(
        repo.submitOrderLineEvaluation(
          88,
          12,
          score: 5,
          content: 'a' * (MyOrderEvaluation.maxContentLength + 1),
        ),
        throwsA(isA<ApiException>()),
      );

      // More than 9 unique images rejected client-side.
      await expectLater(
        repo.submitOrderLineEvaluation(
          88,
          12,
          score: 5,
          content: 'ok',
          imageUrls: [for (var i = 1; i <= 10; i++) '/api/v1/media/$i/content'],
        ),
        throwsA(isA<ApiException>()),
      );
      expect(capturedBodies, isEmpty);

      // Full submission trims content and deduplicates imageUrls.
      final created = await repo.submitOrderLineEvaluation(
        88,
        12,
        score: 5,
        content: '  非常精致的徽章！  ',
        imageUrls: const [
          '/api/v1/media/101/content',
          ' ',
          '/api/v1/media/101/content',
          '/api/v1/media/102/content',
        ],
        anonymous: true,
      );
      expect(
        capturedPaths.first,
        '/api/v1/commerce/orders/88/lines/12/evaluation',
      );
      expect(capturedBodies.first, {
        'score': 5,
        'content': '非常精致的徽章！',
        'imageUrls': ['/api/v1/media/101/content', '/api/v1/media/102/content'],
        'anonymous': true,
      });
      expect(created.id, 401);
      expect(created.orderLineId, 12);
      expect(created.score, 5);
      expect(created.content, '非常精致的徽章！');
      expect(created.anonymous, isTrue);

      // Blank content sends null to match web/backend contract.
      await repo.submitOrderLineEvaluation(88, 12, score: 4, content: '   ');
      expect(capturedBodies.last, {
        'score': 4,
        'content': null,
        'imageUrls': <String>[],
        'anonymous': false,
      });
    },
  );

  test(
    'uploadEvaluationImage uses PUBLIC_IMAGE purpose and returns media content URL',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/uploads' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['purpose'], 'PUBLIC_IMAGE');
          expect(body['mimeType'], 'image/png');
          return {'status': 'COMPLETED', 'assetId': 555};
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextCommerceRepository(fixture.client);

      final url = await repo.uploadEvaluationImage(
        UploadableImage(
          bytes: Uint8List.fromList(const [1, 2, 3, 4]),
          fileName: 'photo.png',
          mimeType: 'image/png',
        ),
      );
      expect(url, '/api/v1/media/555/content');
    },
  );
}
