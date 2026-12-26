import '../../domain/models/download_request.dart';

abstract interface class DownloadGateway {
  Future<DownloadGrant> grant(DownloadRequest resource, String credential);
}

class DownloadGrant {
  const DownloadGrant(this.uri, this.headers);
  final Uri uri;
  final Map<String, String> headers;
}
