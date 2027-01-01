import 'dart:typed_data';

import 'package:eypa/data/demo/demo_image_picker_service.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/mall/after_sale_apply_screen.dart';
import 'package:eypa/features/mall/after_sale_detail_screen.dart';
import 'package:eypa/features/mall/after_sale_status_color.dart';
import 'package:eypa/features/mall/after_sales_screen.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _TestEvidencePicker implements ImagePickerService {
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
    fileName: 'evidence.png',
    mimeType: 'image/png',
  );

  @override
  Future<UploadableImage?> pickGalleryImage() => pickEvidenceImage();
}

Future<void> _scrollAndReveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'OrderDetailScreen shows active claim card or Apply button based on order claims',
    (tester) async {
      final repo = DemoCommerceRepository();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);

      // Order 1001 already has an active rejected claim (9001).
      int? openedClaimId;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            repository: repo,
            orderId: 1001,
            session: deps.session,
            demo: true,
            onApplyAfterSale: (_) async => null,
            onOpenAfterSale: (id) async => openedClaimId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final detailBtn = find.text('查看售后详情');
      await _scrollAndReveal(tester, detailBtn);
      expect(detailBtn, findsOneWidget);
      expect(find.text('申请售后'), findsNothing);
      await tester.tap(detailBtn);
      await tester.pumpAndSettle();
      expect(openedClaimId, 9001);

      // Order 1003 (paid, no active claim) shows Apply button.
      var applyTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDetailScreen(
            key: const ValueKey(1003),
            repository: repo,
            orderId: 1003,
            session: deps.session,
            demo: true,
            onApplyAfterSale: (_) async {
              applyTapped = true;
              return null;
            },
            onOpenAfterSale: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final applyBtn = find.text('申请售后');
      await _scrollAndReveal(tester, applyBtn);
      expect(applyBtn, findsOneWidget);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();
      expect(applyTapped, isTrue);
    },
  );

  testWidgets(
    'AfterSaleApplyScreen restricts unshipped orders to REFUND_ONLY and attaches private photos',
    (tester) async {
      final repo = DemoCommerceRepository();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);
      final paidOrder = await repo.orderDetail(1003);

      AfterSaleClaim? created;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  created = await Navigator.of(context).push<AfterSaleClaim>(
                    MaterialPageRoute(
                      builder: (_) => AfterSaleApplyScreen(
                        repository: repo,
                        order: paidOrder,
                        session: deps.session,
                        imagePicker: _TestEvidencePicker(),
                        images: deps.images,
                        demo: true,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('订单尚未发货，当前仅支持申请「仅退款」。'), findsOneWidget);

      // Attach two private evidence photos, then remove one.
      final addPhoto = find.text('添加图片');
      await _scrollAndReveal(tester, addPhoto);
      await tester.tap(addPhoto);
      await tester.pumpAndSettle();
      expect(find.text('1/6'), findsOneWidget);

      await tester.ensureVisible(addPhoto);
      await tester.pumpAndSettle();
      await tester.tap(addPhoto);
      await tester.pumpAndSettle();
      expect(find.text('2/6'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
      expect(find.text('1/6'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '买错了，还没发货申请仅退款');
      final submitBtn = find.text('提交售后申请');
      await _scrollAndReveal(tester, submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(created, isNotNull);
      expect(created!.type, AfterSaleType.refundOnly);
      expect(created!.status, AfterSaleStatus.requested);

      final detail = await repo.afterSaleDetail(created!.id);
      expect(detail.events.single.evidences, hasLength(1));
    },
  );

  testWidgets(
    'AfterSaleDetailScreen renders timeline evidences, zoom gallery, and escalation rebuttal sheet',
    (tester) async {
      final repo = DemoCommerceRepository();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);

      List<String>? gallerySources;
      int? galleryIndex;

      await tester.pumpWidget(
        MaterialApp(
          home: AfterSaleDetailScreen(
            repository: repo,
            afterSaleId: 9001,
            session: deps.session,
            images: deps.images,
            imagePicker: const DemoImagePickerService(),
            demo: true,
            onGallery: (sources, idx) {
              gallerySources = sources;
              galleryIndex = idx;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('商家已拒绝'), findsWidgets);
      final timelineHeading = find.text('协商与处理记录');
      await _scrollAndReveal(tester, timelineHeading);
      expect(timelineHeading, findsOneWidget);

      // Tap first evidence thumbnail to open zoomable gallery.
      final firstThumb = find.byType(ClipRRect).first;
      await _scrollAndReveal(tester, firstThumb);
      await tester.tap(firstThumb);
      await tester.pumpAndSettle();
      expect(gallerySources, isNotNull);
      expect(gallerySources!.first, 'asset:assets/demo/gallery.webp');
      expect(galleryIndex, 0);

      // Open escalation rebuttal modal, enter note, attach 1 photo, submit.
      final escalateBtn = find.text('申请平台介入');
      await _scrollAndReveal(tester, escalateBtn);
      expect(escalateBtn, findsOneWidget);
      await tester.tap(escalateBtn);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '外箱角有压痕，内页也有折角');
      await tester.ensureVisible(find.text('添加图片'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加图片'));
      await tester.pumpAndSettle();
      expect(find.text('1/6'), findsOneWidget);

      await tester.ensureVisible(find.text('确认提交平台介入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认提交平台介入'));
      await tester.pumpAndSettle();

      final updated = await repo.afterSaleDetail(9001);
      expect(updated.claim.status, AfterSaleStatus.escalated);
      expect(updated.events.last.evidences, hasLength(1));
      expect(find.text('外箱角有压痕，内页也有折角'), findsOneWidget);
    },
  );

  testWidgets(
    'AfterSaleDetailScreen supports submitting return shipment tracking and withdrawing',
    (tester) async {
      final repo = DemoCommerceRepository();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: AfterSaleDetailScreen(
            repository: repo,
            afterSaleId: 9002,
            session: deps.session,
            images: deps.images,
            imagePicker: const DemoImagePickerService(),
            demo: true,
            onGallery: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('待寄回退货'), findsWidgets);
      final shipBtn = find.text('填写退货单号');
      await tester.scrollUntilVisible(
        shipBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(shipBtn, findsOneWidget);

      await tester.tap(shipBtn);
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '顺丰速运');
      await tester.enterText(fields.at(1), 'SF20261229');
      await tester.ensureVisible(find.text('提交退货单号'));
      await tester.tap(find.text('提交退货单号'));
      await tester.pumpAndSettle();

      final updated = await repo.afterSaleDetail(9002);
      expect(updated.claim.status, AfterSaleStatus.returnShipped);
      expect(updated.claim.returnTrackingNo, 'SF20261229');

      // Demo withdraw on claim 9001.
      final withdrawn = await repo.withdrawAfterSale(9001);
      expect(withdrawn.status, AfterSaleStatus.withdrawn);
    },
  );

  testWidgets('AfterSalesScreen lists demo claims and opens detail', (
    tester,
  ) async {
    final repo = DemoCommerceRepository();
    final deps = testDependencies(commerce: repo);
    addTearDown(deps.dispose);
    int? opened;

    await tester.pumpWidget(
      MaterialApp(
        home: AfterSalesScreen(
          repository: repo,
          session: deps.session,
          demo: true,
          onLogin: () {},
          onOpenDetail: (id) async => opened = id,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('售后记录'), findsOneWidget);
    expect(find.text('商家已拒绝'), findsOneWidget);
    expect(find.text('待寄回退货'), findsOneWidget);

    await tester.tap(find.text('商家已拒绝'));
    await tester.pumpAndSettle();
    expect(opened, 9001);
  });

  testWidgets(
    'AfterSaleDetailScreen renders localized refund statuses and non-empty failure reasons',
    (tester) async {
      final repo = _RefundTestCommerceRepository();
      final deps = testDependencies(commerce: repo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: AfterSaleDetailScreen(
            repository: repo,
            afterSaleId: 9001,
            session: deps.session,
            images: deps.images,
            imagePicker: const DemoImagePickerService(),
            demo: true,
            onGallery: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final refundHeading = find.text('退款记录');
      await _scrollAndReveal(tester, refundHeading);
      expect(refundHeading, findsOneWidget);

      expect(find.text('单号 RF1001 · 退款成功 · ¥68.00'), findsOneWidget);
      expect(find.text('单号 RF1002 · 退款失败 · ¥68.00'), findsOneWidget);
      expect(find.text('单号 RF1003 · 结果待确认 · 120 积分'), findsOneWidget);
      expect(find.text('单号 RF1004 · 退款处理中 · ¥12.00'), findsOneWidget);

      expect(find.textContaining('SUCCEEDED'), findsNothing);
      expect(find.textContaining('FAILED'), findsNothing);
      expect(find.textContaining('UNKNOWN'), findsNothing);
      expect(find.textContaining('PROCESSING'), findsNothing);

      final failureReasonFinder = find.text('失败原因：原支付渠道退款受限');
      expect(failureReasonFinder, findsOneWidget);
      expect(find.textContaining('失败原因：'), findsOneWidget);

      final failureText = tester.widget<Text>(failureReasonFinder);
      final expectedErrorColor = Theme.of(
        tester.element(failureReasonFinder),
      ).colorScheme.error;
      expect(failureText.style?.color, expectedErrorColor);
    },
  );

  test(
    'afterSaleStatusColor maps every AfterSaleStatus value consistently',
    () {
      for (final brightness in Brightness.values) {
        final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF6750A4),
          brightness: brightness,
        );
        final expected = <AfterSaleStatus, Color>{
          AfterSaleStatus.rejected: scheme.error,
          AfterSaleStatus.escalated: scheme.tertiary,
          AfterSaleStatus.refunded: Colors.green.shade700,
          AfterSaleStatus.withdrawn: scheme.onSurfaceVariant,
          AfterSaleStatus.closed: scheme.onSurfaceVariant,
          AfterSaleStatus.requested: scheme.primary,
          AfterSaleStatus.awaitingReturn: scheme.primary,
          AfterSaleStatus.returnShipped: scheme.primary,
          AfterSaleStatus.refunding: scheme.primary,
          AfterSaleStatus.unknown: scheme.primary,
        };
        expect(expected.keys, containsAll(AfterSaleStatus.values));
        for (final status in AfterSaleStatus.values) {
          expect(
            afterSaleStatusColor(status, scheme),
            expected[status],
            reason: '$brightness / $status',
          );
        }
      }
    },
  );
}

class _RefundTestCommerceRepository extends DemoCommerceRepository {
  @override
  Future<AfterSaleDetail> afterSaleDetail(int afterSaleId) async {
    final base = await super.afterSaleDetail(afterSaleId);
    return AfterSaleDetail(
      claim: base.claim,
      events: base.events,
      refunds: const [
        AfterSaleRefund(
          id: 1,
          refundNo: 'RF1001',
          amount: '68.00',
          status: AfterSaleRefundStatus.succeeded,
        ),
        AfterSaleRefund(
          id: 2,
          refundNo: 'RF1002',
          amount: '68.00',
          status: AfterSaleRefundStatus.failed,
          failureReason: '原支付渠道退款受限',
        ),
        AfterSaleRefund(
          id: 3,
          refundNo: 'RF1003',
          points: 120,
          status: AfterSaleRefundStatus.pendingConfirmation,
          failureReason: '   ',
        ),
        AfterSaleRefund(
          id: 4,
          refundNo: 'RF1004',
          amount: '12.00',
          status: AfterSaleRefundStatus.processing,
        ),
      ],
    );
  }
}
