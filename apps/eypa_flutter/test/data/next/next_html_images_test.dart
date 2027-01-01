import 'dart:typed_data';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_html_images.dart';
import 'package:eypa/data/next/next_media_uploader.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/next_fixture.dart';

class _StubMediaUploader extends NextMediaUploader {
  _StubMediaUploader(super.client, this.resultUrl);

  final String resultUrl;
  UploadableImage? lastUploadedImage;

  @override
  Future<String> uploadPublicImage(
    UploadableImage image, {
    MediaUploadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    lastUploadedImage = image;
    return resultUrl;
  }
}

void main() {
  final sampleImage = UploadableImage(
    bytes: Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47]),
    fileName: 'sample.png',
    mimeType: 'image/png',
  );

  group('validateNextImageUrls', () {
    test('trims whitespace, skips empty strings, and keeps safe URLs', () {
      final result = validateNextImageUrls(
        const [
          '  /api/v1/media/42/content  ',
          '',
          '   ',
          '\thttps://cdn.example.com/a/b.png?w=640\n',
          'http://example.com/img.jpg',
        ],
        maxCount: 6,
        maxCountMessage: '最多上传 6 张图片',
      );

      expect(result, const [
        '/api/v1/media/42/content',
        'https://cdn.example.com/a/b.png?w=640',
        'http://example.com/img.jpg',
      ]);
    });

    test('returns an empty list when input is empty or only whitespace', () {
      expect(
        validateNextImageUrls(
          const [],
          maxCount: 6,
          maxCountMessage: '最多上传 6 张图片',
        ),
        isEmpty,
      );
      expect(
        validateNextImageUrls(
          const ['', '   '],
          maxCount: 6,
          maxCountMessage: '最多上传 6 张图片',
        ),
        isEmpty,
      );
    });

    test('allows exactly maxCount images and rejects exceeding maxCount', () {
      final six = List.generate(6, (i) => '/api/v1/media/${i + 1}/content');
      expect(
        validateNextImageUrls(
          six,
          maxCount: 6,
          maxCountMessage: '单条评论最多上传 6 张图片',
        ),
        six,
      );

      final seven = List.generate(7, (i) => '/api/v1/media/${i + 1}/content');
      expect(
        () => validateNextImageUrls(
          seven,
          maxCount: 6,
          maxCountMessage: '单条评论最多上传 6 张图片',
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            '单条评论最多上传 6 张图片',
          ),
        ),
      );
      expect(
        () => validateNextImageUrls(
          seven,
          maxCount: 6,
          maxCountMessage: '最多上传 6 张图片',
        ),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', '最多上传 6 张图片'),
        ),
      );
    });

    test('enforces maxCount before skipping empty entries', () {
      expect(
        () => validateNextImageUrls(
          const ['/api/v1/media/1/content', '', '   '],
          maxCount: 2,
          maxCountMessage: '最多上传 2 张图片',
        ),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', '最多上传 2 张图片'),
        ),
      );
    });

    test('rejects unsafe URLs with ApiException', () {
      const unsafeUrls = [
        'javascript:alert(1)',
        'data:image/png;base64,AAA',
        '//evil.example/a.png',
        '/api/v1/media/../secret/content',
        '/other/path/pic.png',
        'https://cdn.example.com/a"b.png',
      ];
      for (final unsafeUrl in unsafeUrls) {
        expect(
          () => validateNextImageUrls(
            [unsafeUrl],
            maxCount: 6,
            maxCountMessage: '最多上传 6 张图片',
          ),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              '包含无效的图片地址',
            ),
          ),
          reason: 'Expected unsafe URL to be rejected: $unsafeUrl',
        );
      }
    });
  });

  group('uploadSafeNextPublicImage', () {
    test('returns safe URL produced by NextMediaUploader', () async {
      final fixture = NextFixture((request) {
        throw StateError('Unexpected HTTP call: ${request.url}');
      });
      addTearDown(fixture.dispose);

      final uploader = _StubMediaUploader(
        fixture.client,
        '/api/v1/media/8801/content',
      );
      final url = await uploadSafeNextPublicImage(uploader, sampleImage);

      expect(url, '/api/v1/media/8801/content');
      expect(uploader.lastUploadedImage, same(sampleImage));
    });

    test('rejects unsafe URL returned by NextMediaUploader', () async {
      final fixture = NextFixture((request) {
        throw StateError('Unexpected HTTP call: ${request.url}');
      });
      addTearDown(fixture.dispose);

      final uploader = _StubMediaUploader(
        fixture.client,
        'javascript:alert(1)',
      );

      await expectLater(
        uploadSafeNextPublicImage(uploader, sampleImage),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            '服务器返回了无效的图片地址',
          ),
        ),
      );
    });
  });
}
