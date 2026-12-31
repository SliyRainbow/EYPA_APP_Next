import 'dart:typed_data';

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/image_attachment_controller.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/components/image_attachment_tile.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/next_fixture.dart';

void main() {
  testWidgets('renders uploading spinner overlay and remove callback', (
    tester,
  ) async {
    var removed = 0;
    const item = ImageAttachmentItem(
      id: 'u1',
      status: ImageAttachmentStatus.uploading,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImageAttachmentTile(
            item: item,
            keyPrefix: 'comment-image',
            size: 68,
            spinnerSize: 20,
            onRetry: () {},
            onRemove: () => removed++,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('comment-image-tile-u1')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('comment-image-retry-u1')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('comment-image-remove-u1')));
    await tester.pump();
    expect(removed, 1);
  });

  testWidgets('renders failed retry overlay and invokes onRetry', (
    tester,
  ) async {
    var retried = 0;
    var removed = 0;
    const item = ImageAttachmentItem(
      id: 'f1',
      status: ImageAttachmentStatus.failed,
      error: '上传失败',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImageAttachmentTile(
            item: item,
            keyPrefix: 'topic-image',
            size: 88,
            retryCompact: true,
            onRetry: () => retried++,
            onRemove: () => removed++,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('topic-image-retry-f1')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.byKey(const ValueKey('topic-image-retry-f1')));
    await tester.pump();
    expect(retried, 1);
    expect(removed, 0);
  });

  testWidgets('disables retry and remove interactions when disabled is true', (
    tester,
  ) async {
    var retried = 0;
    var removed = 0;
    const item = ImageAttachmentItem(
      id: 'd1',
      status: ImageAttachmentStatus.failed,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImageAttachmentTile(
            item: item,
            keyPrefix: 'comment-image',
            disabled: true,
            onRetry: () => retried++,
            onRemove: () => removed++,
          ),
        ),
      ),
    );

    final retryButton = tester.widget<IconButton>(
      find.byKey(const ValueKey('comment-image-retry-d1')),
    );
    final removeInkWell = tester.widget<InkWell>(
      find.byKey(const ValueKey('comment-image-remove-d1')),
    );
    expect(retryButton.onPressed, isNull);
    expect(removeInkWell.onTap, isNull);

    await tester.tap(find.byKey(const ValueKey('comment-image-retry-d1')));
    await tester.tap(find.byKey(const ValueKey('comment-image-remove-d1')));
    await tester.pump();
    expect(retried, 0);
    expect(removed, 0);
  });

  testWidgets(
    'falls back to MediaImage when source bytes are absent and cache is provided',
    (tester) async {
      final session = Session(NextAccountFixture(), MemoryTokenStore());
      addTearDown(session.dispose);
      final media = MediaAccessCoordinator(DemoMediaGateway(), session);
      addTearDown(media.dispose);
      final cache = MediaImageCache(media, session);
      addTearDown(cache.dispose);

      const item = ImageAttachmentItem(
        id: 'existing-0',
        status: ImageAttachmentStatus.uploaded,
        url: 'asset:assets/demo/gallery.webp',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageAttachmentTile(
              item: item,
              keyPrefix: 'topic-image',
              size: 88,
              imageCache: cache,
              onRetry: () {},
              onRemove: () {},
            ),
          ),
        ),
      );

      expect(find.byType(MediaImage), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    },
  );

  testWidgets('prefers Image.memory when source bytes are present', (
    tester,
  ) async {
    final item = ImageAttachmentItem(
      id: 'mem-1',
      status: ImageAttachmentStatus.uploaded,
      url: 'asset:assets/demo/gallery.webp',
      source: UploadableImage(
        bytes: Uint8List.fromList([1, 2, 3]),
        fileName: 'a.png',
        mimeType: 'image/png',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImageAttachmentTile(
            item: item,
            keyPrefix: 'comment-image',
            onRetry: () {},
            onRemove: () {},
          ),
        ),
      ),
    );

    expect(find.byType(MediaImage), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets(
    'bounds Image.memory preview decode width via ResizeImage across DPR values',
    (tester) async {
      final bytes = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
        0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
        0x54, 0x08, 0xD7, 0x63, 0xB8, 0x9B, 0xEE, 0x1F,
        0x00, 0x03, 0x5F, 0x01, 0xA8, 0x7C, 0x1E, 0x4D,
        0x1B, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      final item = ImageAttachmentItem(
        id: 'mem-dpr',
        status: ImageAttachmentStatus.uploaded,
        source: UploadableImage(
          bytes: bytes,
          fileName: 'photo.png',
          mimeType: 'image/png',
        ),
      );

      Future<ResizeImage> pumpAtDpr(double dpr, {double size = 68}) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(devicePixelRatio: dpr),
            child: MaterialApp(
              home: Scaffold(
                body: ImageAttachmentTile(
                  item: item,
                  keyPrefix: 'comment-image',
                  size: size,
                  onRetry: () {},
                  onRemove: () {},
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
        expect(memory.bytes, same(bytes));
        return resized;
      }

      // Low DPR clamps to minimum 136 px.
      expect((await pumpAtDpr(1.0, size: 68)).width, 136);
      expect((await pumpAtDpr(0.5, size: 88)).width, 136);

      // Standard DPR scales with tile size (68 * 3 = 204, 88 * 3 = 264).
      expect((await pumpAtDpr(3.0, size: 68)).width, 204);
      expect((await pumpAtDpr(3.0, size: 88)).width, 264);

      // High DPR clamps to maximum 360 px.
      expect((await pumpAtDpr(6.0, size: 68)).width, 360);
      expect((await pumpAtDpr(6.0, size: 88)).width, 360);
    },
  );
}
