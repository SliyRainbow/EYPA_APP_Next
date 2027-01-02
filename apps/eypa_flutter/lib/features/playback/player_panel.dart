import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/formatters.dart';
import '../../domain/models/danmaku_settings.dart';
import '../../domain/models/resource.dart';
import '../../platform/playback/playback_adapter.dart';
import 'danmaku_control_pill.dart';
import 'danmaku_overlay.dart';
import 'subtitle_overlay.dart';
import 'subtitle_parser.dart';

enum VideoFitMode {
  contain('适应'),
  cover('铺满'),
  fill('拉伸');

  const VideoFitMode(this.label);
  final String label;
}

@immutable
class _AutoplayNotice {
  const _AutoplayNotice({
    required this.nextIndex,
    required this.nextTitle,
    required this.remainingSeconds,
  });

  final int nextIndex;
  final String nextTitle;
  final int remainingSeconds;
}

@immutable
class _LivePlayerProps {
  const _LivePlayerProps({
    required this.source,
    required this.title,
    required this.episodes,
    required this.activeEpisodeIndex,
    required this.danmakuItems,
    required this.danmakuEnabled,
    required this.danmakuSettings,
    required this.subtitleTracks,
    required this.activeSubtitleTrackId,
    required this.subtitleCues,
    required this.subtitleOffset,
    required this.subtitleLoading,
    required this.subtitleNotice,
    required this.autoPlayNext,
    required this.watchingCount,
    required this.onSelectEpisode,
    required this.onToggleAutoPlayNext,
    required this.onToggleDanmaku,
    required this.onComposeDanmaku,
    required this.onOpenDanmakuList,
    required this.onOpenDanmakuSettings,
    required this.onSelectSubtitleTrack,
    required this.onChangeSubtitleOffset,
    required this.onReport,
  });

  final String source;
  final String title;
  final List<Episode> episodes;
  final int activeEpisodeIndex;
  final List<VideoDanmakuItem> danmakuItems;
  final bool danmakuEnabled;
  final DanmakuSettings danmakuSettings;
  final List<VideoSubtitleTrack> subtitleTracks;
  final int? activeSubtitleTrackId;
  final List<SubtitleCue> subtitleCues;
  final Duration subtitleOffset;
  final bool subtitleLoading;
  final String? subtitleNotice;
  final bool autoPlayNext;
  final int watchingCount;
  final ValueChanged<int>? onSelectEpisode;
  final ValueChanged<bool>? onToggleAutoPlayNext;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onComposeDanmaku;
  final VoidCallback? onOpenDanmakuList;
  final VoidCallback? onOpenDanmakuSettings;
  final ValueChanged<int?>? onSelectSubtitleTrack;
  final ValueChanged<Duration>? onChangeSubtitleOffset;
  final VoidCallback? onReport;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _LivePlayerProps &&
          source == other.source &&
          title == other.title &&
          listEquals(episodes, other.episodes) &&
          activeEpisodeIndex == other.activeEpisodeIndex &&
          listEquals(danmakuItems, other.danmakuItems) &&
          danmakuEnabled == other.danmakuEnabled &&
          danmakuSettings == other.danmakuSettings &&
          listEquals(subtitleTracks, other.subtitleTracks) &&
          activeSubtitleTrackId == other.activeSubtitleTrackId &&
          listEquals(subtitleCues, other.subtitleCues) &&
          subtitleOffset == other.subtitleOffset &&
          subtitleLoading == other.subtitleLoading &&
          subtitleNotice == other.subtitleNotice &&
          autoPlayNext == other.autoPlayNext &&
          watchingCount == other.watchingCount &&
          onSelectEpisode == other.onSelectEpisode &&
          onToggleAutoPlayNext == other.onToggleAutoPlayNext &&
          onToggleDanmaku == other.onToggleDanmaku &&
          onComposeDanmaku == other.onComposeDanmaku &&
          onOpenDanmakuList == other.onOpenDanmakuList &&
          onOpenDanmakuSettings == other.onOpenDanmakuSettings &&
          onSelectSubtitleTrack == other.onSelectSubtitleTrack &&
          onChangeSubtitleOffset == other.onChangeSubtitleOffset &&
          onReport == other.onReport;

  @override
  int get hashCode => Object.hashAll([
    source,
    title,
    Object.hashAll(episodes),
    activeEpisodeIndex,
    Object.hashAll(danmakuItems),
    danmakuEnabled,
    danmakuSettings,
    Object.hashAll(subtitleTracks),
    activeSubtitleTrackId,
    Object.hashAll(subtitleCues),
    subtitleOffset,
    subtitleLoading,
    subtitleNotice,
    autoPlayNext,
    watchingCount,
    onSelectEpisode,
    onToggleAutoPlayNext,
    onToggleDanmaku,
    onComposeDanmaku,
    onOpenDanmakuList,
    onOpenDanmakuSettings,
    onSelectSubtitleTrack,
    onChangeSubtitleOffset,
    onReport,
  ]);
}

class PlayerPanel extends StatefulWidget {
  const PlayerPanel({
    super.key,
    required this.player,
    required this.source,
    this.audioOnly = false,
    this.poster,
    this.title = '',
    this.episodes = const [],
    this.activeEpisodeIndex = 0,
    this.onSelectEpisode,
    this.autoPlayNext = false,
    this.onToggleAutoPlayNext,
    this.autoplayCountdown = const Duration(seconds: 3),
    this.danmakuItems = const [],
    this.danmakuItemsListenable,
    this.danmakuEnabled = true,
    this.danmakuEnabledListenable,
    this.danmakuSettings = const DanmakuSettings.defaults(),
    this.onToggleDanmaku,
    this.onComposeDanmaku,
    this.onOpenDanmakuList,
    this.onOpenDanmakuSettings,
    this.subtitleTracks = const [],
    this.activeSubtitleTrackId,
    this.subtitleCues = const [],
    this.subtitleOffset = Duration.zero,
    this.subtitleLoading = false,
    this.subtitleNotice,
    this.onSelectSubtitleTrack,
    this.onChangeSubtitleOffset,
    this.resumeKey,
    this.resolveResumePosition,
    this.onSaveResumePosition,
    this.onClearResumePosition,
    this.resumeSaveInterval = const Duration(seconds: 5),
    this.watchingCount = 0,
    this.watchingCountListenable,
    this.showTopBar = false,
    this.onReport,
  });

  final PlaybackAdapter player;
  final String source;
  final bool audioOnly;
  final Widget? poster;
  final String title;
  final List<Episode> episodes;
  final int activeEpisodeIndex;
  final ValueChanged<int>? onSelectEpisode;
  final bool autoPlayNext;
  final ValueChanged<bool>? onToggleAutoPlayNext;
  final Duration autoplayCountdown;
  final List<VideoDanmakuItem> danmakuItems;
  final ValueListenable<List<VideoDanmakuItem>>? danmakuItemsListenable;
  final bool danmakuEnabled;
  final ValueListenable<bool>? danmakuEnabledListenable;
  final DanmakuSettings danmakuSettings;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onComposeDanmaku;
  final VoidCallback? onOpenDanmakuList;
  final VoidCallback? onOpenDanmakuSettings;
  final List<VideoSubtitleTrack> subtitleTracks;
  final int? activeSubtitleTrackId;
  final List<SubtitleCue> subtitleCues;
  final Duration subtitleOffset;
  final bool subtitleLoading;
  final String? subtitleNotice;
  final ValueChanged<int?>? onSelectSubtitleTrack;
  final ValueChanged<Duration>? onChangeSubtitleOffset;
  final String? resumeKey;
  final Duration? Function(Duration duration)? resolveResumePosition;
  final void Function(Duration position, Duration duration)?
  onSaveResumePosition;
  final VoidCallback? onClearResumePosition;
  final Duration resumeSaveInterval;
  final int watchingCount;
  final ValueListenable<int>? watchingCountListenable;
  final bool showTopBar;
  final VoidCallback? onReport;

  @override
  State<PlayerPanel> createState() => _PlayerPanelState();
}

class _PlayerPanelState extends State<PlayerPanel> {
  static const Duration _resumeEdgeThreshold = Duration(seconds: 5);

  late final ValueNotifier<_LivePlayerProps> _liveProps = ValueNotifier(
    _snapshotFromWidget(),
  );
  final ValueNotifier<VideoFitMode> _fitMode = ValueNotifier(
    VideoFitMode.contain,
  );
  final ValueNotifier<Duration?> _resumeNotice = ValueNotifier<Duration?>(null);
  final ValueNotifier<_AutoplayNotice?> _autoplayNotice =
      ValueNotifier<_AutoplayNotice?>(null);

  bool _fullscreenActive = false;
  int _openRevision = 0;
  bool _resumeApplied = false;
  bool _autoplayDismissed = false;
  bool _wasPlaying = false;
  DateTime? _lastResumeSaveAt;
  int _lastSavedPositionSec = -1;
  Timer? _resumeNoticeTimer;
  Timer? _autoplayTimer;

  List<VideoDanmakuItem> get _effectiveDanmakuItems =>
      widget.danmakuItemsListenable?.value ?? widget.danmakuItems;
  bool get _effectiveDanmakuEnabled =>
      widget.danmakuEnabledListenable?.value ?? widget.danmakuEnabled;
  int get _effectiveWatchingCount =>
      widget.watchingCountListenable?.value ?? widget.watchingCount;

  _LivePlayerProps _snapshotFromWidget() => _LivePlayerProps(
    source: widget.source,
    title: widget.title,
    episodes: widget.episodes,
    activeEpisodeIndex: widget.activeEpisodeIndex,
    danmakuItems: _effectiveDanmakuItems,
    danmakuEnabled: _effectiveDanmakuEnabled,
    danmakuSettings: widget.danmakuSettings,
    subtitleTracks: widget.subtitleTracks,
    activeSubtitleTrackId: widget.activeSubtitleTrackId,
    subtitleCues: widget.subtitleCues,
    subtitleOffset: widget.subtitleOffset,
    subtitleLoading: widget.subtitleLoading,
    subtitleNotice: widget.subtitleNotice,
    autoPlayNext: widget.autoPlayNext,
    watchingCount: _effectiveWatchingCount,
    onSelectEpisode: widget.onSelectEpisode,
    onToggleAutoPlayNext: widget.onToggleAutoPlayNext,
    onToggleDanmaku: widget.onToggleDanmaku,
    onComposeDanmaku: widget.onComposeDanmaku,
    onOpenDanmakuList: widget.onOpenDanmakuList,
    onOpenDanmakuSettings: widget.onOpenDanmakuSettings,
    onSelectSubtitleTrack: widget.onSelectSubtitleTrack,
    onChangeSubtitleOffset: widget.onChangeSubtitleOffset,
    onReport: widget.onReport,
  );

  void _attachLiveRoomListeners() {
    widget.danmakuItemsListenable?.addListener(_onLiveRoomChanged);
    widget.danmakuEnabledListenable?.addListener(_onLiveRoomChanged);
    widget.watchingCountListenable?.addListener(_onLiveRoomChanged);
  }

  void _detachLiveRoomListeners(PlayerPanel target) {
    target.danmakuItemsListenable?.removeListener(_onLiveRoomChanged);
    target.danmakuEnabledListenable?.removeListener(_onLiveRoomChanged);
    target.watchingCountListenable?.removeListener(_onLiveRoomChanged);
  }

  void _onLiveRoomChanged() {
    if (!mounted) return;
    _liveProps.value = _snapshotFromWidget();
  }

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerTick);
    _attachLiveRoomListeners();
    _wasPlaying = widget.player.playing;
    if (widget.source.isNotEmpty) {
      _openCurrentSource();
    }
  }

  @override
  void didUpdateWidget(PlayerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerTick);
      widget.player.addListener(_onPlayerTick);
      _wasPlaying = widget.player.playing;
    }
    if (oldWidget.danmakuItemsListenable != widget.danmakuItemsListenable) {
      oldWidget.danmakuItemsListenable?.removeListener(_onLiveRoomChanged);
      widget.danmakuItemsListenable?.addListener(_onLiveRoomChanged);
    }
    if (oldWidget.danmakuEnabledListenable != widget.danmakuEnabledListenable) {
      oldWidget.danmakuEnabledListenable?.removeListener(_onLiveRoomChanged);
      widget.danmakuEnabledListenable?.addListener(_onLiveRoomChanged);
    }
    if (oldWidget.watchingCountListenable != widget.watchingCountListenable) {
      oldWidget.watchingCountListenable?.removeListener(_onLiveRoomChanged);
      widget.watchingCountListenable?.addListener(_onLiveRoomChanged);
    }
    scheduleMicrotask(() {
      if (mounted) _liveProps.value = _snapshotFromWidget();
    });
    if (oldWidget.autoPlayNext && !widget.autoPlayNext) {
      _cancelAutoplay(dismiss: false);
    }
    final episodeChanged =
        oldWidget.source != widget.source ||
        oldWidget.resumeKey != widget.resumeKey;
    if (episodeChanged) {
      _flushResumeFor(oldWidget.onSaveResumePosition, oldWidget.player);
      if (widget.source.isNotEmpty) {
        _openCurrentSource();
      } else {
        _resetEpisodeSession();
      }
    }
  }

  @override
  void dispose() {
    _flushResumeFor(widget.onSaveResumePosition, widget.player);
    _resumeNoticeTimer?.cancel();
    _autoplayTimer?.cancel();
    widget.player.removeListener(_onPlayerTick);
    _detachLiveRoomListeners(widget);
    _liveProps.dispose();
    _fitMode.dispose();
    _resumeNotice.dispose();
    _autoplayNotice.dispose();
    super.dispose();
  }

  void _resetEpisodeSession() {
    _openRevision++;
    _resumeApplied = false;
    _autoplayDismissed = false;
    _lastResumeSaveAt = null;
    _lastSavedPositionSec = -1;
    _resumeNoticeTimer?.cancel();
    _resumeNoticeTimer = null;
    _resumeNotice.value = null;
    _autoplayTimer?.cancel();
    _autoplayTimer = null;
    _autoplayNotice.value = null;
  }

  void _openCurrentSource() {
    _resetEpisodeSession();
    final rev = _openRevision;
    unawaited(
      widget.player.open(widget.source).then((_) {
        _maybeRestoreResume(rev);
      }),
    );
  }

  void _maybeRestoreResume(int rev) {
    if (!mounted || rev != _openRevision || _resumeApplied) return;
    final player = widget.player;
    if (!player.initialized ||
        player.error != null ||
        player.duration <= Duration.zero) {
      return;
    }
    _resumeApplied = true;
    final resolver = widget.resolveResumePosition;
    if (resolver == null) return;
    final target = resolver(player.duration);
    if (target == null) return;
    if (target < _resumeEdgeThreshold ||
        player.duration <= _resumeEdgeThreshold * 2 ||
        target >= player.duration - _resumeEdgeThreshold) {
      return;
    }
    unawaited(player.seek(target));
    _resumeNoticeTimer?.cancel();
    _resumeNotice.value = target;
    _resumeNoticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) _resumeNotice.value = null;
    });
  }

  void _restartFromBeginning() {
    _resumeNoticeTimer?.cancel();
    _resumeNoticeTimer = null;
    _resumeNotice.value = null;
    widget.onClearResumePosition?.call();
    _lastSavedPositionSec = 0;
    _lastResumeSaveAt = DateTime.now();
    unawaited(widget.player.seek(Duration.zero));
  }

  void _flushResumeFor(
    void Function(Duration position, Duration duration)? saver,
    PlaybackAdapter player,
  ) {
    if (saver == null ||
        !player.initialized ||
        player.error != null ||
        player.duration <= Duration.zero) {
      return;
    }
    saver(player.position, player.duration);
  }

  void _saveResumeProgress({bool force = false}) {
    final saver = widget.onSaveResumePosition;
    final player = widget.player;
    if (saver == null ||
        !player.initialized ||
        player.error != null ||
        player.duration <= Duration.zero) {
      return;
    }
    final pos = player.position;
    final dur = player.duration;
    final withinEnd =
        dur > _resumeEdgeThreshold * 2 && pos >= dur - _resumeEdgeThreshold;
    final now = DateTime.now();
    if (!force && !withinEnd) {
      if (_lastResumeSaveAt != null &&
          now.difference(_lastResumeSaveAt!) < widget.resumeSaveInterval) {
        return;
      }
      if (pos.inSeconds == _lastSavedPositionSec) return;
    }
    _lastResumeSaveAt = now;
    _lastSavedPositionSec = pos.inSeconds;
    saver(pos, dur);
  }

  void _onPlayerTick() {
    if (!mounted) return;
    final player = widget.player;
    if (!_resumeApplied &&
        player.initialized &&
        player.error == null &&
        player.duration > Duration.zero) {
      _maybeRestoreResume(_openRevision);
    }

    final justPaused = _wasPlaying && !player.playing;
    _wasPlaying = player.playing;
    if (justPaused) {
      _saveResumeProgress(force: true);
    } else if (player.playing ||
        (player.duration > Duration.zero &&
            player.position >= player.duration - _resumeEdgeThreshold)) {
      _saveResumeProgress();
    }

    _checkAutoplayCompletion();
  }

  void _checkAutoplayCompletion() {
    final player = widget.player;
    final hasNext =
        !widget.audioOnly &&
        widget.onSelectEpisode != null &&
        widget.episodes.length > 1 &&
        widget.activeEpisodeIndex + 1 < widget.episodes.length;

    if (!player.isAtTrackEnd) {
      if (player.isBeforeCompletionResetWindow) {
        _autoplayDismissed = false;
      }
      if (_autoplayNotice.value != null) {
        _cancelAutoplay(dismiss: false);
      }
      return;
    }

    if (!widget.autoPlayNext ||
        !hasNext ||
        _autoplayDismissed ||
        _autoplayNotice.value != null) {
      return;
    }

    _startAutoplayCountdown();
  }

  void _startAutoplayCountdown() {
    final nextIndex = widget.activeEpisodeIndex + 1;
    if (nextIndex >= widget.episodes.length) return;
    final nextTitle = widget.episodes[nextIndex].title;
    var remaining = widget.autoplayCountdown.inSeconds;
    if (remaining <= 0) {
      _advanceToNextEpisode(nextIndex);
      return;
    }
    _autoplayTimer?.cancel();
    _autoplayNotice.value = _AutoplayNotice(
      nextIndex: nextIndex,
      nextTitle: nextTitle,
      remainingSeconds: remaining,
    );
    _autoplayTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      remaining--;
      if (remaining <= 0) {
        timer.cancel();
        _autoplayTimer = null;
        _autoplayNotice.value = null;
        _advanceToNextEpisode(nextIndex);
      } else {
        _autoplayNotice.value = _AutoplayNotice(
          nextIndex: nextIndex,
          nextTitle: nextTitle,
          remainingSeconds: remaining,
        );
      }
    });
  }

  void _cancelAutoplay({bool dismiss = true}) {
    _autoplayTimer?.cancel();
    _autoplayTimer = null;
    if (dismiss) _autoplayDismissed = true;
    if (_autoplayNotice.value != null) {
      _autoplayNotice.value = null;
    }
  }

  void _advanceToNextEpisode(int nextIndex) {
    _autoplayTimer?.cancel();
    _autoplayTimer = null;
    _autoplayNotice.value = null;
    _autoplayDismissed = true;
    widget.onSelectEpisode?.call(nextIndex);
  }

  void _applySystemFullscreen(bool fullscreen, {bool landscape = true}) {
    if (fullscreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        ).catchError((Object _) {}),
      );
      unawaited(
        SystemChrome.setPreferredOrientations(
          landscape
              ? const [
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ]
              : const [DeviceOrientation.portraitUp],
        ).catchError((Object _) {}),
      );
    } else {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.edgeToEdge,
        ).catchError((Object _) {}),
      );
      unawaited(
        SystemChrome.setPreferredOrientations(
          const [],
        ).catchError((Object _) {}),
      );
    }
  }

  Future<void> _enterFullscreen() async {
    if (_fullscreenActive || !mounted || widget.audioOnly) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final isLandscapeVideo = widget.player.aspectRatio >= 0.98;
    setState(() => _fullscreenActive = true);
    _applySystemFullscreen(true, landscape: isLandscapeVideo);

    try {
      await navigator.push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          barrierColor: Colors.black,
          transitionDuration: const Duration(milliseconds: 200),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          pageBuilder: (routeContext, animation, _) => FadeTransition(
            opacity: animation,
            child: _FullscreenVideoScreen(
              player: widget.player,
              liveProps: _liveProps,
              fitMode: _fitMode,
              resumeNotice: _resumeNotice,
              autoplayNotice: _autoplayNotice,
              onRestartFromBeginning: _restartFromBeginning,
              onCancelAutoplay: _cancelAutoplay,
              onPlayNextNow: _advanceToNextEpisode,
              poster: widget.poster,
            ),
          ),
        ),
      );
    } finally {
      _applySystemFullscreen(false);
      if (mounted) {
        setState(() => _fullscreenActive = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_fullscreenActive) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: Text(
              '正在全屏播放',
              style: TextStyle(color: Colors.white54, fontSize: 12.5),
            ),
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: widget.audioOnly ? 3.5 : 16 / 9,
      child: _VideoStageCore(
        player: widget.player,
        liveProps: _liveProps,
        fitMode: _fitMode,
        resumeNotice: _resumeNotice,
        autoplayNotice: _autoplayNotice,
        onRestartFromBeginning: _restartFromBeginning,
        onCancelAutoplay: _cancelAutoplay,
        onPlayNextNow: _advanceToNextEpisode,
        audioOnly: widget.audioOnly,
        poster: widget.poster,
        showTopBar: widget.showTopBar,
        isFullscreen: false,
        onToggleFullscreen: widget.audioOnly ? null : _enterFullscreen,
      ),
    );
  }
}

class _FullscreenVideoScreen extends StatelessWidget {
  const _FullscreenVideoScreen({
    required this.player,
    required this.liveProps,
    required this.fitMode,
    required this.resumeNotice,
    required this.autoplayNotice,
    required this.onRestartFromBeginning,
    required this.onCancelAutoplay,
    required this.onPlayNextNow,
    this.poster,
  });

  final PlaybackAdapter player;
  final ValueNotifier<_LivePlayerProps> liveProps;
  final ValueNotifier<VideoFitMode> fitMode;
  final ValueNotifier<Duration?> resumeNotice;
  final ValueNotifier<_AutoplayNotice?> autoplayNotice;
  final VoidCallback onRestartFromBeginning;
  final VoidCallback onCancelAutoplay;
  final ValueChanged<int> onPlayNextNow;
  final Widget? poster;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: _VideoStageCore(
      key: const ValueKey('fullscreen-video-stage'),
      player: player,
      liveProps: liveProps,
      fitMode: fitMode,
      resumeNotice: resumeNotice,
      autoplayNotice: autoplayNotice,
      onRestartFromBeginning: onRestartFromBeginning,
      onCancelAutoplay: onCancelAutoplay,
      onPlayNextNow: onPlayNextNow,
      audioOnly: false,
      poster: poster,
      showTopBar: true,
      isFullscreen: true,
      onToggleFullscreen: () => Navigator.of(context).maybePop(),
    ),
  );
}

@immutable
class _StagePlayerSnapshot {
  const _StagePlayerSnapshot({
    required this.initialized,
    required this.playing,
    required this.buffering,
    required this.error,
    required this.aspectRatio,
    required this.muted,
    required this.playbackSpeed,
    required this.looping,
  });

  factory _StagePlayerSnapshot.fromPlayer(PlaybackAdapter player) =>
      _StagePlayerSnapshot(
        initialized: player.initialized,
        playing: player.playing,
        buffering: player.buffering,
        error: player.error,
        aspectRatio: player.aspectRatio,
        muted: player.volume <= 0.01,
        playbackSpeed: player.playbackSpeed,
        looping: player.looping,
      );

  final bool initialized;
  final bool playing;
  final bool buffering;
  final String? error;
  final double aspectRatio;
  final bool muted;
  final double playbackSpeed;
  final bool looping;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _StagePlayerSnapshot &&
          initialized == other.initialized &&
          playing == other.playing &&
          buffering == other.buffering &&
          error == other.error &&
          (aspectRatio == other.aspectRatio ||
              (aspectRatio.isNaN && other.aspectRatio.isNaN)) &&
          muted == other.muted &&
          playbackSpeed == other.playbackSpeed &&
          looping == other.looping;

  @override
  int get hashCode => Object.hash(
    initialized,
    playing,
    buffering,
    error,
    aspectRatio.isNaN ? double.nan.hashCode : aspectRatio,
    muted,
    playbackSpeed,
    looping,
  );
}

enum _SideDrawerKind { none, speed, episodes, subtitles, settings }

class _VideoStageCore extends StatefulWidget {
  const _VideoStageCore({
    super.key,
    required this.player,
    required this.liveProps,
    required this.fitMode,
    required this.resumeNotice,
    required this.autoplayNotice,
    required this.onRestartFromBeginning,
    required this.onCancelAutoplay,
    required this.onPlayNextNow,
    required this.audioOnly,
    required this.showTopBar,
    required this.isFullscreen,
    this.poster,
    this.onToggleFullscreen,
  });

  final PlaybackAdapter player;
  final ValueNotifier<_LivePlayerProps> liveProps;
  final ValueNotifier<VideoFitMode> fitMode;
  final ValueNotifier<Duration?> resumeNotice;
  final ValueNotifier<_AutoplayNotice?> autoplayNotice;
  final VoidCallback onRestartFromBeginning;
  final VoidCallback onCancelAutoplay;
  final ValueChanged<int> onPlayNextNow;
  final bool audioOnly;
  final Widget? poster;
  final bool showTopBar;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;

  @override
  State<_VideoStageCore> createState() => _VideoStageCoreState();
}

class _VideoStageCoreState extends State<_VideoStageCore> {
  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static final RegExp _trailingZeros = RegExp(r'0+$');
  static final ThemeData _darkControlsTheme = ThemeData.dark(useMaterial3: true)
      .copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD0BCFF),
          brightness: Brightness.dark,
        ),
      );

  late final ValueNotifier<_StagePlayerSnapshot> _stageSnapshot = ValueNotifier(
    _StagePlayerSnapshot.fromPlayer(widget.player),
  );
  final ValueNotifier<double?> _dragPositionMs = ValueNotifier<double?>(null);
  late Listenable _stageListenable;
  late Listenable _seekRowListenable;
  late Listenable _settingsListenable;
  double? _gestureSeekStartMs;
  double _gestureSeekDeltaMs = 0;
  double? _gestureVolumeStart;
  double _lastNonZeroVolume = 1.0;

  bool _controlsVisible = true;
  bool _wasPlaying = false;
  bool _accessibleNavigation = false;
  bool _locked = false;
  bool _speedBoosting = false;
  double _preBoostSpeed = 1.0;
  Offset? _lastDoubleTapLocal;
  _SideDrawerKind _drawer = _SideDrawerKind.none;

  final ValueNotifier<({IconData? icon, String text, bool topAligned})?> _hud =
      ValueNotifier<({IconData? icon, String text, bool topAligned})?>(null);
  String? _visibleSubtitleNotice;
  String? _lastSubtitleNotice;
  Timer? _hideControls;
  Timer? _hudTimer;
  Timer? _subtitleNoticeTimer;

  @override
  void initState() {
    super.initState();
    _stageListenable = Listenable.merge([
      _stageSnapshot,
      widget.liveProps,
      widget.fitMode,
    ]);
    _seekRowListenable = Listenable.merge([widget.player, _dragPositionMs]);
    _settingsListenable = Listenable.merge([_stageSnapshot, widget.fitMode]);
    widget.player.addListener(_playbackChanged);
    widget.liveProps.addListener(_livePropsChanged);
    if (widget.player.volume > 0.01) {
      _lastNonZeroVolume = widget.player.volume;
    }
    _syncSubtitleNotice(widget.liveProps.value.subtitleNotice);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _accessibleNavigation = MediaQuery.accessibleNavigationOf(context);
    if (_accessibleNavigation) _hideControls?.cancel();
  }

  @override
  void didUpdateWidget(covariant _VideoStageCore oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_playbackChanged);
      widget.player.addListener(_playbackChanged);
      _stageSnapshot.value = _StagePlayerSnapshot.fromPlayer(widget.player);
      _seekRowListenable = Listenable.merge([widget.player, _dragPositionMs]);
    }
    if (oldWidget.liveProps != widget.liveProps) {
      oldWidget.liveProps.removeListener(_livePropsChanged);
      widget.liveProps.addListener(_livePropsChanged);
      _syncSubtitleNotice(widget.liveProps.value.subtitleNotice);
    }
    if (oldWidget.liveProps != widget.liveProps ||
        oldWidget.fitMode != widget.fitMode) {
      _stageListenable = Listenable.merge([
        _stageSnapshot,
        widget.liveProps,
        widget.fitMode,
      ]);
    }
    if (oldWidget.fitMode != widget.fitMode) {
      _settingsListenable = Listenable.merge([_stageSnapshot, widget.fitMode]);
    }
  }

  @override
  void dispose() {
    _hideControls?.cancel();
    _hudTimer?.cancel();
    _subtitleNoticeTimer?.cancel();
    widget.player.removeListener(_playbackChanged);
    widget.liveProps.removeListener(_livePropsChanged);
    _stageSnapshot.dispose();
    _dragPositionMs.dispose();
    _hud.dispose();
    super.dispose();
  }

  void _livePropsChanged() {
    final props = widget.liveProps.value;
    if (_drawer == _SideDrawerKind.subtitles && props.subtitleTracks.isEmpty) {
      if (mounted) setState(() => _drawer = _SideDrawerKind.none);
    }
    _syncSubtitleNotice(props.subtitleNotice);
  }

  void _syncSubtitleNotice(String? notice) {
    final trimmed = notice?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (normalized == _lastSubtitleNotice) return;
    _lastSubtitleNotice = normalized;
    _subtitleNoticeTimer?.cancel();
    if (normalized == null) {
      if (_visibleSubtitleNotice != null && mounted) {
        setState(() => _visibleSubtitleNotice = null);
      } else {
        _visibleSubtitleNotice = null;
      }
      return;
    }
    if (mounted) {
      setState(() => _visibleSubtitleNotice = normalized);
    } else {
      _visibleSubtitleNotice = normalized;
    }
    _subtitleNoticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _visibleSubtitleNotice = null);
      }
    });
  }

  void _playbackChanged() {
    _stageSnapshot.value = _StagePlayerSnapshot.fromPlayer(widget.player);
    if (widget.player.volume > 0.01) {
      _lastNonZeroVolume = widget.player.volume;
    }
    if (_wasPlaying == widget.player.playing) return;
    _wasPlaying = widget.player.playing;
    if (!_wasPlaying) {
      _hideControls?.cancel();
      if (mounted) setState(() => _controlsVisible = true);
    } else {
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideControls?.cancel();
    if (_accessibleNavigation ||
        !widget.player.playing ||
        _dragPositionMs.value != null ||
        _gestureSeekStartMs != null ||
        _drawer != _SideDrawerKind.none) {
      return;
    }
    _hideControls = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _showHud(
    IconData icon,
    String text, {
    bool autoClear = true,
    bool topAligned = false,
  }) {
    if (!mounted) return;
    _hudTimer?.cancel();
    _hud.value = (icon: icon, text: text, topAligned: topAligned);
    if (autoClear) {
      _scheduleHudClear();
    }
  }

  void _scheduleHudClear() {
    _hudTimer?.cancel();
    if (!mounted || _hud.value == null) return;
    _hudTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        _hud.value = null;
      }
    });
  }

  void _clearHud() {
    _hudTimer?.cancel();
    if (!mounted) return;
    _hud.value = null;
  }

  static String _speedLabel(double speed) {
    if ((speed - 1.0).abs() < 0.01) return '倍速';
    final fixed = speed == speed.roundToDouble()
        ? speed.toStringAsFixed(1)
        : speed.toString().replaceAll(_trailingZeros, '');
    return '${fixed}x';
  }

  static String _subtitleOffsetLabel(Duration offset) {
    final seconds = offset.inMilliseconds / 1000.0;
    if (seconds.abs() < 0.05) return '0.0s';
    final sign = seconds > 0 ? '+' : '';
    return '$sign${seconds.toStringAsFixed(1)}s';
  }

  void _seekRelative(int deltaSeconds) {
    final player = widget.player;
    if (!player.initialized) return;
    final durMs = player.duration.inMilliseconds;
    final nextMs = (player.position.inMilliseconds + deltaSeconds * 1000).clamp(
      0,
      durMs > 0 ? durMs : 0x7fffffff,
    );
    unawaited(player.seek(Duration(milliseconds: nextMs)));
    _showHud(
      deltaSeconds >= 0
          ? Icons.fast_forward_rounded
          : Icons.fast_rewind_rounded,
      deltaSeconds >= 0 ? '快进 ${deltaSeconds}s' : '快退 ${deltaSeconds.abs()}s',
    );
  }

  Future<void> _toggleMute() async {
    final player = widget.player;
    if (player.volume > 0.01) {
      _lastNonZeroVolume = player.volume;
      await player.setVolume(0.0);
      _showHud(Icons.volume_off_rounded, '已静音');
    } else {
      final restored = _lastNonZeroVolume > 0.05 ? _lastNonZeroVolume : 1.0;
      await player.setVolume(restored);
      _showHud(Icons.volume_up_rounded, '音量 ${(restored * 100).round()}%');
    }
    _scheduleHide();
  }

  void _selectSpeed(double speed) {
    unawaited(widget.player.setPlaybackSpeed(speed));
    setState(() => _drawer = _SideDrawerKind.none);
    _showHud(Icons.speed_rounded, '${speed}x 播放');
    _scheduleHide();
  }

  void _openSpeedPicker() {
    _hideControls?.cancel();
    if (widget.isFullscreen) {
      setState(() => _drawer = _SideDrawerKind.speed);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        final current = widget.player.playbackSpeed;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('播放倍速', style: Theme.of(sheetCtx).textTheme.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _speeds)
                    ChoiceChip(
                      label: Text('${s}x'),
                      selected: (current - s).abs() < 0.02,
                      onSelected: (_) {
                        Navigator.pop(sheetCtx);
                        _selectSpeed(s);
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _openSettingsPicker() {
    _hideControls?.cancel();
    if (widget.isFullscreen) {
      setState(() => _drawer = _SideDrawerKind.settings);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetCtx) => ListenableBuilder(
        listenable: _settingsListenable,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('播放设置', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text('画面尺寸', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final mode in VideoFitMode.values)
                    ChoiceChip(
                      label: Text(mode.label),
                      selected: widget.fitMode.value == mode,
                      onSelected: (_) => widget.fitMode.value = mode,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('单集循环播放'),
                value: _stageSnapshot.value.looping,
                onChanged: (val) => widget.player.setLooping(val),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openEpisodesPicker(_LivePlayerProps props) {
    if (!widget.isFullscreen ||
        props.episodes.length < 2 ||
        props.onSelectEpisode == null) {
      return;
    }
    _hideControls?.cancel();
    setState(() => _drawer = _SideDrawerKind.episodes);
  }

  void _openSubtitlePicker(_LivePlayerProps props) {
    if (props.subtitleTracks.isEmpty) return;
    _hideControls?.cancel();
    if (widget.isFullscreen) {
      setState(() => _drawer = _SideDrawerKind.subtitles);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetCtx) => ListenableBuilder(
        listenable: widget.liveProps,
        builder: (context, _) {
          final currentProps = widget.liveProps.value;
          final tracks = currentProps.subtitleTracks;
          final activeId = currentProps.activeSubtitleTrackId;
          final offset = currentProps.subtitleOffset;
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('字幕', style: theme.textTheme.titleMedium),
                      const Spacer(),
                      if (currentProps.subtitleLoading)
                        const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    key: const ValueKey('subtitle-option-off'),
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    title: Text(
                      '关闭字幕',
                      style: TextStyle(
                        fontWeight: activeId == null
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: activeId == null ? scheme.primary : null,
                      ),
                    ),
                    trailing: activeId == null
                        ? Icon(
                            Icons.check_rounded,
                            color: scheme.primary,
                            size: 18,
                          )
                        : null,
                    onTap: () {
                      currentProps.onSelectSubtitleTrack?.call(null);
                      Navigator.pop(sheetCtx);
                      _scheduleHide();
                    },
                  ),
                  for (final track in tracks)
                    ListTile(
                      key: ValueKey('subtitle-option-${track.id}'),
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      title: Text(
                        track.label,
                        style: TextStyle(
                          fontWeight: activeId == track.id
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: activeId == track.id ? scheme.primary : null,
                        ),
                      ),
                      trailing: activeId == track.id
                          ? Icon(
                              Icons.check_rounded,
                              color: scheme.primary,
                              size: 18,
                            )
                          : null,
                      onTap: () {
                        currentProps.onSelectSubtitleTrack?.call(track.id);
                        Navigator.pop(sheetCtx);
                        _scheduleHide();
                      },
                    ),
                  if (currentProps.onChangeSubtitleOffset != null) ...[
                    const Divider(height: 20),
                    Row(
                      children: [
                        Text('时间偏移', style: theme.textTheme.labelLarge),
                        const Spacer(),
                        if (offset != Duration.zero)
                          TextButton(
                            key: const ValueKey('subtitle-offset-reset'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => currentProps.onChangeSubtitleOffset
                                ?.call(Duration.zero),
                            child: const Text('重置'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        OutlinedButton(
                          key: const ValueKey('subtitle-offset-minus'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () =>
                              currentProps.onChangeSubtitleOffset?.call(
                                offset - const Duration(milliseconds: 500),
                              ),
                          child: const Text('-0.5s'),
                        ),
                        Expanded(
                          child: Text(
                            _subtitleOffsetLabel(offset),
                            key: const ValueKey('subtitle-offset-value'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        OutlinedButton(
                          key: const ValueKey('subtitle-offset-plus'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () =>
                              currentProps.onChangeSubtitleOffset?.call(
                                offset + const Duration(milliseconds: 500),
                              ),
                          child: const Text('+0.5s'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildVideoFrame(
    PlaybackAdapter player,
    double aspectRatio,
    VideoFitMode fit,
  ) {
    final safeRatio = aspectRatio.isFinite && aspectRatio > 0.1
        ? aspectRatio
        : 16 / 9;
    return switch (fit) {
      VideoFitMode.contain => Center(
        child: AspectRatio(aspectRatio: safeRatio, child: player.surface()),
      ),
      VideoFitMode.cover => SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: 1000 * safeRatio,
            height: 1000,
            child: player.surface(),
          ),
        ),
      ),
      VideoFitMode.fill => SizedBox.expand(child: player.surface()),
    };
  }

  Widget _buildGestureLayer(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth > 0 ? constraints.maxWidth : 360.0;
      final height = constraints.maxHeight > 0 ? constraints.maxHeight : 200.0;

      if (_locked) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() => _controlsVisible = !_controlsVisible);
            if (_controlsVisible) _scheduleHide();
          },
        );
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_drawer != _SideDrawerKind.none) {
            setState(() => _drawer = _SideDrawerKind.none);
            _scheduleHide();
            return;
          }
          setState(() => _controlsVisible = !_controlsVisible);
          if (_controlsVisible) _scheduleHide();
        },
        onDoubleTapDown: (details) =>
            _lastDoubleTapLocal = details.localPosition,
        onDoubleTap: () {
          final dx = _lastDoubleTapLocal?.dx ?? (width * 0.5);
          if (dx < width * 0.30) {
            _seekRelative(-10);
          } else if (dx > width * 0.70) {
            _seekRelative(10);
          } else {
            final willPlay = !widget.player.playing;
            unawaited(widget.player.toggle());
            _showHud(
              willPlay ? Icons.play_arrow_rounded : Icons.pause_rounded,
              willPlay ? '继续播放' : '已暂停',
            );
          }
          _scheduleHide();
        },
        onLongPressStart: (_) {
          if (!widget.player.playing || _speedBoosting) return;
          _preBoostSpeed = widget.player.playbackSpeed;
          _speedBoosting = true;
          unawaited(widget.player.setPlaybackSpeed(2.0));
          _showHud(
            Icons.fast_forward_rounded,
            '2.0x 倍速播放中',
            autoClear: false,
            topAligned: true,
          );
        },
        onLongPressEnd: (_) {
          if (!_speedBoosting) return;
          _speedBoosting = false;
          unawaited(widget.player.setPlaybackSpeed(_preBoostSpeed));
          _clearHud();
        },
        onLongPressCancel: () {
          if (!_speedBoosting) return;
          _speedBoosting = false;
          unawaited(widget.player.setPlaybackSpeed(_preBoostSpeed));
          _clearHud();
        },
        onHorizontalDragStart: (details) {
          if (widget.player.duration <= Duration.zero) return;
          _hideControls?.cancel();
          _gestureSeekStartMs = widget.player.position.inMilliseconds
              .toDouble();
          _gestureSeekDeltaMs = 0;
        },
        onHorizontalDragUpdate: (details) {
          final startMs = _gestureSeekStartMs;
          final totalMs = widget.player.duration.inMilliseconds.toDouble();
          if (startMs == null || totalMs <= 0) return;
          // Full width swipe scrubs up to 90 seconds (or full video if shorter).
          final rangeMs = totalMs < 90000 ? totalMs : 90000.0;
          _gestureSeekDeltaMs += (details.delta.dx / width) * rangeMs;
          final previewMs = (startMs + _gestureSeekDeltaMs).clamp(0.0, totalMs);
          final deltaSec = ((previewMs - startMs) / 1000).round();
          final sign = deltaSec >= 0 ? '+$deltaSec' : '$deltaSec';
          _dragPositionMs.value = previewMs;
          _hudTimer?.cancel();
          _hud.value = (
            icon: deltaSec >= 0
                ? Icons.fast_forward_rounded
                : Icons.fast_rewind_rounded,
            text:
                '${formatPlaybackDuration(Duration(milliseconds: previewMs.round()), padMinutes: false)} / ${formatPlaybackDuration(widget.player.duration, padMinutes: false)} (${sign}s)',
            topAligned: false,
          );
        },
        onHorizontalDragEnd: (_) {
          final targetMs = _dragPositionMs.value;
          _gestureSeekStartMs = null;
          _gestureSeekDeltaMs = 0;
          if (targetMs != null) {
            unawaited(
              widget.player.seek(Duration(milliseconds: targetMs.round())),
            );
          }
          _dragPositionMs.value = null;
          _clearHud();
          _scheduleHide();
        },
        onHorizontalDragCancel: () {
          _gestureSeekStartMs = null;
          _gestureSeekDeltaMs = 0;
          _dragPositionMs.value = null;
          _clearHud();
          _scheduleHide();
        },
        onVerticalDragStart: (details) {
          if (details.localPosition.dx >= width * 0.5) {
            _gestureVolumeStart = widget.player.volume;
          } else {
            _gestureVolumeStart = null;
          }
        },
        onVerticalDragUpdate: (details) {
          final currentVol = _gestureVolumeStart;
          if (currentVol == null) return;
          final nextVol = (currentVol - details.delta.dy / (height * 0.75))
              .clamp(0.0, 1.0);
          _gestureVolumeStart = nextVol;
          unawaited(widget.player.setVolume(nextVol));
          _showHud(
            nextVol <= 0.01
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            nextVol <= 0.01 ? '已静音' : '音量 ${(nextVol * 100).round()}%',
            autoClear: false,
          );
        },
        onVerticalDragEnd: (_) {
          final wasDraggingVolume = _gestureVolumeStart != null;
          _gestureVolumeStart = null;
          if (wasDraggingVolume) _scheduleHudClear();
        },
        onVerticalDragCancel: () {
          final wasDraggingVolume = _gestureVolumeStart != null;
          _gestureVolumeStart = null;
          if (wasDraggingVolume) _scheduleHudClear();
        },
      );
    },
  );

  Widget _buildTopOverlay(
    _LivePlayerProps props,
    _StagePlayerSnapshot snapshot,
  ) {
    final hasMultiEpisodes = props.episodes.length > 1;
    final activeEp =
        hasMultiEpisodes &&
            props.activeEpisodeIndex >= 0 &&
            props.activeEpisodeIndex < props.episodes.length
        ? props.episodes[props.activeEpisodeIndex]
        : null;
    final fullscreenTitle = [
      if (props.title.trim().isNotEmpty) props.title.trim(),
      if (activeEp != null &&
          activeEp.title.trim().isNotEmpty &&
          activeEp.title.trim() != props.title.trim())
        'P${props.activeEpisodeIndex + 1} ${activeEp.title.trim()}',
    ].join(' · ');

    return SafeArea(
      bottom: false,
      top: widget.isFullscreen,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.isFullscreen ? 8 : 6,
          widget.isFullscreen ? 4 : 2,
          widget.isFullscreen ? 10 : 6,
          0,
        ),
        child: Row(
          children: [
            if (widget.isFullscreen)
              IconButton(
                tooltip: '退出全屏',
                color: Colors.white,
                onPressed: widget.onToggleFullscreen,
                icon: const Icon(Icons.arrow_back_rounded),
              )
            else
              BackButton(
                color: Colors.white,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black38,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            if (widget.isFullscreen) ...[
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  fullscreenTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (props.watchingCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${props.watchingCount} 人正在看',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ] else
              const Spacer(),
            if (snapshot.initialized && !widget.audioOnly) ...[
              IconButton(
                tooltip: snapshot.muted ? '取消静音' : '静音',
                color: Colors.white,
                visualDensity: VisualDensity.compact,
                style: widget.isFullscreen
                    ? null
                    : IconButton.styleFrom(backgroundColor: Colors.black38),
                onPressed: _toggleMute,
                icon: Icon(
                  snapshot.muted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  size: 19,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '播放设置',
                color: Colors.white,
                visualDensity: VisualDensity.compact,
                style: widget.isFullscreen
                    ? null
                    : IconButton.styleFrom(backgroundColor: Colors.black38),
                onPressed: _openSettingsPicker,
                icon: const Icon(Icons.tune_rounded, size: 19),
              ),
            ],
            if (!widget.isFullscreen && props.onReport != null) ...[
              const SizedBox(width: 4),
              IconButton(
                tooltip: '举报作品',
                color: Colors.white,
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(backgroundColor: Colors.black38),
                onPressed: props.onReport,
                icon: const Icon(Icons.flag_outlined, size: 19),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSliderWidget(PlaybackAdapter player) {
    final maxMs = player.duration.inMilliseconds > 0
        ? player.duration.inMilliseconds.toDouble()
        : 1.0;
    final valMs =
        (_dragPositionMs.value ?? player.position.inMilliseconds.toDouble())
            .clamp(0.0, maxMs);
    final bufferedMs = player.bufferedPosition.inMilliseconds.toDouble().clamp(
      0.0,
      maxMs,
    );

    return SliderTheme(
      data: const SliderThemeData(
        trackHeight: 2.5,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5.5),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 13),
        secondaryActiveTrackColor: Colors.white38,
        inactiveTrackColor: Colors.white24,
      ),
      child: Slider(
        value: valMs,
        secondaryTrackValue: bufferedMs > valMs ? bufferedMs : null,
        max: maxMs,
        onChangeStart: (_) => _hideControls?.cancel(),
        onChanged: (value) => _dragPositionMs.value = value,
        onChangeEnd: (value) {
          player.seek(Duration(milliseconds: value.round()));
          _dragPositionMs.value = null;
          _scheduleHide();
        },
        semanticFormatterCallback: (value) => formatPlaybackDuration(
          Duration(milliseconds: value.round()),
          padMinutes: false,
        ),
      ),
    );
  }

  Widget _buildSeekRow(PlaybackAdapter player) => ListenableBuilder(
    listenable: _seekRowListenable,
    builder: (context, _) {
      final dragMs = _dragPositionMs.value;
      final displayPos = dragMs != null
          ? Duration(milliseconds: dragMs.round())
          : player.position;
      return Row(
        children: [
          Text(formatPlaybackDuration(displayPos, padMinutes: false)),
          Expanded(child: _buildSliderWidget(player)),
          Text(formatPlaybackDuration(player.duration, padMinutes: false)),
        ],
      );
    },
  );

  Widget _buildInlineBottomControls(
    _LivePlayerProps props,
    _StagePlayerSnapshot snapshot,
  ) {
    final player = widget.player;
    final hasNext =
        props.onSelectEpisode != null &&
        props.episodes.length > 1 &&
        props.activeEpisodeIndex + 1 < props.episodes.length;
    final speedLabel = _speedLabel(snapshot.playbackSpeed);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = (MediaQuery.textScalerOf(context).scale(10) / 10)
            .clamp(1.0, 3.0);
        final effectiveWidth = constraints.maxWidth / textScale;
        final wideEnoughForSpeed = effectiveWidth >= 260;
        final wideEnoughForNext = effectiveWidth >= 305;
        return Theme(
          data: _darkControlsTheme,
          child: DefaultTextStyle(
            style: const TextStyle(
              fontSize: 11.5,
              color: Colors.white,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: snapshot.playing ? '暂停' : '播放',
                    onPressed: () {
                      player.toggle();
                      _scheduleHide();
                    },
                    icon: Icon(
                      snapshot.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  if (hasNext && wideEnoughForNext)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '下一集',
                      onPressed: () {
                        props.onSelectEpisode?.call(
                          props.activeEpisodeIndex + 1,
                        );
                        _scheduleHide();
                      },
                      icon: const Icon(Icons.skip_next_rounded, size: 21),
                    ),
                  Expanded(child: _buildSeekRow(player)),
                  if (!widget.audioOnly && props.subtitleTracks.isNotEmpty) ...[
                    const SizedBox(width: 2),
                    Semantics(
                      button: true,
                      label: '字幕',
                      child: Tooltip(
                        message: '字幕',
                        child: InkWell(
                          key: const ValueKey('video-subtitle-button'),
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _openSubtitlePicker(props),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 5,
                            ),
                            child: Icon(
                              props.activeSubtitleTrackId != null
                                  ? Icons.closed_caption_rounded
                                  : Icons.closed_caption_off_rounded,
                              size: 19,
                              color: props.activeSubtitleTrackId != null
                                  ? const Color(0xFFD0BCFF)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (!widget.audioOnly && wideEnoughForSpeed) ...[
                    const SizedBox(width: 4),
                    Semantics(
                      button: true,
                      label: '倍速',
                      child: Tooltip(
                        message: '倍速',
                        child: InkWell(
                          key: const ValueKey('video-speed-button'),
                          borderRadius: BorderRadius.circular(6),
                          onTap: _openSpeedPicker,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 5,
                            ),
                            child: Text(
                              speedLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    (snapshot.playbackSpeed - 1.0).abs() > 0.01
                                    ? const Color(0xFFD0BCFF)
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (!widget.audioOnly && widget.onToggleFullscreen != null)
                    IconButton(
                      key: const ValueKey('video-fullscreen-button'),
                      visualDensity: VisualDensity.compact,
                      tooltip: '全屏',
                      onPressed: widget.onToggleFullscreen,
                      icon: const Icon(Icons.fullscreen_rounded, size: 23),
                    )
                  else
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFullscreenBottomDeck(
    _LivePlayerProps props,
    _StagePlayerSnapshot snapshot,
  ) {
    final player = widget.player;
    final hasMulti = props.episodes.length > 1 && props.onSelectEpisode != null;
    final canPrev = hasMulti && props.activeEpisodeIndex > 0;
    final canNext =
        hasMulti && props.activeEpisodeIndex + 1 < props.episodes.length;
    final speedLabel = _speedLabel(snapshot.playbackSpeed);

    return Theme(
      data: _darkControlsTheme,
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 12,
          color: Colors.white,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildSeekRow(player),
                Row(
                  children: [
                    if (hasMulti)
                      IconButton(
                        tooltip: '上一集',
                        visualDensity: VisualDensity.compact,
                        onPressed: canPrev
                            ? () {
                                props.onSelectEpisode?.call(
                                  props.activeEpisodeIndex - 1,
                                );
                                _scheduleHide();
                              }
                            : null,
                        icon: const Icon(Icons.skip_previous_rounded, size: 24),
                      ),
                    IconButton(
                      tooltip: snapshot.playing ? '暂停' : '播放',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        player.toggle();
                        _scheduleHide();
                      },
                      icon: Icon(
                        snapshot.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 28,
                      ),
                    ),
                    if (hasMulti)
                      IconButton(
                        tooltip: '下一集',
                        visualDensity: VisualDensity.compact,
                        onPressed: canNext
                            ? () {
                                props.onSelectEpisode?.call(
                                  props.activeEpisodeIndex + 1,
                                );
                                _scheduleHide();
                              }
                            : null,
                        icon: const Icon(Icons.skip_next_rounded, size: 24),
                      ),
                    Expanded(
                      child:
                          (props.onToggleDanmaku != null ||
                              props.onComposeDanmaku != null ||
                              props.onOpenDanmakuList != null ||
                              props.onOpenDanmakuSettings != null)
                          ? Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  left: 4,
                                  right: 12,
                                ),
                                child: DanmakuControlPill(
                                  key: const ValueKey(
                                    'fullscreen-danmaku-pill',
                                  ),
                                  composeKey: const ValueKey(
                                    'fullscreen-danmaku-compose',
                                  ),
                                  toggleKey: const ValueKey(
                                    'fullscreen-danmaku-toggle',
                                  ),
                                  listKey: const ValueKey(
                                    'fullscreen-danmaku-list',
                                  ),
                                  settingsKey: const ValueKey(
                                    'fullscreen-danmaku-settings',
                                  ),
                                  enabled: props.danmakuEnabled,
                                  onToggle: props.onToggleDanmaku == null
                                      ? null
                                      : () {
                                          props.onToggleDanmaku?.call();
                                          _scheduleHide();
                                        },
                                  onCompose: props.onComposeDanmaku == null
                                      ? null
                                      : () {
                                          _hideControls?.cancel();
                                          props.onComposeDanmaku?.call();
                                        },
                                  onOpenList: props.onOpenDanmakuList == null
                                      ? null
                                      : () {
                                          _hideControls?.cancel();
                                          props.onOpenDanmakuList?.call();
                                        },
                                  onSettings:
                                      props.onOpenDanmakuSettings == null
                                      ? null
                                      : () {
                                          _hideControls?.cancel();
                                          props.onOpenDanmakuSettings?.call();
                                        },
                                  placeholder: '发个弹幕见证当下…',
                                  toggleLeading: true,
                                  tone: DanmakuControlTone.overlay,
                                  composeMinWidth: 148,
                                  composeMaxWidth: 196,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    if (hasMulti)
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () => _openEpisodesPicker(props),
                        child: Text(
                          '选集 (${props.activeEpisodeIndex + 1}/${props.episodes.length})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (props.subtitleTracks.isNotEmpty)
                      TextButton(
                        key: const ValueKey('fullscreen-subtitle-button'),
                        style: TextButton.styleFrom(
                          foregroundColor: props.activeSubtitleTrackId != null
                              ? const Color(0xFFD0BCFF)
                              : Colors.white,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () => _openSubtitlePicker(props),
                        child: const Text(
                          '字幕',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor:
                            (snapshot.playbackSpeed - 1.0).abs() > 0.01
                            ? const Color(0xFFD0BCFF)
                            : Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: _openSpeedPicker,
                      child: Text(
                        speedLabel,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '退出全屏',
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onToggleFullscreen,
                      icon: const Icon(Icons.fullscreen_exit_rounded, size: 25),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFullscreenSideDrawer(
    _LivePlayerProps props,
    _StagePlayerSnapshot snapshot,
  ) {
    if (_drawer == _SideDrawerKind.none) return const SizedBox.shrink();
    return Positioned(
      top: 0,
      bottom: 0,
      right: 0,
      width: 256,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xE8141218),
          border: Border(left: BorderSide(color: Colors.white12)),
        ),
        child: SafeArea(
          left: false,
          child: switch (_drawer) {
            _SideDrawerKind.speed => ListView(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 0, 8, 10),
                  child: Text(
                    '播放倍速',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final s in _speeds)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    title: Text(
                      '${s}x',
                      style: TextStyle(
                        color: (snapshot.playbackSpeed - s).abs() < 0.02
                            ? const Color(0xFFD0BCFF)
                            : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: (snapshot.playbackSpeed - s).abs() < 0.02
                        ? const Icon(
                            Icons.check_rounded,
                            color: Color(0xFFD0BCFF),
                            size: 18,
                          )
                        : null,
                    onTap: () => _selectSpeed(s),
                  ),
              ],
            ),
            _SideDrawerKind.episodes => ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              itemCount: props.episodes.length + 1,
              separatorBuilder: (_, index) =>
                  SizedBox(height: index == 0 ? 8 : 2),
              itemBuilder: (context, rawIndex) {
                if (rawIndex == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              '选择分集',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${props.activeEpisodeIndex + 1}/${props.episodes.length}',
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        if (props.onToggleAutoPlayNext != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Text(
                                '自动连播',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                ),
                              ),
                              const Spacer(),
                              Transform.scale(
                                scale: 0.78,
                                alignment: Alignment.centerRight,
                                child: Switch.adaptive(
                                  key: const ValueKey(
                                    'fullscreen-episode-autoplay-switch',
                                  ),
                                  value: props.autoPlayNext,
                                  onChanged: props.onToggleAutoPlayNext,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                }
                final i = rawIndex - 1;
                final selected = i == props.activeEpisodeIndex;
                return Material(
                  color: selected
                      ? const Color(0x29D0BCFF)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      props.onSelectEpisode?.call(i);
                      setState(() => _drawer = _SideDrawerKind.none);
                      _scheduleHide();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9.5,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              props.episodes[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: selected
                                    ? const Color(0xFFD0BCFF)
                                    : Colors.white,
                                fontSize: 13.5,
                                height: 1.25,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.equalizer_rounded,
                              size: 16,
                              color: Color(0xFFD0BCFF),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            _SideDrawerKind.subtitles => Material(
              type: MaterialType.transparency,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 12,
                ),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 0, 8, 10),
                    child: Text(
                      '字幕',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ListTile(
                    key: const ValueKey('fullscreen-subtitle-option-off'),
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    title: Text(
                      '关闭字幕',
                      style: TextStyle(
                        color: props.activeSubtitleTrackId == null
                            ? const Color(0xFFD0BCFF)
                            : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: props.activeSubtitleTrackId == null
                        ? const Icon(
                            Icons.check_rounded,
                            color: Color(0xFFD0BCFF),
                            size: 18,
                          )
                        : null,
                    onTap: () {
                      props.onSelectSubtitleTrack?.call(null);
                      setState(() => _drawer = _SideDrawerKind.none);
                      _scheduleHide();
                    },
                  ),
                  for (final track in props.subtitleTracks)
                    ListTile(
                      key: ValueKey('fullscreen-subtitle-option-${track.id}'),
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      title: Text(
                        track.label,
                        style: TextStyle(
                          color: props.activeSubtitleTrackId == track.id
                              ? const Color(0xFFD0BCFF)
                              : Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: props.activeSubtitleTrackId == track.id
                          ? const Icon(
                              Icons.check_rounded,
                              color: Color(0xFFD0BCFF),
                              size: 18,
                            )
                          : null,
                      onTap: () {
                        props.onSelectSubtitleTrack?.call(track.id);
                        setState(() => _drawer = _SideDrawerKind.none);
                        _scheduleHide();
                      },
                    ),
                  if (props.onChangeSubtitleOffset != null) ...[
                    const Divider(color: Colors.white12, height: 22),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          const Text(
                            '时间偏移',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                            ),
                          ),
                          const Spacer(),
                          if (props.subtitleOffset != Duration.zero)
                            TextButton(
                              key: const ValueKey(
                                'fullscreen-subtitle-offset-reset',
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFD0BCFF),
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                              ),
                              onPressed: () => props.onChangeSubtitleOffset
                                  ?.call(Duration.zero),
                              child: const Text(
                                '重置',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          OutlinedButton(
                            key: const ValueKey(
                              'fullscreen-subtitle-offset-minus',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: () => props.onChangeSubtitleOffset?.call(
                              props.subtitleOffset -
                                  const Duration(milliseconds: 500),
                            ),
                            child: const Text('-0.5s'),
                          ),
                          Expanded(
                            child: Text(
                              _subtitleOffsetLabel(props.subtitleOffset),
                              key: const ValueKey(
                                'fullscreen-subtitle-offset-value',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          OutlinedButton(
                            key: const ValueKey(
                              'fullscreen-subtitle-offset-plus',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: () => props.onChangeSubtitleOffset?.call(
                              props.subtitleOffset +
                                  const Duration(milliseconds: 500),
                            ),
                            child: const Text('+0.5s'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _SideDrawerKind.settings => ListView(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
              children: [
                const Text(
                  '画面与播放',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '画面尺寸',
                  style: TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in VideoFitMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: widget.fitMode.value == mode,
                        onSelected: (_) => widget.fitMode.value = mode,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '单集循环',
                    style: TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                  value: snapshot.looping,
                  onChanged: (val) => widget.player.setLooping(val),
                ),
              ],
            ),
            _SideDrawerKind.none => const SizedBox.shrink(),
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _stageListenable,
    builder: (context, _) {
      final player = widget.player;
      final snapshot = _stageSnapshot.value;
      final props = widget.liveProps.value;
      final fit = widget.fitMode.value;
      final showControls =
          _controlsVisible || !snapshot.playing || _accessibleNavigation;

      return ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!snapshot.initialized && widget.poster != null)
              Opacity(
                opacity: snapshot.error == null ? .55 : .25,
                child: widget.poster,
              )
            else if (snapshot.initialized)
              widget.audioOnly
                  ? const Center(
                      child: Icon(
                        Icons.music_note,
                        size: 48,
                        color: Colors.white,
                      ),
                    )
                  : _buildVideoFrame(player, snapshot.aspectRatio, fit),
            if (!widget.audioOnly &&
                props.subtitleCues.isNotEmpty &&
                snapshot.initialized &&
                snapshot.error == null)
              Positioned.fill(
                child: SubtitleOverlay(
                  player: player,
                  cues: props.subtitleCues,
                  offset: props.subtitleOffset,
                  bottomPadding: (!_locked && showControls)
                      ? (widget.isFullscreen ? 98 : 54)
                      : (widget.isFullscreen ? 24 : 12),
                  isFullscreen: widget.isFullscreen,
                ),
              ),
            if (!widget.audioOnly &&
                props.danmakuEnabled &&
                props.danmakuItems.isNotEmpty &&
                snapshot.initialized &&
                snapshot.error == null)
              Positioned.fill(
                child: IgnorePointer(
                  child: DanmakuOverlay(
                    player: player,
                    items: props.danmakuItems,
                    settings: props.danmakuSettings,
                  ),
                ),
              ),
            if (snapshot.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 40, 24, 12),
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snapshot.error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFD0BCFF),
                          ),
                          onPressed: () => player.open(props.source),
                          child: const Text('重新加载'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              if (snapshot.initialized)
                Positioned.fill(child: _buildGestureLayer(context)),
              if (!snapshot.initialized || snapshot.buffering)
                const IgnorePointer(
                  child: Center(
                    child: SizedBox.square(
                      dimension: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
            // Center HUD toast for seek / volume / 2.0x boost / double-tap
            ValueListenableBuilder<
              ({IconData? icon, String text, bool topAligned})?
            >(
              valueListenable: _hud,
              builder: (context, hud, _) {
                if (hud == null) return const SizedBox.shrink();
                return IgnorePointer(
                  child: Align(
                    alignment: hud.topAligned
                        ? const Alignment(0, -0.78)
                        : Alignment.center,
                    child: Container(
                      key: const ValueKey('player-gesture-hud'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC141218),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (hud.icon != null) ...[
                            Icon(
                              hud.icon,
                              size: 17,
                              color: const Color(0xFFD0BCFF),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            hud.text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            // Top & Bottom Scrims + Controls (hidden when screen-locked!)
            if (!_locked &&
                (showControls ||
                    !snapshot.initialized ||
                    snapshot.error != null)) ...[
              if (widget.showTopBar)
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 64,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x99000000), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),
              if (snapshot.initialized && snapshot.error == null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: widget.isFullscreen ? 96 : 56,
                  child: const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xBD000000)],
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.showTopBar)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: _buildTopOverlay(props, snapshot),
                ),
              if (snapshot.initialized && snapshot.error == null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: widget.isFullscreen
                      ? _buildFullscreenBottomDeck(props, snapshot)
                      : _buildInlineBottomControls(props, snapshot),
                ),
            ],
            // Fullscreen lock/unlock button on left & right edge
            if (widget.isFullscreen && showControls)
              Positioned(
                left: 16,
                top: 0,
                bottom: 0,
                child: Center(
                  child: SafeArea(
                    child: IconButton(
                      key: const ValueKey('video-lock-button'),
                      tooltip: _locked ? '解锁屏幕' : '锁定屏幕',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        setState(() {
                          _locked = !_locked;
                          _drawer = _SideDrawerKind.none;
                        });
                        _showHud(
                          _locked
                              ? Icons.lock_rounded
                              : Icons.lock_open_rounded,
                          _locked ? '已锁定屏幕' : '已解锁',
                        );
                        _scheduleHide();
                      },
                      icon: Icon(
                        _locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
            // Thin bottom progress line when controls auto-hide during playback
            if (!showControls &&
                !widget.isFullscreen &&
                snapshot.initialized &&
                snapshot.error == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2,
                child: IgnorePointer(
                  child: ListenableBuilder(
                    listenable: player,
                    builder: (context, _) {
                      final progressRatio =
                          player.initialized &&
                              player.duration.inMilliseconds > 0
                          ? (player.position.inMilliseconds /
                                    player.duration.inMilliseconds)
                                .clamp(0.0, 1.0)
                          : 0.0;
                      return LinearProgressIndicator(
                        value: progressRatio,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFFD0BCFF),
                        ),
                      );
                    },
                  ),
                ),
              ),
            // Resume position toast with one-tap restart option
            Positioned(
              left: 12,
              bottom: widget.isFullscreen ? 94 : 52,
              child: ValueListenableBuilder<Duration?>(
                valueListenable: widget.resumeNotice,
                builder: (context, resumedAt, _) {
                  if (resumedAt == null) return const SizedBox.shrink();
                  return Material(
                    key: const ValueKey('playback-resume-toast'),
                    color: const Color(0xD9141218),
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '已续播至 ${formatPlaybackDuration(resumedAt, padMinutes: false)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            key: const ValueKey('playback-resume-restart'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: widget.onRestartFromBeginning,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              child: Text(
                                '从头播放',
                                style: TextStyle(
                                  color: Color(0xFFD0BCFF),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            // Cancelable autoplay next episode transition banner
            Positioned(
              left: 12,
              right: 12,
              bottom: widget.isFullscreen ? 96 : 54,
              child: ValueListenableBuilder<_AutoplayNotice?>(
                valueListenable: widget.autoplayNotice,
                builder: (context, notice, _) {
                  if (notice == null) return const SizedBox.shrink();
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Material(
                      key: const ValueKey('autoplay-next-banner'),
                      color: const Color(0xE6141218),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '${notice.remainingSeconds}s 后播放下一集：${notice.nextTitle}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              key: const ValueKey('autoplay-next-now'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () =>
                                  widget.onPlayNextNow(notice.nextIndex),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '立即播放',
                                  style: TextStyle(
                                    color: Color(0xFFD0BCFF),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              key: const ValueKey('autoplay-next-cancel'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: widget.onCancelAutoplay,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '取消',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_visibleSubtitleNotice != null)
              Positioned(
                left: 12,
                right: 12,
                top: widget.isFullscreen ? 58 : 44,
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Container(
                      key: const ValueKey('video-subtitle-notice'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC141218),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _visibleSubtitleNotice!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.isFullscreen)
              _buildFullscreenSideDrawer(props, snapshot),
          ],
        ),
      );
    },
  );
}
