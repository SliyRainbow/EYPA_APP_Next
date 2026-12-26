import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../domain/models/download_request.dart';
import '../../platform/files/file_store.dart';
import '../auth/session.dart';
import '../network/api_client.dart';
import 'download_gateway.dart';

/// A user action obtains one grant and sends one download GET. It never
/// replays a consumed ticket, uses preview bytes, or buffers a complete file.
class DownloadService {
  DownloadService({
    required this.gateway,
    required this.files,
    required this.session,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;
  final DownloadGateway gateway;
  final FileStore files;
  final Session session;
  final http.Client Function() _clientFactory;
  http.Client? _active;
  bool _busy = false, _cancelled = false;
  bool get busy => _busy;
  void cancel() {
    _cancelled = true;
    _active?.close();
  }

  Future<bool> save(
    DownloadRequest resource,
    void Function(int received, int? total) progress,
  ) async {
    if (_busy) throw const ApiException('另一个下载正在进行');
    _busy = true;
    _cancelled = false;
    final owner = session.generation, credential = session.token;
    WritableDocument? document;
    void identityChanged() {
      if (session.generation != owner) cancel();
    }

    void check() {
      if (_cancelled || session.generation != owner) {
        throw const ApiException('下载已取消');
      }
    }

    session.addListener(identityChanged);
    try {
      // Choose a destination before obtaining a short-lived, single-use grant.
      document = await files.create(safeFileName(resource.name));
      if (document == null) return false;
      check();
      final transport = _active = _clientFactory();
      final grant = await gateway.grant(resource, credential);
      check();
      if (grant.uri.scheme != 'https' || grant.uri.userInfo.isNotEmpty) {
        throw const ApiException('下载授权地址无效');
      }
      final request = http.Request('GET', grant.uri)
        ..followRedirects = false
        ..headers.addAll(grant.headers);
      final response = await sendHttpRequest(
        transport,
        request,
      ).timeout(const Duration(seconds: 30));
      check();
      if (response.statusCode != 200) {
        await readBounded(
          response.stream,
          64 * 1024,
        ).timeout(const Duration(seconds: 20));
        throw ApiException(
          '下载被服务器拒绝，请检查权限和下载额度',
          statusCode: response.statusCode,
        );
      }
      final total = response.contentLength;
      var received = 0;
      progress(0, total);
      final updates = Stopwatch()..start();
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        check();
        final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        for (var offset = 0; offset < bytes.length; offset += 64 * 1024) {
          check();
          final end = math.min(bytes.length, offset + 64 * 1024);
          await document.write(Uint8List.sublistView(bytes, offset, end));
          received += end - offset;
        }
        if (updates.elapsedMilliseconds >= 100) {
          progress(received, total);
          updates.reset();
        }
      }
      check();
      if (total != null && received != total) {
        throw const ApiException('下载中断，文件不完整');
      }
      await document.finish();
      document = null;
      progress(received, total);
      return true;
    } on ApiException {
      rethrow;
    } on FormatException {
      throw const ApiException('下载服务返回了无效数据');
    } on TimeoutException {
      throw const ApiException('下载超时，本次下载不会自动重试');
    } on http.ClientException {
      throw ApiException(_cancelled ? '下载已取消' : '下载中断，本次下载不会自动重试');
    } finally {
      session.removeListener(identityChanged);
      _active?.close();
      _active = null;
      try {
        await document?.abort();
      } catch (_) {
        /* Keep the original failure. */
      }
      _busy = false;
    }
  }
}

String safeFileName(String value) {
  var result = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f]'), '_')
      .trim();
  result = result.replaceAll(RegExp(r'[. ]+$'), '');
  if (result.isEmpty ||
      RegExp(
        r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
        caseSensitive: false,
      ).hasMatch(result)) {
    result = 'EYPA-附件';
  }
  return result.length > 180 ? result.substring(0, 180) : result;
}
