import 'dart:typed_data';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/mall/after_sale_evidence_picker.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

final Uint8List _samplePng = Uint8List.fromList(const [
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

class _FixedImagePicker implements ImagePickerService {
  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;

  @override
  Future<UploadableImage?> pickEvidenceImage() async => UploadableImage(
    bytes: _samplePng,
    fileName: 'photo.png',
    mimeType: 'image/png',
  );

  @override
  Future<UploadableImage?> pickGalleryImage() => pickEvidenceImage();
}

void main() {
  testWidgets(
    'AfterSaleEvidencePicker bounds Image.memory preview decode width via ResizeImage',
    (tester) async {
      final draft = UploadedEvidenceDraft(
        evidence: const AfterSaleEvidence(
          assetId: 1,
          url: 'https://cdn.example.com/evidence/1.png',
        ),
        previewBytes: _samplePng,
      );

      Future<ResizeImage> pumpAtDpr(double dpr) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(devicePixelRatio: dpr),
            child: MaterialApp(
              home: Scaffold(
                body: AfterSaleEvidencePicker(
                  items: [draft],
                  uploading: false,
                  onAdd: () {},
                  onRemove: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<ResizeImage>());
        final resized = image.image as ResizeImage;
        expect(resized.imageProvider, isA<MemoryImage>());
        final memory = resized.imageProvider as MemoryImage;
        expect(memory.bytes, same(_samplePng));
        return resized;
      }

      final atDpr1 = await pumpAtDpr(1.0);
      expect(atDpr1.width, 168);

      final atDpr3 = await pumpAtDpr(3.0);
      expect(atDpr3.width, 252);
      expect(atDpr3.width, lessThanOrEqualTo(360));

      final atHighDpr = await pumpAtDpr(6.0);
      expect(atHighDpr.width, 360);
    },
  );

  testWidgets(
    'Order evaluation photo preview bounds Image.memory decode width via ResizeImage',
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
            imagePicker: _FixedImagePicker(),
            images: deps.images,
            demo: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('order-line-evaluate-2')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('evaluation-add-photo')));
      await tester.pumpAndSettle();

      final memoryImages = tester.widgetList<Image>(find.byType(Image)).where((
        img,
      ) {
        final provider = img.image;
        return provider is MemoryImage ||
            (provider is ResizeImage && provider.imageProvider is MemoryImage);
      }).toList();
      expect(memoryImages, hasLength(1));

      final provider = memoryImages.single.image;
      expect(provider, isA<ResizeImage>());
      final resized = provider as ResizeImage;
      expect(resized.imageProvider, isA<MemoryImage>());
      expect((resized.imageProvider as MemoryImage).bytes, same(_samplePng));
      expect(resized.width, isNotNull);
      expect(resized.width!, greaterThanOrEqualTo(152));
      expect(resized.width!, lessThanOrEqualTo(360));
    },
  );
}
