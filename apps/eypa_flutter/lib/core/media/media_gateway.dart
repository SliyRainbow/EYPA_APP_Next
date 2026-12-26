abstract interface class MediaGateway {
  String keyFor(String source);
  Future<MediaGrant> preview(String source, String credential);
  void clear();
  void dispose();
}

abstract interface class ImageMediaGateway implements MediaGateway {
  Future<MediaGrant> imagePreview(String source, String credential);
}

abstract interface class WarmableMediaGateway implements MediaGateway {
  Future<void> warmUp();
}

class MediaGrant {
  const MediaGrant(
    this.uri,
    this.headers,
    this.lifetime, {
    this.protected = true,
  });
  final Uri uri;
  final Map<String, String> headers;
  final Duration lifetime;
  final bool protected;
}
