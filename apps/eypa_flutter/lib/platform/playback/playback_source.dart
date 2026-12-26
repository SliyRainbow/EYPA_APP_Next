abstract interface class PlaybackSource {
  Uri get uri;
  Future<void> close();
}

abstract interface class MediaTransport {
  Future<PlaybackSource> open(String source);
  Future<void> close();
}
