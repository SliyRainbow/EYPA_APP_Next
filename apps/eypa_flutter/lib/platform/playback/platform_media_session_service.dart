import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'media_session_service.dart';

class _MediaSessionOwnerEntry {
  _MediaSessionOwnerEntry(this.owner, this.handler);

  final Object owner;
  MediaSessionCommandHandler handler;
  MediaSessionMetadata? metadata;
  MediaSessionPlaybackState? state;
}

/// Bridges Dart media playback state with native OS media pipelines over
/// `cn.eqmemory.eypa/media_session` (HarmonyOS `AVSession` + continuous audio
/// task, Android `MediaSession` foreground service, iOS `AVAudioSession` +
/// `MPNowPlayingInfoCenter`).
class PlatformMediaSessionService implements MediaSessionService {
  PlatformMediaSessionService({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel('cn.eqmemory.eypa/media_session') {
    _channel.setMethodCallHandler(_handleCall);
  }

  static const int _maxArtworkBytes = 1024 * 1024;
  static const int _maxLyricChars = 65536;

  final MethodChannel _channel;
  final List<_MediaSessionOwnerEntry> _stack = <_MediaSessionOwnerEntry>[];

  _MediaSessionOwnerEntry? get _active => _stack.isEmpty ? null : _stack.last;

  Future<dynamic> _handleCall(MethodCall call) async {
    if (call.method != 'onCommand') return null;
    final active = _active;
    if (active == null) return null;
    final args = call.arguments;
    if (args is String && args.startsWith('seek:')) {
      final posMs = int.tryParse(args.substring(5)) ?? 0;
      active.handler.onSeek(Duration(milliseconds: posMs.clamp(0, 86400000)));
      return null;
    }
    final action = args is Map ? '${args['action'] ?? ''}' : '$args';
    switch (action) {
      case 'play':
        active.handler.onPlay();
      case 'pause':
        active.handler.onPause();
      case 'stop':
        (active.handler.onStop ?? active.handler.onPause)();
      case 'toggle':
        active.handler.onToggle();
      case 'previous':
        active.handler.onPrevious?.call();
      case 'next':
        active.handler.onNext?.call();
      case 'seek':
        final rawPos = args is Map ? args['positionMs'] : null;
        final posMs = rawPos is num
            ? rawPos.round()
            : (int.tryParse('$rawPos') ?? 0);
        active.handler.onSeek(Duration(milliseconds: posMs.clamp(0, 86400000)));
    }
    return null;
  }

  @override
  void attachOwner(Object owner, MediaSessionCommandHandler handler) {
    final previous = _active;
    if (previous != null &&
        !identical(owner, previous.owner) &&
        previous.state?.playing == true &&
        !handler.isHandoff) {
      previous.handler.onPause();
    }
    final existingIdx = _stack.indexWhere((e) => identical(e.owner, owner));
    if (existingIdx >= 0) {
      final entry = _stack.removeAt(existingIdx)..handler = handler;
      _stack.add(entry);
    } else {
      _stack.add(_MediaSessionOwnerEntry(owner, handler));
    }
  }

  @override
  void detachOwner(Object owner) {
    final wasTop = identical(_active?.owner, owner);
    _stack.removeWhere((e) => identical(e.owner, owner));
    if (_stack.isEmpty) {
      unawaited(_invokeSafe('deactivate'));
    } else if (wasTop) {
      final restored = _stack.last;
      if (restored.metadata != null) {
        unawaited(_pushMetadata(restored.metadata!));
      }
      if (restored.state != null) {
        unawaited(_pushPlaybackState(restored.state!));
      }
    }
  }

  @override
  Future<void> updateMetadata(
    Object owner,
    MediaSessionMetadata metadata,
  ) async {
    final idx = _stack.indexWhere((e) => identical(e.owner, owner));
    if (idx < 0) return;
    _stack[idx].metadata = metadata;
    if (idx == _stack.length - 1) {
      await _pushMetadata(metadata);
    }
  }

  @override
  Future<void> updatePlaybackState(
    Object owner,
    MediaSessionPlaybackState state,
  ) async {
    final idx = _stack.indexWhere((e) => identical(e.owner, owner));
    if (idx < 0) return;
    _stack[idx].state = state;
    if (idx == _stack.length - 1) {
      await _pushPlaybackState(state);
    }
  }

  Future<void> _pushMetadata(MediaSessionMetadata metadata) async {
    if (kIsWeb) return;
    final art = metadata.artworkBytes;
    final boundedArt =
        art != null && art.isNotEmpty && art.length <= _maxArtworkBytes
        ? art
        : null;
    final rawLyric = metadata.lyric;
    final boundedLyric = rawLyric != null && rawLyric.isNotEmpty
        ? (rawLyric.length <= _maxLyricChars
              ? rawLyric
              : rawLyric.substring(0, _maxLyricChars))
        : null;
    await _invokeSafe('updateMetadata', <String, Object?>{
      'assetId': metadata.assetId,
      'title': metadata.title,
      'artist': metadata.artist,
      'album': metadata.album,
      'durationMs': metadata.durationMs,
      'lyric': boundedLyric,
      'artwork': boundedArt,
      'isVideo': metadata.isVideo,
      'canSkipPrevious': metadata.canSkipPrevious,
      'canSkipNext': metadata.canSkipNext,
    });
  }

  Future<void> _pushPlaybackState(MediaSessionPlaybackState state) async {
    if (kIsWeb) return;
    await _invokeSafe('updatePlaybackState', <String, Object?>{
      'playing': state.playing,
      'buffering': state.buffering,
      'positionMs': state.positionMs.clamp(0, 86400000),
      'durationMs': state.durationMs.clamp(0, 86400000),
    });
  }

  Future<void> _invokeSafe(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Desktop / headless test hosts without a native media session plugin.
    } on PlatformException {
      // System media session errors must never interrupt local playback.
    }
  }
}
