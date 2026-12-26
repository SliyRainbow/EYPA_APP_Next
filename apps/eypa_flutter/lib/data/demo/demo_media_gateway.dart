import '../../core/media/media_gateway.dart';
import '../../core/network/api_client.dart';

class DemoMediaGateway implements MediaGateway {
  @override
  String keyFor(String source) => source;
  @override
  Future<MediaGrant> preview(String source, String credential) async =>
      throw const ApiException('离线演示不请求在线媒体');
  @override
  void clear() {}
  @override
  void dispose() {}
}
