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
}
