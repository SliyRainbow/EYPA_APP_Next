import 'dart:async';
import 'dart:typed_data';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/mall/order_detail_view_model.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _TestReviewImagePicker implements ImagePickerService {
  static final Uint8List _png = Uint8List.fromList(const [
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x02,
    0x00,
    0x00,
    0x00,
    0x90,
    0x77,
    0x53,
    0xDE,
    0x00,
    0x00,
    0x00,
    0x0C,
    0x49,
    0x44,
    0x41,
    0x54,
    0x08,
    0xD7,
    0x63,
    0xB8,
    0x9B,
    0xEE,
    0x1F,
    0x00,
    0x03,
    0x5F,
    0x01,
    0xA8,
    0x7C,
    0x1E,
    0x4D,
    0x1B,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;

  @override
  Future<UploadableImage?> pickEvidenceImage() async => UploadableImage(
    bytes: _png,
    fileName: 'review.png',
    mimeType: 'image/png',
  );

  @override
  Future<UploadableImage?> pickGalleryImage() => pickEvidenceImage();
}

class _SeededEvaluationCommerce extends DemoCommerceRepository {
  _SeededEvaluationCommerce(this._seeded);

  final List<MyOrderEvaluation> _seeded;

  @override
  Future<List<MyOrderEvaluation>> orderEvaluations(int orderId) async =>
      orderId == 1002 ? _seeded : const [];
}

class _DelayedSubmitCommerce extends DemoCommerceRepository {
  final Completer<MyOrderEvaluation> submitCompleter =
      Completer<MyOrderEvaluation>();
  int submitCalls = 0;

  @override
  Future<MyOrderEvaluation> submitOrderLineEvaluation(
    int orderId,
    int lineId, {
    required int score,
    required String content,
    List<String> imageUrls = const [],
    bool anonymous = false,
  }) {
    submitCalls++;
    return submitCompleter.future;
  }
}

void main() {
  testWidgets(
    'completed order renders Evaluate CTA, submits review via bottom sheet, and updates line summary',
    (tester) async {
      final repo = DemoCommerceRepository();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);

      // Demo order 1002 is OrderStatus.fulfilled with line id 2.
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repo,
            orderId: 1002,
            session: deps.session,
            imagePicker: _TestReviewImagePicker(),
            images: deps.images,
            demo: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final evaluateBtn = find.byKey(const ValueKey('order-line-evaluate-2'));
      expect(evaluateBtn, findsOneWidget);
      expect(find.text('评价'), findsOneWidget);

      await tester.tap(evaluateBtn);
      await tester.pumpAndSettle();

      expect(find.text('评价商品'), findsOneWidget);
      // Submit is disabled until a star rating is chosen.
      final submitButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey('evaluation-submit-button')),
      );
      expect(submitButton.onPressed, isNull);

      // Select 5 stars, enter review text, attach a photo, and toggle anonymous.
      await tester.tap(find.byKey(const ValueKey('evaluation-star-5')));
      await tester.pumpAndSettle();
      expect(find.text('非常满意'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('evaluation-content-field')),
        '徽章做工很棒，配色还原度高！',
      );
      await tester.tap(find.byKey(const ValueKey('evaluation-add-photo')));
      await tester.pumpAndSettle();
      expect(find.text('1/9'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('evaluation-anonymous-switch')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('evaluation-submit-button')));
      await tester.pumpAndSettle();

      // Sheet closes, Evaluate button is replaced by the saved evaluation summary.
      expect(find.text('评价商品'), findsNothing);
      expect(find.byKey(const ValueKey('order-line-evaluate-2')), findsNothing);
      expect(
        find.byKey(const ValueKey('order-line-evaluation-2')),
        findsOneWidget,
      );
      expect(find.text('已评价'), findsOneWidget);
      expect(find.text('· 匿名'), findsOneWidget);
      expect(find.text('徽章做工很棒，配色还原度高！'), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(5));

      final stored = await repo.orderEvaluations(1002);
      expect(stored, hasLength(1));
      expect(stored.single.score, 5);
      expect(stored.single.anonymous, isTrue);
      expect(stored.single.imageUrls, hasLength(1));
    },
  );

  testWidgets(
    'evaluated order line displays moderation hidden notice and merchant reply',
    (tester) async {
      final repo = _SeededEvaluationCommerce([
        MyOrderEvaluation(
          id: 901,
          orderLineId: 2,
          score: 3,
          content: '物流稍慢但商品本身还不错',
          createdAt: '2026-12-28',
          hidden: true,
          hiddenReason: '包含敏感词',
          replyContent: '非常抱歉让您久等了，后续会优化发货速度！',
        ),
      ]);
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repo,
            orderId: 1002,
            session: deps.session,
            images: deps.images,
            demo: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('order-line-evaluate-2')), findsNothing);
      expect(
        find.byKey(const ValueKey('order-line-evaluation-2')),
        findsOneWidget,
      );
      expect(find.text('物流稍慢但商品本身还不错'), findsOneWidget);
      expect(find.text('该评价已被平台隐藏（原因：包含敏感词）'), findsOneWidget);
      expect(find.textContaining('商家回复：非常抱歉让您久等了，后续会优化发货速度！'), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(3));
      expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(2));
    },
  );

  testWidgets('non-completed order does not show Evaluate CTA', (tester) async {
    final repo = DemoCommerceRepository();
    final deps = testDependencies(commerce: repo);
    addTearDown(deps.dispose);

    // Demo order 1003 is OrderStatus.paid (not fulfilled).
    await tester.pumpWidget(
      MaterialApp(
        home: OrderDetailScreen(
          repository: repo,
          orderId: 1003,
          session: deps.session,
          demo: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('评价'), findsNothing);
  });

  test(
    'OrderDetailViewModel submitEvaluation guards busy state and checks session revision',
    () async {
      final repo = _DelayedSubmitCommerce();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      final vm = OrderDetailViewModel(repo, 1002, deps.session);
      addTearDown(vm.dispose);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(vm.order?.status, OrderStatus.fulfilled);

      final firstFuture = vm.submitEvaluation(
        lineId: 2,
        score: 5,
        content: '好评',
      );
      expect(vm.busy, isTrue);

      // Concurrent submission while busy is ignored.
      final secondResult = await vm.submitEvaluation(
        lineId: 2,
        score: 4,
        content: '重复提交',
      );
      expect(secondResult.evaluation, isNull);
      expect(repo.submitCalls, 1);

      // Simulate session identity change before response completes.
      await deps.session.logout();
      repo.submitCompleter.complete(
        MyOrderEvaluation(id: 777, orderLineId: 2, score: 5, content: '好评'),
      );
      final firstResult = await firstFuture;
      expect(firstResult.evaluation, isNull);
      expect(vm.evaluationsByLineId, isEmpty);
    },
  );
}
