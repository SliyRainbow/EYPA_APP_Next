import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:eypa/platform/playback/playback_source.dart';

class VideoPlayerAdapter extends PlaybackAdapter {
  VideoPlayerAdapter(
    this.transport,
    this.session, {
    this.deferBackgroundLoads,
    this.shouldAutoPlay,
    this.backgroundAudio = false,
    this.onOpen,
  }) {
    _generation = session.generation;
    session.addListener(_sessionChanged);
  }
  final MediaTransport transport;
  final Session session;
  final VoidCallback Function()? deferBackgroundLoads;
  final bool Function()? shouldAutoPlay;
  final bool backgroundAudio;
  final ValueChanged<PlaybackAdapter>? onOpen;
  Completer<void>? _cancelOpen;
  VoidCallback? _resumeBackgroundLoads;
  late int _generation;
  VideoPlayerController? _controller;
  PlaybackSource? _source;
  String? _currentSource;
  int _revision = 0;
  bool _disposed = false;
  double _preferredSpeed = 1.0;
  double _preferredVolume = 1.0;
  bool _preferredLooping = false;
  String? _error;
  @override
  bool get initialized => _controller?.value.isInitialized ?? false;
  @override
  bool get playing => _controller?.value.isPlaying ?? false;
  @override
  bool get buffering => _controller?.value.isBuffering ?? false;
  @override
  Duration get position => _controller?.value.position ?? Duration.zero;
  @override
  Duration get duration => _controller?.value.duration ?? Duration.zero;
  @override
  Duration get bufferedPosition {
    final ranges = _controller?.value.buffered;
    if (ranges == null || ranges.isEmpty) return Duration.zero;
    return ranges.last.end;
  }

  @override
  double get aspectRatio =>
      initialized ? _controller!.value.aspectRatio : 16 / 9;
  @override
  double get playbackSpeed =>
      _controller?.value.playbackSpeed ?? _preferredSpeed;
  @override
  double get volume => _controller?.value.volume ?? _preferredVolume;
  @override
  bool get looping => _controller?.value.isLooping ?? _preferredLooping;
  @override
  String? get currentSource => _currentSource;
  static String _platformErrorMessage(PlatformException error) {
    final text = '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
        .toLowerCase();
    if (text.contains('5400106') ||
        text.contains('unsupport') ||
        text.contains('codec') ||
        text.contains('hevc')) {
      return '当前设备不支持该视频编码格式，可点击下方下载观看';
    }
    return '设备播放器未能打开此视频，请重新加载';
  }

  @override
  String? get error {
    if (_error != null) return _error;
    if (_controller?.value.hasError == true) {
      final desc = (_controller?.value.errorDescription ?? '').toLowerCase();
      if (desc.contains('5400106') ||
          desc.contains('unsupport') ||
          desc.contains('codec')) {
        return '当前设备不支持该视频编码格式，可点击下方下载观看';
      }
      return '播放失败，请重新加载';
    }
    return null;
  }

  @override
  Future<void> open(String source) async {
    final revision = ++_revision;
    final owner = session.generation;
    await _release();
    if (_disposed || revision != _revision || owner != session.generation) {
      return;
    }
    onOpen?.call(this);
    _currentSource = source;
    final resumeBackgroundLoads = deferBackgroundLoads?.call();
    _resumeBackgroundLoads = resumeBackgroundLoads;
    _error = null;
    _notify();
    PlaybackSource? route;
    VideoPlayerController? controller;
    try {
      if (source.startsWith('demo:')) throw const ApiException('离线演示不包含视频文件');
      route = await transport.open(source);
      if (_disposed || revision != _revision || owner != session.generation) {
        await route.close();
        return;
      }
      _source = route;
      final cancelled = Completer<void>();
      _cancelOpen = cancelled;
      controller = VideoPlayerController.networkUrl(
        route.uri,
        videoPlayerOptions: backgroundAudio
            ? VideoPlayerOptions(allowBackgroundPlayback: true)
            : null,
      );
      _controller = controller;
      // MP4 metadata and the native player's initial buffer can outlast one
      // network request. The transport separately bounds connection time and
      // idle reads, so active, slower streams retain time to become playable.
      await Future.any<void>([
        controller.initialize(),
        cancelled.future,
      ]).timeout(const Duration(minutes: 2));
      if (_disposed || revision != _revision || owner != session.generation) {
        return;
      }
      _cancelOpen = null;
      controller.addListener(_notify);
      if ((_preferredVolume - 1.0).abs() > 0.001) {
        await controller.setVolume(_preferredVolume);
      }
      if (revision != _revision) return;
      if (_preferredLooping) {
        await controller.setLooping(true);
      }
      if (revision != _revision) return;
      if ((_preferredSpeed - 1.0).abs() > 0.001) {
        await controller.setPlaybackSpeed(_preferredSpeed);
      }
      if (revision != _revision) return;
      if (shouldAutoPlay?.call() == true) {
        await controller.play();
      }
      _notify();
    } catch (exception) {
      if (revision == _revision) await _release();
      if (!_disposed && revision == _revision) {
        _error = switch (exception) {
          ApiException() => exception.message,
          TimeoutException() =>
            route == null ? '媒体连接超时，请检查网络后重试' : '播放器加载超时，请重新加载',
          FormatException() || ArgumentError() => '媒体地址或响应格式无效',
          PlatformException() => _platformErrorMessage(exception),
          _ => route == null ? '无法连接媒体服务，请检查网络' : '暂时无法播放，请重新加载',
        };
        _notify();
      }
    } finally {
      if (revision == _revision &&
          identical(_resumeBackgroundLoads, resumeBackgroundLoads)) {
        resumeBackgroundLoads?.call();
        _resumeBackgroundLoads = null;
      }
    }
  }

  @override
  Future<void> play() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (!controller.value.isPlaying) {
      await _control(controller, controller.play);
    }
  }

  @override
  Future<void> toggle() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    await _control(
      controller,
      () => controller.value.isPlaying ? controller.pause() : controller.play(),
    );
  }

  @override
  Future<void> pause() async {
    final controller = _controller;
    if (controller != null) await _control(controller, controller.pause);
  }

  @override
  Future<void> seek(Duration position) async {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      final milliseconds = position.inMilliseconds.clamp(
        0,
        controller.value.duration.inMilliseconds,
      );
      await _control(
        controller,
        () => controller.seekTo(Duration(milliseconds: milliseconds)),
      );
    }
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.25, 3.0);
    _preferredSpeed = clamped;
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      await _control(controller, () => controller.setPlaybackSpeed(clamped));
    } else {
      _notify();
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _preferredVolume = clamped;
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      await _control(controller, () => controller.setVolume(clamped));
    } else {
      _notify();
    }
  }

  @override
  Future<void> setLooping(bool loop) async {
    _preferredLooping = loop;
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      await _control(controller, () => controller.setLooping(loop));
    } else {
      _notify();
    }
  }

  Future<void> _control(
    VideoPlayerController controller,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (_) {
      if (!_disposed && identical(controller, _controller)) {
        _error = '播放操作失败，请重新加载';
        _notify();
      }
    }
  }

  @override
  Widget surface() =>
      initialized ? VideoPlayer(_controller!) : const SizedBox.shrink();
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _sessionChanged() {
    if (_generation == session.generation) return;
    _generation = session.generation;
    _revision++;
    unawaited(_release());
    _error = '登录状态已改变，请重新加载';
    _notify();
  }

  Future<void> _release() async {
    _resumeBackgroundLoads?.call();
    _resumeBackgroundLoads = null;
    final controller = _controller;
    final route = _source;
    _controller = null;
    _source = null;
    _currentSource = null;
    final cancelled = _cancelOpen;
    _cancelOpen = null;
    cancelled?.complete();
    controller?.removeListener(_notify);
    // The plugin may still be waiting for a native player ID. Shut down
    // transport immediately and let dispose finish when that ID arrives.
    final cleanup = controller?.dispose().catchError((Object _) {});
    await route?.close().catchError((Object _) {});
    if (cancelled == null) {
      await cleanup;
    } else {
      unawaited(cleanup);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    session.removeListener(_sessionChanged);
    unawaited(_release());
    super.dispose();
  }
}
