import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../domain/models/resource.dart';
import '../../platform/playback/media_session_service.dart';
import '../../platform/playback/playback_adapter.dart';

/// Owns at most one music player after its detail route is removed.
/// Keeps no page, BuildContext, transport grant or view model.
class BackgroundMusic extends ChangeNotifier {
  BackgroundMusic(this._service);
  final MediaSessionService _service;
  PlaybackAdapter? _player;
  List<Episode> _tracks = const [];
  int _index = 0, _revision = 0;
  MediaSessionMetadata? _metadata;
  (bool, bool, int)? _lastState;
  int _lastPosition = 0;
  final _clock = Stopwatch();
  bool _closed = false;
  bool _queued = false;
  bool get active => _player != null;
  String get title => _metadata?.title ?? '';
  bool get playing => _player?.playing ?? false;
  bool get hasNext => _index + 1 < _tracks.length;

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
    int index,
  ) {
    if (_closed ||
        metadata.isVideo ||
        !player.playing ||
        !player.initialized ||
        index < 0 ||
        index >= queue.length) {
      return false;
    }
    stop();
    _tracks = List.unmodifiable(queue);
    _index = index;
    _player = player;
    _metadata = metadata;
    _service.attachOwner(
      this,
      MediaSessionCommandHandler(
        onPlay: () => unawaited(player.play()),
        onPause: () => unawaited(player.pause()),
        onToggle: toggle,
        onSeek: (value) => unawaited(player.seek(value)),
        onPrevious: () => unawaited(_select(_index - 1)),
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

  void toggle() => unawaited(_player?.toggle());
  void next() => unawaited(_select(_index + 1));

  Future<void> _select(int index) async {
    final player = _player;
    final old = _metadata;
    if (player == null || old == null || index < 0 || index >= _tracks.length) {
      return;
    }
    final track = _tracks[index];
    if (track.url.isEmpty) return;
    final token = ++_revision;
    _index = index;
    final metadata = MediaSessionMetadata(
      assetId:
          '${old.assetId.split(':').first}:${track.id > 0 ? track.id : index}',
      title: track.title.trim().isEmpty ? '第 ${index + 1} 首' : track.title,
      artist: track.artist.isEmpty ? old.artist : track.artist,
      album: old.album,
      durationMs: track.durationMs ?? 0,
      artworkBytes: old.artworkBytes,
      canSkipPrevious: index > 0,
      canSkipNext: hasNext,
    );
    _metadata = metadata;
    _lastState = null;
    unawaited(_service.updateMetadata(this, metadata));
    _changed();
    await player.open(track.url);
    if (token == _revision && player.initialized) await player.play();
  }

  void _sync() {
    final player = _player;
    if (player == null) return;
    final pos = player.position.inMilliseconds;
    final state = (
      player.playing,
      player.buffering,
      player.duration.inMilliseconds,
    );
    if (player.error != null) {
      final token = _revision;
      scheduleMicrotask(() {
        if (token == _revision) stop();
      });
      return;
    }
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
    _player = null;
    _metadata = null;
    _tracks = const [];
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
