import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/repositories/resource_repository.dart';
import 'package:http/http.dart' as http;

Future<void> publicMediaCheck(
  MediaAccessCoordinator media,
  String source,
) async {
  final grant = await media.authorize(source);
  final transport = http.Client();
  try {
    final request = http.Request('HEAD', grant.uri)
      ..followRedirects = false
      ..headers.addAll(grant.headers);
    final response = await transport
        .send(request)
        .timeout(const Duration(seconds: 20));
    await readBounded(
      response.stream,
      64 * 1024,
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw ApiException(
        'NEXT 媒体预检失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
  } finally {
    transport.close();
  }
}

Future<Resource> publicVideo(ResourceRepository resources) async {
  final page = await resources.page(1, category: ResourceKind.video.index);
  for (final summary in page.items.take(5)) {
    try {
      final detail = await resources.detail(summary.id);
      if (detail.episodes.isNotEmpty) return detail;
    } on ApiException catch (error) {
      if (error.statusCode != 403 && error.statusCode != 404) rethrow;
    }
  }
  throw const ApiException('NEXT 当前未提供可验证的公开视频');
}
