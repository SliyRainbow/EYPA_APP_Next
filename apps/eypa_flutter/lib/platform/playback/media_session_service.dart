import 'package:flutter/foundation.dart';

/// Public, credential-free presentation metadata published to the OS media
/// control center (HarmonyOS `AVSession`, Android `MediaSession`, iOS
/// `MPNowPlayingInfoCenter`). Never include signed URLs or cookies here.
@immutable
class MediaSessionMetadata {
  const MediaSessionMetadata({
    required this.assetId,
    required this.title,
    required this.artist,
    this.album = '',
    this.durationMs = 0,
    this.lyric,
    this.artworkBytes,
    this.isVideo = false,
    this.canSkipPrevious = false,
    this.canSkipNext = false,
  });

  final String assetId;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? lyric;
  final Uint8List? artworkBytes;
  final bool isVideo;
  final bool canSkipPrevious;
  final bool canSkipNext;

  bool sameContentAs(MediaSessionMetadata? other) =>
      other != null &&
      assetId == other.assetId &&
      title == other.title &&
      artist == other.artist &&
      album == other.album &&
      durationMs == other.durationMs &&
      lyric == other.lyric &&
      identical(artworkBytes, other.artworkBytes) &&
      isVideo == other.isVideo &&
      canSkipPrevious == other.canSkipPrevious &&
      canSkipNext == other.canSkipNext;
}

@immutable
class MediaSessionPlaybackState {
  const MediaSessionPlaybackState({
    required this.playing,
    required this.buffering,
    required this.positionMs,
    required this.durationMs,
  });

  final bool playing;
  final bool buffering;
  final int positionMs;
  final int durationMs;
}

class MediaSessionCommandHandler {
  const MediaSessionCommandHandler({
    required this.onPlay,
    required this.onPause,
    required this.onToggle,
    required this.onSeek,
    this.onStop,
    this.isHandoff = false,
    this.onPrevious,
    this.onNext,
  });

  final VoidCallback onPlay;
  final VoidCallback onPause;
  final VoidCallback onToggle;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onStop;

  /// True only when a running player moves from its page to the app shell.
  final bool isHandoff;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
}

abstract interface class MediaSessionService {
  void attachOwner(Object owner, MediaSessionCommandHandler handler);
  void detachOwner(Object owner);
  Future<void> updateMetadata(Object owner, MediaSessionMetadata metadata);
  Future<void> updatePlaybackState(
    Object owner,
    MediaSessionPlaybackState state,
  );
}

class NoopMediaSessionService implements MediaSessionService {
  const NoopMediaSessionService();

  @override
  void attachOwner(Object owner, MediaSessionCommandHandler handler) {}

  @override
  void detachOwner(Object owner) {}

  @override
  Future<void> updateMetadata(
    Object owner,
    MediaSessionMetadata metadata,
  ) async {}

  @override
  Future<void> updatePlaybackState(
    Object owner,
    MediaSessionPlaybackState state,
  ) async {}
}
