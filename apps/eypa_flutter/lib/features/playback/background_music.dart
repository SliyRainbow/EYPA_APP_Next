import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../app/app_settings.dart';
import '../../domain/models/resource.dart';
import '../../platform/playback/media_session_service.dart';
import '../../platform/playback/playback_adapter.dart';
import 'music_shuffle_queue.dart';

/// Detached active music player returned to a reopened detail route.
typedef ReattachedMusicPlayer = ({
  PlaybackAdapter player,
  int episode,
  String? source,
  bool shuffleEnabled,
  List<int> shuffleOrder,
  int shuffleCursor,
});

/// Owns at most one music player after its detail route is removed.
/// Keeps no page, BuildContext, transport grant or view model.
class BackgroundMusic extends ChangeNotifier {
  BackgroundMusic(this._service, {math.Random? random})
    : _shuffleQueue = MusicShuffleQueue(random: random);
  final MediaSessionService _service;
  final MusicShuffleQueue _shuffleQueue;
  PlaybackAdapter? _player;
  Resource? _resource;
  List<Episode> _tracks = const [];
  int _index = 0, _revision = 0, _completedRevision = -1;
  MusicRepeatMode _repeatMode = MusicRepeatMode.off;
  bool _autoPlayNext = false;
  MediaSessionMetadata? _metadata;
  String? _error;
  (bool, bool, int)? _lastState;
  int _lastPosition = 0;
  final _clock = Stopwatch();
  bool _closed = false;
  bool _queued = false;
  bool _selecting = false;

  bool get active => _player != null;
  Resource? get resource => _resource;
  String get title => _metadata?.title ?? '';
  String get artist => _metadata?.artist ?? '';
  String get album => _metadata?.album ?? '';
  String get cover => _resource?.cover ?? '';
  int get trackIndex => _index;
  MusicRepeatMode get repeatMode => _repeatMode;
  bool get autoPlayNext => _autoPlayNext;
  bool get shuffleEnabled => _shuffleQueue.enabled;
  List<int> get shuffleOrder => _shuffleQueue.order;
  int get shuffleCursor => _shuffleQueue.cursor;
  bool get playing => _player?.playing ?? false;
  bool get hasPrevious => _shuffleQueue.hasPrevious(_index);
  bool get hasNext => _shuffleQueue.hasNext(_index);
  String? get error => _error;
  Listenable? get playbackListenable => _player;

  Duration get position => _player?.position ?? Duration.zero;

  Duration get duration {
    final playerDuration = _player?.duration ?? Duration.zero;
    if (playerDuration > Duration.zero) return playerDuration;
    final metaMs = _metadata?.durationMs ?? 0;
    if (metaMs > 0) return Duration(milliseconds: metaMs);
    if (_index >= 0 && _index < _tracks.length) {
      final trackMs = _tracks[_index].durationMs ?? 0;
      if (trackMs > 0) return Duration(milliseconds: trackMs);
    }
    return Duration.zero;
  }

  double get progress {
    final total = duration.inMilliseconds;
    if (total <= 0) return 0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  bool hasPlayerFor(int resourceId) =>
      _player != null && _resource?.id == resourceId;

  // Handoff happens during route disposal. Avoid dirtying the shell while
  // Flutter is finalizing the element tree.
  void _changed() {
    if (_queued || _closed) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      if (!_closed) notifyListeners();
    });
  }

  void opening(PlaybackAdapter next) {
    if (_player != null && !identical(next, _player)) stop();
  }

  bool retain(
    PlaybackAdapter player,
    MediaSessionMetadata metadata,
    List<Episode> queue,
    int index, {
    Resource? resource,
    MusicRepeatMode repeatMode = MusicRepeatMode.off,
    bool autoPlayNext = false,
    bool shuffleEnabled = false,
    List<int>? shuffleOrder,
    int? shuffleCursor,
  }) {
    if (_closed ||
        metadata.isVideo ||
        !player.playing ||
        !player.initialized ||
        index < 0 ||
        index >= queue.length) {
      return false;
    }
    stop();
    _resource = resource;
    _tracks = List.unmodifiable(queue);
    _index = index;
    _repeatMode = repeatMode;
    _autoPlayNext = autoPlayNext;
    _shuffleQueue.restore(
      trackCount: _tracks.length,
      enabled: shuffleEnabled,
      activeIndex: index,
      order: shuffleOrder,
      cursor: shuffleCursor,
    );
    _completedRevision = -1;
    _selecting = false;
    _player = player;
    _metadata = metadata;
    _error = null;
    final shouldLoop = repeatMode == MusicRepeatMode.one;
    if (player.looping != shouldLoop) {
      unawaited(player.setLooping(shouldLoop));
    }
    _service.attachOwner(
      this,
      MediaSessionCommandHandler(
        onPlay: () => unawaited(player.play()),
        onPause: () => unawaited(player.pause()),
        onToggle: toggle,
        onSeek: (value) => unawaited(player.seek(value)),
        onPrevious: previous,
        onNext: next,
        onStop: stop,
        isHandoff: true,
      ),
    );
    player.addListener(_sync);
    unawaited(_service.updateMetadata(this, metadata));
    _sync();
    return true;
  }

  /// Detaches background ownership for [resourceId] without disposing the
  /// active [PlaybackAdapter], so [ResourceDetailScreen] can reattach cleanly.
  ReattachedMusicPlayer? takePlayerFor(int resourceId) {
    final player = _player;
    final currentResource = _resource;
    if (player == null ||
        currentResource == null ||
        currentResource.id != resourceId) {
      return null;
    }
    final episodeIndex = _index;
    final activeSource = (episodeIndex >= 0 && episodeIndex < _tracks.length)
        ? _tracks[episodeIndex].url
        : player.currentSource;
    final shuffleEnabled = _shuffleQueue.enabled;
    final shuffleOrder = _shuffleQueue.order;
    final shuffleCursor = _shuffleQueue.cursor;
    _revision++;
    _completedRevision = -1;
    _selecting = false;
    _repeatMode = MusicRepeatMode.off;
    _autoPlayNext = false;
    _shuffleQueue.reset();
    _player = null;
    _resource = null;
    _metadata = null;
    _tracks = const [];
    _index = 0;
    _error = null;
    _lastState = null;
    _clock.stop();
    _service.detachOwner(this);
    player.removeListener(_sync);
    _changed();
    return (
      player: player,
      episode: episodeIndex,
      source: activeSource,
      shuffleEnabled: shuffleEnabled,
      shuffleOrder: shuffleOrder,
      shuffleCursor: shuffleCursor,
    );
  }

  void toggle() => unawaited(_player?.toggle());

  void previous() {
    final target = _shuffleQueue.previous(_index);
    if (target != null) unawaited(_select(target));
  }

  void next() {
    final target = _shuffleQueue.next(_index);
    if (target != null) unawaited(_select(target));
  }

  Future<void> retry() async {
    final player = _player;
    if (_closed || player == null || _index < 0 || _index >= _tracks.length) {
      return;
    }
    final track = _tracks[_index];
    if (track.url.isEmpty) return;
    final token = ++_revision;
    _error = null;
    _lastState = null;
    _changed();
    await player.open(track.url);
    if (_closed || token != _revision || !identical(_player, player)) return;
    if (player.error != null) {
      _error = player.error;
      _changed();
      return;
    }
    if (player.initialized) await player.play();
  }

  Future<void> _select(int index) async {
    final player = _player;
    final old = _metadata;
    if (player == null || old == null || index < 0 || index >= _tracks.length) {
      return;
    }
    final track = _tracks[index];
    if (track.url.isEmpty) {
      _shuffleQueue.selectTrack(_index);
      return;
    }
    final token = ++_revision;
    _completedRevision = -1;
    _selecting = true;
    _index = index;
    _shuffleQueue.selectTrack(index);
    _error = null;
    final metadata = MediaSessionMetadata(
      assetId:
          '${old.assetId.split(':').first}:${track.id > 0 ? track.id : index}',
      title: track.title.trim().isEmpty ? '第 ${index + 1} 首' : track.title,
      artist: track.artist.isEmpty ? old.artist : track.artist,
      album: old.album,
      durationMs: track.durationMs ?? 0,
      artworkBytes: old.artworkBytes,
      canSkipPrevious: hasPrevious,
      canSkipNext: hasNext,
    );
    _metadata = metadata;
    _lastState = null;
    unawaited(_service.updateMetadata(this, metadata));
    _changed();
    try {
      await player.open(track.url);
      if (_closed || token != _revision || !identical(_player, player)) return;
      if (player.error != null) {
        _error = player.error;
        _changed();
        return;
      }
      final resolvedDurationMs = player.duration.inMilliseconds;
      if (resolvedDurationMs > 0 && metadata.durationMs <= 0) {
        final updated = MediaSessionMetadata(
          assetId: metadata.assetId,
          title: metadata.title,
          artist: metadata.artist,
          album: metadata.album,
          durationMs: resolvedDurationMs,
          artworkBytes: metadata.artworkBytes,
          canSkipPrevious: metadata.canSkipPrevious,
          canSkipNext: metadata.canSkipNext,
        );
        _metadata = updated;
        unawaited(_service.updateMetadata(this, updated));
        _changed();
      }
      if (player.initialized) await player.play();
    } finally {
      if (token == _revision) _selecting = false;
    }
  }

  Future<void> _restartCurrentTrack(PlaybackAdapter player) async {
    final token = _revision;
    await player.seek(Duration.zero);
    if (_closed || token != _revision || !identical(_player, player)) return;
    if (player.initialized && player.error == null) {
      await player.play();
    }
  }

  bool _checkTrackCompletion(PlaybackAdapter player) {
    if (_selecting) return false;
    final dur = player.duration;
    final pos = player.position;
    final atEnd =
        player.initialized &&
        player.error == null &&
        !player.looping &&
        dur >= const Duration(seconds: 1) &&
        pos >= dur - const Duration(milliseconds: 350) &&
        (!player.playing || pos >= dur);

    if (!atEnd) {
      if (dur > const Duration(seconds: 2) &&
          pos < dur - const Duration(seconds: 2)) {
        _completedRevision = -1;
      }
      return false;
    }

    if (_completedRevision == _revision) return false;

    switch (_repeatMode) {
      case MusicRepeatMode.one:
        return false;
      case MusicRepeatMode.all:
        if (_tracks.isEmpty) return false;
        _completedRevision = _revision;
        final nextIndex = _shuffleQueue.next(_index);
        if (nextIndex != null) {
          unawaited(_select(nextIndex));
          return true;
        }
        final wrappedIndex = _shuffleQueue.wrapForRepeatAll(_index);
        if (wrappedIndex != null) {
          unawaited(_select(wrappedIndex));
          return true;
        }
        unawaited(_restartCurrentTrack(player));
        return true;
      case MusicRepeatMode.off:
        if (!_autoPlayNext) return false;
        final nextIndex = _shuffleQueue.next(_index);
        if (nextIndex == null) return false;
        _completedRevision = _revision;
        unawaited(_select(nextIndex));
        return true;
    }
  }

  void _sync() {
    final player = _player;
    if (player == null) return;
    final playerError = player.error;
    if (playerError != null) {
      if (_error != playerError) {
        _error = playerError;
        _clock.stop();
        _changed();
      }
      return;
    }
    if (_error != null) {
      _error = null;
      _changed();
    }
    if (_checkTrackCompletion(player)) return;
    final pos = player.position.inMilliseconds;
    final state = (
      player.playing,
      player.buffering,
      player.duration.inMilliseconds,
    );
    final elapsed = _clock.elapsedMilliseconds;
    final estimated = _lastPosition + ((_lastState?.$1 ?? false) ? elapsed : 0);
    if (state == _lastState &&
        (estimated - pos).abs() < 1500 &&
        elapsed < 15000) {
      return;
    }
    if (state != _lastState) _changed();
    _lastState = state;
    _lastPosition = pos;
    _clock
      ..reset()
      ..start();
    unawaited(
      _service.updatePlaybackState(
        this,
        MediaSessionPlaybackState(
          playing: player.playing,
          buffering: player.buffering,
          positionMs: pos,
          durationMs: state.$3,
        ),
      ),
    );
  }

  void stop() {
    final player = _player;
    if (player == null) return;
    _revision++;
    _completedRevision = -1;
    _selecting = false;
    _repeatMode = MusicRepeatMode.off;
    _autoPlayNext = false;
    _shuffleQueue.reset();
    _player = null;
    _resource = null;
    _metadata = null;
    _tracks = const [];
    _index = 0;
    _error = null;
    _lastState = null;
    _clock.stop();
    _service.detachOwner(this);
    player.removeListener(_sync);
    player.dispose();
    _changed();
  }

  @override
  void dispose() {
    _closed = true;
    stop();
    super.dispose();
  }
}
