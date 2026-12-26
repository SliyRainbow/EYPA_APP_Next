/// Presents the operating system's share UI. Completion does not imply delivery.
abstract interface class ShareService {
  Future<void> shareLink(Uri url, {required String title});
}

class ShareUnavailable implements Exception {
  const ShareUnavailable();
  @override
  String toString() => '暂时无法打开系统分享，你可以复制链接。';
}
