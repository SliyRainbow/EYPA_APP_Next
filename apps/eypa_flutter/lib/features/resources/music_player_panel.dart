import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../app/app_settings.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../platform/playback/playback_adapter.dart';
import 'resource_detail_view_model.dart';

/// Mainstream Flutter Material 3 Expressive music stage (inspired by Spotube,
/// OuterTune, Harmonoid, and Android 14/15 Material You media controls):
/// pure rounded-square album art (no skeuomorphic vinyl), ambient blurred cover
/// aura, wavy progress slider with vertical capsule thumb, and stadium-to-squircle
/// primary play/pause button.
class MusicPlayerPanel extends StatefulWidget {
  const MusicPlayerPanel({
    super.key,
    required this.player,
    required this.source,
    required this.cover,
    required this.trackTitle,
    required this.artistLabel,
    required this.images,
    this.fallbackDurationMs,
    this.lrcLines = const [],
    this.lyricsText,
    this.lyricsLoading = false,
    this.onPrevious,
    this.onNext,
    this.onWrapToFirst,
    this.onOpenQueue,
    this.onReport,
    this.reattachedSource,
    this.repeatMode = MusicRepeatMode.off,
    this.autoPlayNext = false,
    this.onRepeatModeChanged,
    this.shuffleEnabled = false,
    this.onShuffleChanged,
    @visibleForTesting this.onLyricsScrollSync,
  });

  final PlaybackAdapter player;
  final String source;
  final String cover;
  final String trackTitle;
  final String artistLabel;
  final MediaImageCache images;
  final int? fallbackDurationMs;
  final List<LrcLine> lrcLines;
  final String? lyricsText;
  final bool lyricsLoading;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onWrapToFirst;
  final VoidCallback? onOpenQueue;
  final VoidCallback? onReport;
  final String? reattachedSource;
  final MusicRepeatMode repeatMode;
  final bool autoPlayNext;
  final ValueChanged<MusicRepeatMode>? onRepeatModeChanged;
  final bool shuffleEnabled;
  final ValueChanged<bool>? onShuffleChanged;
  @visibleForTesting
  final ValueChanged<int>? onLyricsScrollSync;

  @override
  State<MusicPlayerPanel> createState() => _MusicPlayerPanelState();
}

class _MusicPlayerPanelState extends State<MusicPlayerPanel> {
  double? _dragPosition;
  bool _showFullLyrics = false;
  final ScrollController _lyricsScroll = ScrollController(
    keepScrollOffset: false,
  );
  int _anchor = 0;
  GlobalKey _activeKey = GlobalKey();
  int _activeIndex = -1;
  late (bool, bool, String?) _controls;
  (bool, bool, String?) get _controlState =>
      (widget.player.playing, widget.player.initialized, widget.player.error);
  int _lastScrolledLine = -2;
  double _lastViewportHeight = 0;
  bool _pendingInstantCenter = false;
  bool _userScrolling = false;
  Timer? _resumeFollowTimer;
  String? _pendingReattachSource;
  int _trackRevision = 0;
  int _completedRevision = -1;
  bool _pendingAutoPlayAfterOpen = false;

  bool _isAlreadyOpenFor(String source) {
    if (source.isEmpty ||
        !widget.player.initialized ||
        widget.player.error != null) {
      return false;
    }
    if (widget.player.currentSource == source) {
      _pendingReattachSource = null;
      return true;
    }
    if (_pendingReattachSource != null && _pendingReattachSource == source) {
      _pendingReattachSource = null;
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _pendingReattachSource = widget.reattachedSource;
    _syncLooping();
    widget.player.addListener(_onPlayback);
    _resetLyrics();
    if (widget.source.isNotEmpty && !_isAlreadyOpenFor(widget.source)) {
      _openTrack(widget.source, autoPlay: false);
    }
  }

  @override
  void didUpdateWidget(MusicPlayerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayback);
      widget.player.addListener(_onPlayback);
      _pendingReattachSource = widget.reattachedSource;
    }
    if (oldWidget.repeatMode != widget.repeatMode ||
        oldWidget.player != widget.player) {
      _controls = _controlState;
      _syncLooping();
    }
    if (oldWidget.lrcLines != widget.lrcLines ||
        oldWidget.source != widget.source ||
        oldWidget.player != widget.player) {
      _resetLyrics();
    }
    if (oldWidget.source != widget.source ||
        oldWidget.player != widget.player) {
      final autoPlay = _pendingAutoPlayAfterOpen;
      _pendingAutoPlayAfterOpen = false;
      _trackRevision++;
      _completedRevision = -1;
      _dragPosition = null;
      _lastScrolledLine = -2;
      _pendingInstantCenter = true;
      _userScrolling = false;
      _resumeFollowTimer?.cancel();
      if (widget.source.isNotEmpty && !_isAlreadyOpenFor(widget.source)) {
        _openTrack(widget.source, autoPlay: autoPlay);
      }
    }
  }

  void _syncLooping() {
    final shouldLoop = widget.repeatMode == MusicRepeatMode.one;
    if (widget.player.looping != shouldLoop) {
      unawaited(widget.player.setLooping(shouldLoop));
    }
  }

  void _openTrack(String source, {required bool autoPlay}) {
    final rev = _trackRevision;
    unawaited(
      widget.player.open(source).then((_) {
        if (!mounted || rev != _trackRevision) return;
        final player = widget.player;
        if (autoPlay &&
            player.initialized &&
            player.error == null &&
            !player.playing) {
          unawaited(player.play());
        }
      }),
    );
  }

  Future<void> _restartCurrentTrack() async {
    final rev = _trackRevision;
    final player = widget.player;
    await player.seek(Duration.zero);
    if (!mounted ||
        rev != _trackRevision ||
        !identical(widget.player, player)) {
      return;
    }
    if (player.initialized && player.error == null && !player.playing) {
      await player.play();
    }
  }

  void _cycleRepeatMode() {
    final next = widget.repeatMode.next;
    unawaited(widget.player.setLooping(next == MusicRepeatMode.one));
    widget.onRepeatModeChanged?.call(next);
  }

  void _checkTrackCompletion() {
    final player = widget.player;
    if (!player.isAtTrackEnd) {
      if (player.isBeforeCompletionResetWindow) {
        _completedRevision = -1;
      }
      return;
    }

    if (_completedRevision == _trackRevision) return;

    switch (widget.repeatMode) {
      case MusicRepeatMode.one:
        return;
      case MusicRepeatMode.all:
        _completedRevision = _trackRevision;
        if (widget.onNext != null) {
          _pendingAutoPlayAfterOpen = true;
          widget.onNext!();
        } else if (widget.onWrapToFirst != null) {
          _pendingAutoPlayAfterOpen = true;
          widget.onWrapToFirst!();
        } else {
          unawaited(_restartCurrentTrack());
        }
      case MusicRepeatMode.off:
        if (!widget.autoPlayNext || widget.onNext == null) return;
        _completedRevision = _trackRevision;
        _pendingAutoPlayAfterOpen = true;
        widget.onNext!();
    }
  }

  void _resetLyrics() {
    _activeIndex = _activeLrcIndex(widget.player.position);
    _controls = _controlState;
    _anchor = math.max(0, _activeIndex);
    _activeKey = GlobalKey();
    _lastScrolledLine = -2;
    _pendingInstantCenter = true;
  }

  void _onPlayback() {
    if (!mounted) return;
    _checkTrackCompletion();
    final current = _activeLrcIndex(widget.player.position);
    if (current == _activeIndex && _controls == _controlState) return;
    setState(() {
      if (current != _activeIndex) _activeKey = GlobalKey();
      _activeIndex = current;
      _controls = _controlState;
    });
  }

  @override
  void dispose() {
    _resumeFollowTimer?.cancel();
    widget.player.removeListener(_onPlayback);
    _lyricsScroll.dispose();
    super.dispose();
  }

  static String _formatTime(Duration time) {
    final totalSeconds = time.inSeconds.clamp(0, 359999);
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Duration _effectiveDuration(PlaybackAdapter player) {
    if (player.duration > Duration.zero) return player.duration;
    final ms = widget.fallbackDurationMs;
    if (ms != null && ms > 0) return Duration(milliseconds: ms);
    return Duration.zero;
  }

  int _activeLrcIndex(Duration position) {
    final lines = widget.lrcLines;
    if (lines.isEmpty) return -1;
    var low = 0;
    var high = lines.length - 1;
    var result = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].time <= position) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }

  bool _onLyricsScrollNotification(ScrollNotification notification) {
    if ((notification is ScrollStartNotification &&
            notification.dragDetails != null) ||
        (notification is ScrollUpdateNotification &&
            notification.dragDetails != null)) {
      _pauseAutoFollow();
    }
    return false;
  }

  void _pauseAutoFollow() {
    _resumeFollowTimer?.cancel();
    if (!_userScrolling) {
      setState(() => _userScrolling = true);
    }
    _resumeFollowTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() {
        _userScrolling = false;
        _lastScrolledLine = -2;
      });
    });
  }

  void _resumeAutoFollow() {
    _resumeFollowTimer?.cancel();
    setState(() {
      _userScrolling = false;
      _lastScrolledLine = -2;
    });
  }

  void _openLyricsMode() {
    if (_showFullLyrics) return;
    _resumeFollowTimer?.cancel();
    setState(() {
      _showFullLyrics = true;
      _resetLyrics();
      _userScrolling = false;
      _lastScrolledLine = -2;
      _pendingInstantCenter = true;
    });
  }

  void _closeLyricsMode() {
    if (!_showFullLyrics) return;
    _resumeFollowTimer?.cancel();
    setState(() {
      _showFullLyrics = false;
      _userScrolling = false;
    });
  }

  void _syncLyricsScroll(int activeIndex) {
    widget.onLyricsScrollSync?.call(activeIndex);
    if (!mounted ||
        !_showFullLyrics ||
        activeIndex != _activeIndex ||
        _userScrolling ||
        !_lyricsScroll.hasClients ||
        widget.lrcLines.isEmpty) {
      return;
    }
    final targetIndex = activeIndex >= 0 ? activeIndex : 0;
    if (targetIndex >= widget.lrcLines.length ||
        _lyricsScroll.positions.length != 1) {
      return;
    }

    final pos = _lyricsScroll.position;
    final viewportChanged =
        (pos.viewportDimension - _lastViewportHeight).abs() > 1.0;
    final instant = _pendingInstantCenter || viewportChanged;
    if (!instant && activeIndex == _lastScrolledLine) {
      return;
    }

    final ctx = _activeKey.currentContext;
    if (ctx == null) {
      // After a large seek, start a fresh pair of lazy slivers around the
      // requested lyric without measuring every variable-height predecessor.
      if (_anchor != targetIndex) {
        setState(() {
          _anchor = targetIndex;
          _pendingInstantCenter = true;
        });
      } else if (pos.pixels != 0) {
        // Manual scrolling can evict the anchor itself.
        _pendingInstantCenter = true;
        _lyricsScroll.jumpTo(0);
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _syncLyricsScroll(activeIndex),
        );
      }
      return;
    }
    final renderObject = ctx.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (viewport == null) return;

    _pendingInstantCenter = false;
    _lastScrolledLine = activeIndex;
    _lastViewportHeight = pos.viewportDimension;

    final center = renderObject.localToGlobal(
      renderObject.size.center(Offset.zero),
      ancestor: viewport,
    );
    final centered = pos.pixels + center.dy - pos.viewportDimension / 2;
    final target = centered.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if ((pos.pixels - target).abs() < 0.5) return;

    if (instant || MediaQuery.disableAnimationsOf(context)) {
      _lyricsScroll.jumpTo(target);
    } else {
      unawaited(
        _lyricsScroll.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _seekRelative(PlaybackAdapter player, int deltaSeconds) {
    if (!player.initialized) return;
    final totalMs = _effectiveDuration(player).inMilliseconds;
    final nextMs = (player.position.inMilliseconds + deltaSeconds * 1000).clamp(
      0,
      totalMs > 0 ? totalMs : 0x7fffffff,
    );
    unawaited(player.seek(Duration(milliseconds: nextMs)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final baseSurface = isDark
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainer;
    final player = widget.player;
    final activeIndex = _activeIndex;
    if (_showFullLyrics && widget.lrcLines.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _syncLyricsScroll(activeIndex),
      );
    }
    final hasLyrics =
        widget.lrcLines.isNotEmpty ||
        (widget.lyricsText?.trim().isNotEmpty ?? false);

    return ClipRect(
      child: ColoredBox(
        color: baseSurface,
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                key: const ValueKey('music-backdrop-repaint-boundary'),
                child: IgnorePointer(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (widget.cover.isNotEmpty)
                        Transform.scale(
                          scale: 1.45,
                          child: ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 44,
                              sigmaY: 44,
                              tileMode: TileMode.clamp,
                            ),
                            child: Opacity(
                              opacity: isDark ? 0.34 : 0.26,
                              child: MediaImage(
                                source: widget.cover,
                                cache: widget.images,
                                decodeWidth: 240,
                              ),
                            ),
                          ),
                        ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              baseSurface.withValues(
                                alpha: isDark ? 0.44 : 0.48,
                              ),
                              baseSurface.withValues(
                                alpha: isDark ? 0.86 : 0.84,
                              ),
                              scheme.surface,
                            ],
                            stops: const [0.0, 0.74, 1.0],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTopBar(scheme, hasLyrics: hasLyrics),
                    const SizedBox(height: 10),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      height: _showFullLyrics ? 140 : 108,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _showFullLyrics
                            ? _buildLyricsStage(scheme, activeIndex)
                            : _buildShowcaseRow(
                                theme,
                                scheme,
                                player,
                                activeIndex,
                                hasLyrics: hasLyrics,
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildExpressiveControls(scheme, player),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(ColorScheme scheme, {required bool hasLyrics}) {
    final pillBg = scheme.surface.withValues(alpha: 0.58);
    return Row(
      children: [
        BackButton(
          color: scheme.onSurface,
          style: IconButton.styleFrom(
            backgroundColor: pillBg,
            visualDensity: VisualDensity.compact,
          ),
        ),
        const Spacer(),
        if (hasLyrics || widget.lyricsLoading)
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StageModeChip(
                  label: '封面',
                  selected: !_showFullLyrics,
                  onTap: _closeLyricsMode,
                ),
                _StageModeChip(
                  label: '歌词',
                  selected: _showFullLyrics,
                  onTap: _openLyricsMode,
                ),
              ],
            ),
          ),
        if (widget.onReport != null) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: '举报作品',
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(backgroundColor: pillBg),
            onPressed: widget.onReport,
            icon: Icon(
              Icons.flag_outlined,
              size: 19,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildShowcaseRow(
    ThemeData theme,
    ColorScheme scheme,
    PlaybackAdapter player,
    int activeIndex, {
    required bool hasLyrics,
  }) {
    final hasActiveLine =
        activeIndex >= 0 && activeIndex < widget.lrcLines.length;
    final rawLine = hasActiveLine
        ? widget.lrcLines[activeIndex].text
        : widget.lrcLines.isNotEmpty
        ? widget.lrcLines.first.text
        : null;
    final currentLine = rawLine?.replaceAll('\n', ' · ');

    return Padding(
      key: const ValueKey('music-stage-showcase'),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: hasLyrics ? _openLyricsMode : player.toggle,
            child: AnimatedScale(
              scale: player.playing ? 1.0 : 0.95,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.32),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: widget.cover.isNotEmpty
                    ? MediaImage(
                        source: widget.cover,
                        cache: widget.images,
                        decodeWidth: 360,
                      )
                    : Icon(
                        Icons.music_note_rounded,
                        color: scheme.primary,
                        size: 40,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  widget.trackTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    height: 1.26,
                  ),
                ),
                if (widget.artistLabel.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    widget.artistLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (currentLine != null && currentLine.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _openLyricsMode,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 14,
                          color: hasActiveLine
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            currentLine,
                            key: const ValueKey('music-inline-lyric'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: hasActiveLine
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                              fontSize: 12.5,
                              fontWeight: hasActiveLine
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsStage(ColorScheme scheme, int activeIndex) {
    if (widget.lyricsLoading) {
      return const Center(
        key: ValueKey('music-stage-lyrics-loading'),
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (widget.lrcLines.isNotEmpty) {
      const center = ValueKey('lyrics-after');
      Widget lineAt(int index) => _buildLyricLineItem(
        scheme: scheme,
        isDark: scheme.brightness == Brightness.dark,
        index: index,
        activeIndex: activeIndex,
        line: widget.lrcLines[index],
      );
      return Stack(
        key: const ValueKey('music-stage-lyrics-lrc'),
        children: [
          Positioned.fill(
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0.0, 0.13, 0.87, 1.0],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      _syncLyricsScroll(
                        _activeLrcIndex(widget.player.position),
                      );
                    }
                  });
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onLyricsScrollNotification,
                  child: CustomScrollView(
                    key: ValueKey(_anchor),
                    controller: _lyricsScroll,
                    anchor: 0.5,
                    center: center,
                    slivers: [
                      SliverList.builder(
                        itemCount: _anchor,
                        itemBuilder: (_, i) => lineAt(_anchor - 1 - i),
                      ),
                      SliverList.builder(
                        key: center,
                        itemCount: widget.lrcLines.length - _anchor,
                        itemBuilder: (_, i) => lineAt(_anchor + i),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 80)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_userScrolling && activeIndex >= 0)
            Positioned(
              right: 6,
              bottom: 6,
              child: Material(
                color: scheme.secondaryContainer.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(999),
                elevation: 1,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _resumeAutoFollow,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.my_location_rounded,
                          size: 13,
                          color: scheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '回到当前',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    final plain = widget.lyricsText?.trim() ?? '';
    if (plain.isEmpty) {
      return Center(
        key: const ValueKey('music-stage-lyrics-empty'),
        child: Text(
          '纯音乐或暂未附上歌词',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('music-stage-lyrics-plain'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Text(
        plain,
        textAlign: TextAlign.center,
        style: TextStyle(color: scheme.onSurface, fontSize: 13, height: 1.65),
      ),
    );
  }

  Widget _buildLyricLineItem({
    required ColorScheme scheme,
    required bool isDark,
    required int index,
    required int activeIndex,
    required LrcLine line,
  }) {
    final active = index == activeIndex;
    final isPast = activeIndex >= 0 && index < activeIndex;
    final dotColor = active
        ? scheme.primary
        : scheme.onSurfaceVariant.withValues(alpha: 0.36);
    final dotSize = active ? 6.5 : 4.5;

    return Padding(
      key: index == math.max(0, activeIndex) ? _activeKey : null,
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              _resumeFollowTimer?.cancel();
              _userScrolling = false;
              _lastScrolledLine = -2;
              _resumeAutoFollow();
              widget.player.seek(line.time);
            },
            child: AnimatedPadding(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(
                vertical: active ? 6.5 : 4.5,
                horizontal: 12,
              ),
              child: line.isInterlude
                  ? Semantics(
                      label: '器乐间奏',
                      selected: active,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var d = 0; d < 3; d++) ...[
                              if (d > 0) const SizedBox(width: 7),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: dotSize,
                                height: dotSize,
                                decoration: BoxDecoration(
                                  color: dotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: active
                            ? scheme.primary
                            : scheme.onSurfaceVariant.withValues(
                                alpha: isPast
                                    ? 0.36
                                    : (activeIndex < 0 && index == 0
                                          ? 0.74
                                          : 0.48),
                              ),
                        fontSize: active
                            ? (line.isCredit ? 13.5 : 16.0)
                            : (line.isCredit ? 11.5 : 13.0),
                        fontWeight: active
                            ? FontWeight.w800
                            : (isPast ? FontWeight.w400 : FontWeight.w500),
                        height: 1.38,
                      ),
                      child: Text(
                        line.text,
                        key: active
                            ? const ValueKey('music-active-lyric-text')
                            : null,
                        textAlign: TextAlign.center,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpressiveControls(ColorScheme scheme, PlaybackAdapter player) {
    if (player.error != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.errorContainer.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 17,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                player.error!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onErrorContainer, fontSize: 12),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: widget.source.isEmpty
                  ? null
                  : () => player.open(widget.source),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          RepaintBoundary(
            key: const ValueKey('music-timeline-repaint-boundary'),
            child: ListenableBuilder(
              listenable: player,
              builder: (_, _) => StatefulBuilder(
                builder: (context, update) => _timeline(scheme, player, update),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                key: const ValueKey('music-repeat-mode-button'),
                visualDensity: VisualDensity.compact,
                tooltip: widget.repeatMode.label,
                onPressed: widget.onRepeatModeChanged != null
                    ? _cycleRepeatMode
                    : null,
                icon: Icon(
                  widget.repeatMode == MusicRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 21,
                  color: widget.repeatMode == MusicRepeatMode.off
                      ? scheme.onSurfaceVariant.withValues(alpha: 0.65)
                      : scheme.primary,
                ),
              ),
              IconButton(
                key: const ValueKey('music-shuffle-mode-button'),
                visualDensity: VisualDensity.compact,
                tooltip: widget.shuffleEnabled ? '随机播放：开' : '随机播放：关',
                onPressed: widget.onShuffleChanged != null
                    ? () => widget.onShuffleChanged!(!widget.shuffleEnabled)
                    : null,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 21,
                  color: widget.onShuffleChanged == null
                      ? scheme.onSurfaceVariant.withValues(alpha: 0.38)
                      : widget.shuffleEnabled
                      ? scheme.primary
                      : scheme.onSurfaceVariant.withValues(alpha: 0.65),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '快退 10 秒',
                onPressed: player.initialized
                    ? () => _seekRelative(player, -10)
                    : null,
                icon: const Icon(Icons.replay_10_rounded, size: 21),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '上一首',
                onPressed: widget.onPrevious,
                icon: const Icon(Icons.skip_previous_rounded, size: 27),
              ),
              Semantics(
                button: true,
                label: player.playing ? '暂停' : '播放',
                child: Tooltip(
                  message: player.playing ? '暂停' : '播放',
                  child: Material(
                    color: widget.source.isEmpty
                        ? scheme.surfaceContainerHighest
                        : scheme.primary,
                    borderRadius: BorderRadius.circular(
                      player.playing ? 14 : 22,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.source.isEmpty ? null : player.toggle,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        width: 64,
                        height: 44,
                        alignment: Alignment.center,
                        child: Icon(
                          player.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 27,
                          color: widget.source.isEmpty
                              ? scheme.onSurfaceVariant
                              : scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '下一首',
                onPressed: widget.onNext,
                icon: const Icon(Icons.skip_next_rounded, size: 27),
              ),
              if (widget.onOpenQueue != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '选择曲目',
                  onPressed: widget.onOpenQueue,
                  icon: const Icon(Icons.queue_music_rounded, size: 21),
                )
              else
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '快进 10 秒',
                  onPressed: player.initialized
                      ? () => _seekRelative(player, 10)
                      : null,
                  icon: const Icon(Icons.forward_10_rounded, size: 21),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timeline(
    ColorScheme scheme,
    PlaybackAdapter player,
    StateSetter update,
  ) {
    final effectiveDur = _effectiveDuration(player);
    final maxMs = effectiveDur.inMilliseconds > 0
        ? effectiveDur.inMilliseconds.toDouble()
        : 1.0;
    final currentMs =
        (_dragPosition ?? player.position.inMilliseconds.toDouble()).clamp(
          0.0,
          maxMs,
        );
    final displayPos = _dragPosition != null
        ? Duration(milliseconds: _dragPosition!.round())
        : player.position;
    final waveActive =
        player.playing &&
        _dragPosition == null &&
        !MediaQuery.disableAnimationsOf(context);
    final phase =
        (player.position.inMilliseconds % 1800) / 1800.0 * math.pi * 2;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: waveActive ? 2.4 : 0.0),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (context, amplitude, _) => SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              trackShape: _WavyAudioTrackShape(
                amplitude: amplitude,
                phase: phase,
              ),
              thumbShape: const _CapsuleThumbShape(),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 13),
              activeTrackColor: scheme.primary,
              inactiveTrackColor: scheme.outlineVariant.withValues(alpha: 0.5),
              thumbColor: scheme.primary,
            ),
            child: SizedBox(
              height: 24,
              child: Slider(
                value: currentMs,
                max: maxMs,
                onChanged: player.initialized
                    ? (val) => update(() => _dragPosition = val)
                    : null,
                onChangeEnd: player.initialized
                    ? (val) {
                        player.seek(Duration(milliseconds: val.round()));
                        update(() => _dragPosition = null);
                      }
                    : null,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatTime(displayPos),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                _formatTime(effectiveDur),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Android 14/15 Material You style squiggly wave active track + flat inactive track.
class _WavyAudioTrackShape extends SliderTrackShape {
  const _WavyAudioTrackShape({required this.amplitude, required this.phase});

  final double amplitude;
  final double phase;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 4;
    final left = offset.dx + 4;
    final width = math.max(0.0, parentBox.size.width - 8);
    final top = offset.dy + (parentBox.size.height - trackHeight) / 2;
    return Rect.fromLTWH(left, top, width, trackHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (rect.width <= 0) return;

    final canvas = context.canvas;
    final strokeWidth = sliderTheme.trackHeight ?? 3.5;
    final centerY = rect.center.dy;
    final activeEnd = (thumbCenter.dx - 5).clamp(rect.left, rect.right);
    final inactiveStart = (thumbCenter.dx + 5).clamp(rect.left, rect.right);

    if (inactiveStart < rect.right) {
      final inactivePaint = Paint()
        ..color = sliderTheme.inactiveTrackColor ?? Colors.grey
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(inactiveStart, centerY),
        Offset(rect.right, centerY),
        inactivePaint,
      );
    }

    if (activeEnd > rect.left) {
      final activePaint = Paint()
        ..color = sliderTheme.activeTrackColor ?? Colors.purple
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      if (amplitude <= 0.15) {
        canvas.drawLine(
          Offset(rect.left, centerY),
          Offset(activeEnd, centerY),
          activePaint,
        );
      } else {
        const wavelength = 22.0;
        final path = Path();
        var x = rect.left;
        var first = true;
        while (x <= activeEnd) {
          final y =
              centerY +
              math.sin(((x - rect.left) / wavelength) * math.pi * 2 - phase) *
                  amplitude;
          if (first) {
            path.moveTo(x, y);
            first = false;
          } else {
            path.lineTo(x, y);
          }
          x += 2.0;
        }
        final endY =
            centerY +
            math.sin(
                  ((activeEnd - rect.left) / wavelength) * math.pi * 2 - phase,
                ) *
                amplitude;
        path.lineTo(activeEnd, endY);
        canvas.drawPath(path, activePaint);
      }
    }
  }
}

/// Material 3 Expressive vertical bar capsule thumb (`4×16`).
class _CapsuleThumbShape extends SliderComponentShape {
  const _CapsuleThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(6, 16);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final extraHeight = activationAnimation.value * 4;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 4.5, height: 15 + extraHeight),
      const Radius.circular(999),
    );
    context.canvas.drawRRect(
      rrect,
      Paint()..color = sliderTheme.thumbColor ?? sliderTheme.activeTrackColor!,
    );
  }
}

class _StageModeChip extends StatelessWidget {
  const _StageModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
