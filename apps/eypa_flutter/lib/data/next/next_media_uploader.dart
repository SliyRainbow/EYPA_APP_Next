import 'dart:math';
import 'dart:typed_data';
import '../../core/network/api_client.dart';
import '../../domain/models/user_center.dart';
import 'next_client.dart';
import 'next_response.dart';

typedef MediaUploadProgressCallback =
    void Function(int completedBytes, int totalBytes);

/// Executes the `/api/v1/media/uploads` session protocol for public profile
/// images (`PUBLIC_IMAGE`) and private after-sales evidence (`PRIVATE_IMAGE`).
class NextMediaUploader {
  NextMediaUploader(this.client);

  final NextClient client;
  static const int _maxBytes = 15 * 1024 * 1024;
  static const int _minClientConcurrency = 1;
  static const int _maxClientConcurrency = 4;
  static const int _defaultDirectConcurrency = 3;
  static const int _defaultProxyConcurrency = 2;
  static const Set<String> _evidenceMimeTypes = {
    'image/jpeg',
    'image/png',
    'image/webp',
  };
  static final RegExp _assetIdPattern = RegExp(r'^[1-9][0-9]{0,18}$');

  Future<String> uploadPublicImage(
    UploadableImage image, {
    MediaUploadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    final uploaded = await _uploadImage(
      image,
      purpose: 'PUBLIC_IMAGE',
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    return uploaded.url;
  }

  /// Uploads a private image strictly as `PRIVATE_IMAGE` (never `PUBLIC_IMAGE`),
  /// enforcing <= 15 MB and JPEG/PNG/WebP MIME types.
  Future<({int assetId, String url, String mimeType, int byteSize})>
  uploadPrivateImage(
    UploadableImage image, {
    MediaUploadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) => _uploadImage(
    image,
    purpose: 'PRIVATE_IMAGE',
    allowedMimeTypes: _evidenceMimeTypes,
    onProgress: onProgress,
    isCancelled: isCancelled,
  );

  /// Uploads an after-sales evidence image strictly as `PRIVATE_IMAGE`
  /// (never `PUBLIC_IMAGE`), enforcing <= 15 MB and JPEG/PNG/WebP MIME types.
  Future<({int assetId, String url, String mimeType, int byteSize})>
  uploadPrivateEvidenceImage(
    UploadableImage image, {
    MediaUploadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) => uploadPrivateImage(
    image,
    onProgress: onProgress,
    isCancelled: isCancelled,
  );

  int _resolveConcurrency(dynamic rawMaxConcurrency, String strategy) {
    final parsed = number(rawMaxConcurrency);
    if (parsed > 0) {
      return parsed.clamp(_minClientConcurrency, _maxClientConcurrency);
    }
    return strategy == 'DIRECT_MULTIPART'
        ? _defaultDirectConcurrency
        : _defaultProxyConcurrency;
  }

  String? _extractETag(dynamic response) {
    if (response is! Map) return null;
    final raw = response['etag'] ?? response['eTag'] ?? response['ETag'];
    if (raw == null) return null;
    final trimmed = '$raw'.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<({int assetId, String url, String mimeType, int byteSize})>
  _uploadImage(
    UploadableImage image, {
    required String purpose,
    Set<String>? allowedMimeTypes,
    MediaUploadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    final size = image.bytes.length;
    if (size <= 0) {
      throw const ApiException('所选图片为空，请重新选择');
    }
    if (size > _maxBytes) {
      throw const ApiException('图片超过 15 MB 大小限制', statusCode: 413);
    }
    final safeName = image.fileName.trim().isEmpty
        ? 'image.jpg'
        : image.fileName.trim();
    final safeMime = image.mimeType.trim().isEmpty
        ? 'image/jpeg'
        : image.mimeType.trim().toLowerCase();
    if (allowedMimeTypes != null && !allowedMimeTypes.contains(safeMime)) {
      throw const ApiException('仅支持 JPEG、PNG 或 WebP 格式的凭证图片', statusCode: 400);
    }
    if (isCancelled?.call() == true) {
      throw const ApiException('上传已取消');
    }

    final ownerGeneration = client.session.generation;
    final session = jsonObject(
      await client.request(
        'POST',
        '/api/v1/media/uploads',
        requireLogin: true,
        extraHeaders: {'Idempotency-Key': nextUuidV4()},
        body: {
          'mediaKind': 'IMAGE',
          'originalFilename': safeName,
          'mimeType': safeMime,
          'byteSize': size,
          'purpose': purpose,
        },
      ),
    );

    if ('${session['status'] ?? ''}' == 'COMPLETED') {
      onProgress?.call(size, size);
      return _uploadedAsset(session['assetId'], safeMime, size);
    }

    final sessionId = '${session['sessionId'] ?? ''}'.trim();
    if (sessionId.isEmpty) {
      throw const ApiException('上传会话初始化失败');
    }
    final encodedSession = Uri.encodeComponent(sessionId);
    final strategy = '${session['strategy'] ?? ''}'.trim();
    final partSize = number(session['partSize']);
    final totalParts = number(session['totalParts']);
    if (partSize <= 0 || totalParts <= 0) {
      throw const ApiException('服务器返回了无效的分片配置');
    }

    final effectiveConcurrency = _resolveConcurrency(
      session['maxConcurrency'],
      strategy,
    );
    final partCount = min(totalParts, (size + partSize - 1) ~/ partSize);
    final workerCount = min(effectiveConcurrency, partCount);
    final completedParts =
        List<({int partNumber, int byteSize, String? eTag})?>.filled(
          partCount,
          null,
        );

    var nextPart = 1;
    var completedBytes = 0;
    var lastReportedBytes = 0;
    var aborted = false;
    Object? firstError;
    StackTrace? firstStackTrace;

    void recordFailure(Object error, StackTrace stackTrace) {
      if (firstError == null) {
        firstError = error;
        firstStackTrace = stackTrace;
      }
      aborted = true;
    }

    bool checkAbortState() {
      if (aborted) return true;
      if (isCancelled?.call() == true) {
        recordFailure(const ApiException('上传已取消'), StackTrace.current);
        return true;
      }
      if (client.session.generation != ownerGeneration) {
        recordFailure(const ApiException('登录状态已改变'), StackTrace.current);
        return true;
      }
      return false;
    }

    Future<void> runWorker() async {
      while (!checkAbortState()) {
        final part = nextPart;
        if (part > partCount) break;
        nextPart++;

        final start = (part - 1) * partSize;
        if (start >= size) break;
        final end = min(start + partSize, size);
        final chunk = Uint8List.sublistView(image.bytes, start, end);

        try {
          String? eTag;
          if (strategy == 'DIRECT_MULTIPART') {
            final auth = jsonObject(
              await client.request(
                'POST',
                '/api/v1/media/uploads/$encodedSession/parts/$part/authorization',
                requireLogin: true,
              ),
            );
            if (checkAbortState()) break;
            final target = Uri.tryParse('${auth['url'] ?? ''}');
            if (target == null) {
              throw const ApiException('分片直传授权地址无效');
            }
            final method = '${auth['method'] ?? 'PUT'}'.trim().toUpperCase();
            final rawHeaders = objectOrEmpty(auth['headers']);
            eTag = await client.api.putAuthorizedBytes(
              target,
              chunk,
              method: method.isEmpty ? 'PUT' : method,
              headers: {
                for (final entry in rawHeaders.entries)
                  if (entry.value != null) entry.key: '${entry.value}',
              },
            );
          } else {
            final partResponse = await client.request(
              'PUT',
              '/api/v1/media/uploads/$encodedSession/parts/$part',
              requireLogin: true,
              rawBytes: chunk,
              contentType: 'application/octet-stream',
            );
            eTag = _extractETag(partResponse);
          }

          if (checkAbortState()) break;
          completedParts[part - 1] = (
            partNumber: part,
            byteSize: chunk.length,
            eTag: eTag,
          );
          completedBytes = min(size, completedBytes + chunk.length);
          if (completedBytes >= lastReportedBytes) {
            lastReportedBytes = completedBytes;
            onProgress?.call(completedBytes, size);
          }
        } catch (error, stackTrace) {
          recordFailure(error, stackTrace);
          break;
        }
      }
    }

    try {
      await Future.wait(
        List<Future<void>>.generate(workerCount, (_) => runWorker()),
      );
    } finally {
      aborted = true;
    }

    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
    if (isCancelled?.call() == true) {
      throw const ApiException('上传已取消');
    }
    if (client.session.generation != ownerGeneration) {
      throw const ApiException('登录状态已改变');
    }

    final hasETags = completedParts.any((part) => part?.eTag != null);
    final JsonMap? completeBody = hasETags
        ? {
            'parts': [
              for (final part in completedParts)
                if (part != null)
                  {
                    'partNumber': part.partNumber,
                    'byteSize': part.byteSize,
                    'etag': ?part.eTag,
                  },
            ],
          }
        : null;

    final completion = jsonObject(
      await client.request(
        'POST',
        '/api/v1/media/uploads/$encodedSession/complete',
        requireLogin: true,
        body: completeBody,
      ),
    );
    if ('${completion['status'] ?? ''}' == 'COMPLETED') {
      return _uploadedAsset(
        completion['assetId'] ?? session['assetId'],
        safeMime,
        size,
      );
    }

    for (var attempt = 0; attempt < 25; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (isCancelled?.call() == true) {
        throw const ApiException('上传已取消');
      }
      if (client.session.generation != ownerGeneration) {
        throw const ApiException('登录状态已改变');
      }
      final current = jsonObject(
        await client.request(
          'GET',
          '/api/v1/media/uploads/$encodedSession',
          requireLogin: true,
        ),
      );
      final status = '${current['status'] ?? ''}';
      if (status == 'COMPLETED') {
        return _uploadedAsset(
          current['assetId'] ?? completion['assetId'],
          safeMime,
          size,
        );
      }
      if (status == 'FAILED' || status == 'ABORTED' || status == 'EXPIRED') {
        final reason = plainText(current['failureReason']).trim();
        throw ApiException(reason.isEmpty ? '图片处理未通过校验' : reason);
      }
    }
    throw const ApiException('图片处理超时，请稍后重试');
  }

  ({int assetId, String url, String mimeType, int byteSize}) _uploadedAsset(
    dynamic rawAssetId,
    String mimeType,
    int byteSize,
  ) {
    final assetIdText = '${rawAssetId ?? ''}'.trim();
    if (!_assetIdPattern.hasMatch(assetIdText)) {
      throw const ApiException('服务器未返回有效的媒体资产标识');
    }
    final assetId = int.parse(assetIdText);
    return (
      assetId: assetId,
      url: '/api/v1/media/$assetIdText/content',
      mimeType: mimeType,
      byteSize: byteSize,
    );
  }
}
