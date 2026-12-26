import 'package:flutter/services.dart';
import 'share_service.dart';

class PlatformShareService implements ShareService {
  const PlatformShareService();
  static const _channel = MethodChannel('cn.eqmemory.eypa/sharing');

  @override
  Future<void> shareLink(Uri url, {required String title}) async {
    if (url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.toString().length > 8192) {
      throw const ShareUnavailable();
    }
    final caption = String.fromCharCodes(
      title.runes.take(300),
    ).replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
    try {
      await _channel.invokeMethod<void>('shareLink', {
        'url': url.toString(),
        'title': caption.isEmpty ? 'EYPA 作品' : caption,
      });
    } on MissingPluginException {
      throw const ShareUnavailable();
    } on PlatformException {
      throw const ShareUnavailable();
    }
  }
}
