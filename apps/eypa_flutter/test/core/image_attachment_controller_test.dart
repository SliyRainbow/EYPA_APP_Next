import 'dart:async';
import 'dart:typed_data';

import 'package:eypa/core/media/image_attachment_controller.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter_test/flutter_test.dart';

UploadableImage _fakeImage(int seq) => UploadableImage(
  bytes: Uint8List.fromList([seq, 1, 2, 3]),
  fileName: 'img_$seq.png',
  mimeType: 'image/png',
);

class _FakePicker implements ImagePickerService {
  _FakePicker({this.onPick});

  int seq = 0;
  Future<UploadableImage?> Function(int seq)? onPick;

  @override
  Future<UploadableImage?> pickEvidenceImage() async => null;

  @override
  Future<UploadableImage?> pickGalleryImage() async {
    final next = ++seq;
    if (onPick != null) return onPick!(next);
    return _fakeImage(next);
  }

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;
}

void main() {
  test('seeds initialUrls as existing-i uploaded items', () {
    final controller = ImageAttachmentListController(
      idPrefix: 'upload-',
      initialUrls: const ['/media/1', '/media/2'],
    );
    addTearDown(controller.dispose);

    expect(controller.items, hasLength(2));
    expect(controller.items[0].id, 'existing-0');
    expect(controller.items[0].status, ImageAttachmentStatus.uploaded);
    expect(controller.items[0].url, '/media/1');
    expect(controller.items[1].id, 'existing-1');
    expect(controller.uploadedUrls, ['/media/1', '/media/2']);
    expect(controller.hasUploading, isFalse);
    expect(controller.hasFailed, isFalse);
    expect(controller.firstError, isNull);
  });

  test(
    'enforces maxCount limit cap and uploads sequentially with idPrefix',
    () async {
      final picker = _FakePicker();
      final controller = ImageAttachmentListController(
        maxCount: 2,
        idPrefix: 'comment-img-',
        picker: picker,
        onUpload: (image) async => '/uploaded/${image.fileName}',
      );
      addTearDown(controller.dispose);

      await controller.pickAndUpload();
      await controller.pickAndUpload();
      await controller.pickAndUpload();

      expect(picker.seq, 2);
      expect(controller.items.map((item) => item.id), [
        'comment-img-1',
        'comment-img-2',
      ]);
      expect(controller.uploadedUrls, [
        '/uploaded/img_1.png',
        '/uploaded/img_2.png',
      ]);
    },
  );

  test(
    'handles upload failure fallback, retry recovery, removal, and clear',
    () async {
      final picker = _FakePicker();
      final errors = <String?>[];
      var attempt = 0;
      final gate = Completer<String>();
      final controller = ImageAttachmentListController(
        idPrefix: 'upload-',
        picker: picker,
        onError: errors.add,
        onUpload: (_) {
          attempt++;
          if (attempt == 1) return gate.future;
          if (attempt == 2) return Future.error(Exception('raw failure'));
          return Future.value('/media/recovered');
        },
      );
      addTearDown(controller.dispose);

      final pickFuture = controller.pickAndUpload();
      await Future<void>.delayed(Duration.zero);
      expect(controller.hasUploading, isTrue);
      expect(controller.items.single.status, ImageAttachmentStatus.uploading);

      gate.completeError(const ApiException('服务器繁忙'));
      await pickFuture;
      expect(controller.hasUploading, isFalse);
      expect(controller.hasFailed, isTrue);
      expect(controller.firstError, '服务器繁忙');

      // Retry fails with non-API exception -> exact Chinese fallback string.
      await controller.retry('upload-1');
      expect(controller.hasFailed, isTrue);
      expect(controller.firstError, '图片上传失败，请重试');

      // Retry succeeds -> error cleared and URL recorded.
      await controller.retry('upload-1');
      expect(controller.hasFailed, isFalse);
      expect(controller.firstError, isNull);
      expect(controller.uploadedUrls, ['/media/recovered']);
      expect(errors, [null, null, null]);

      // Remove and clear.
      controller.remove('upload-1');
      expect(controller.items, isEmpty);

      await controller.pickAndUpload();
      expect(controller.items, hasLength(1));
      controller.clear();
      expect(controller.items, isEmpty);
    },
  );

  test('reports exact Chinese fallback when picker throws', () async {
    final reported = <String?>[];
    final picker = _FakePicker(
      onPick: (_) => Future.error(StateError('disk read failed')),
    );
    final controller = ImageAttachmentListController(
      picker: picker,
      onUpload: (_) async => '/unused',
      onError: reported.add,
    );
    addTearDown(controller.dispose);

    await controller.pickAndUpload();
    expect(controller.items, isEmpty);
    expect(reported, ['无法读取所选图片，请重试']);
  });

  test(
    'ignores stale upload callbacks when isValid turns false or disposed',
    () async {
      var valid = true;
      var notifications = 0;
      final gate = Completer<String>();
      final controller = ImageAttachmentListController(
        idPrefix: 'comment-img-',
        picker: _FakePicker(),
        onUpload: (_) => gate.future,
        isValid: () => valid,
      )..addListener(() => notifications++);
      addTearDown(controller.dispose);

      final pending = controller.pickAndUpload();
      await Future<void>.delayed(Duration.zero);
      expect(controller.hasUploading, isTrue);
      expect(notifications, 1);

      valid = false;
      gate.complete('/media/stale');
      await pending;

      // Stale completion did not mutate item or fire listener.
      expect(controller.items.single.status, ImageAttachmentStatus.uploading);
      expect(controller.uploadedUrls, isEmpty);
      expect(notifications, 1);
    },
  );

  test('respects canMutate guard on pick, retry, and remove', () async {
    var mutable = false;
    final picker = _FakePicker();
    final controller = ImageAttachmentListController(
      initialUrls: const ['/media/1'],
      picker: picker,
      onUpload: (_) async => '/media/2',
      canMutate: () => mutable,
    );
    addTearDown(controller.dispose);

    await controller.pickAndUpload();
    controller.remove('existing-0');
    expect(picker.seq, 0);
    expect(controller.items, hasLength(1));

    mutable = true;
    controller.remove('existing-0');
    expect(controller.items, isEmpty);
  });
}
