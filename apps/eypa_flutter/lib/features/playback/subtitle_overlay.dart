import 'package:flutter/material.dart';
import '../../platform/playback/playback_adapter.dart';
import 'subtitle_parser.dart';

/// Position-driven closed-caption overlay synced to [PlaybackAdapter.position]
/// plus an optional timing [offset]. Listens directly to [player] so pure
/// position ticks never rebuild the enclosing video surface, and caches the
/// active cue validity window so steady playback ticks return in `O(1)`
/// without re-scanning cues or rebuilding the overlay subtree.
class SubtitleOverlay extends StatefulWidget {
  const SubtitleOverlay({
    super.key,
    required this.player,
    required this.cues,
    this.offset = Duration.zero,
    this.bottomPadding = 12,
    this.isFullscreen = false,
  });

  final PlaybackAdapter player;
  final List<SubtitleCue> cues;
  final Duration offset;
  final double bottomPadding;
  final bool isFullscreen;

  @override
  State<SubtitleOverlay> createState() => _SubtitleOverlayState();
}

class _SubtitleOverlayState extends State<SubtitleOverlay> {
  late SubtitleCueIndex _index;
  Duration? _lastEffective;
  Duration? _validUntil;
  String _displayText = '';

  @override
  void initState() {
    super.initState();
    _index = SubtitleCueIndex(widget.cues);
    _recomputeDisplayText();
    widget.player.addListener(_onPlayerTick);
  }

  @override
  void didUpdateWidget(covariant SubtitleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    var needsRecompute = false;
    if (!identical(oldWidget.player, widget.player)) {
      oldWidget.player.removeListener(_onPlayerTick);
      widget.player.addListener(_onPlayerTick);
      needsRecompute = true;
    }
    if (!identical(oldWidget.cues, widget.cues)) {
      _index = SubtitleCueIndex(widget.cues);
      needsRecompute = true;
    }
    if (oldWidget.offset != widget.offset) {
      needsRecompute = true;
    }
    if (needsRecompute) {
      _lastEffective = null;
      _validUntil = null;
      _recomputeDisplayText();
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerTick);
    super.dispose();
  }

  void _onPlayerTick() {
    if (_index.isEmpty) return;
    final position = widget.player.position;
    final effective = position + widget.offset;
    final lastEffective = _lastEffective;
    if (lastEffective != null && effective >= lastEffective) {
      final validUntil = _validUntil;
      if (validUntil == null || effective < validUntil) {
        return;
      }
    }

    final previousText = _displayText;
    _recomputeDisplayText(position: position);
    if (_displayText != previousText && mounted) {
      setState(() {});
    }
  }

  void _recomputeDisplayText({Duration? position}) {
    if (_index.isEmpty) {
      _lastEffective = null;
      _validUntil = null;
      _displayText = '';
      return;
    }
    final currentPosition = position ?? widget.player.position;
    final effective = currentPosition + widget.offset;
    final lookup = _index.lookup(currentPosition, offset: widget.offset);
    _lastEffective = effective;
    _validUntil = lookup.validUntil;
    _displayText = _formatDisplayText(lookup.cues);
  }

  static String _formatDisplayText(List<SubtitleCue> active) {
    if (active.isEmpty) return '';
    if (active.length == 1) return active[0].text;
    final lines = <String>[];
    for (final cue in active) {
      if (!lines.contains(cue.text)) {
        lines.add(cue.text);
      }
    }
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    if (_index.isEmpty || _displayText.isEmpty) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      child: SafeArea(
        top: false,
        bottom: widget.isFullscreen,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.isFullscreen ? 720 : 520,
              ),
              child: DecoratedBox(
                key: const ValueKey('video-subtitle-pill'),
                decoration: BoxDecoration(
                  color: const Color(0xB8000000),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.isFullscreen ? 12 : 10,
                    vertical: widget.isFullscreen ? 5 : 4,
                  ),
                  child: Text(
                    _displayText,
                    key: const ValueKey('video-subtitle-text'),
                    textAlign: TextAlign.center,
                    softWrap: true,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.isFullscreen ? 16 : 13.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      shadows: const [
                        Shadow(
                          color: Color(0xE6000000),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                        Shadow(
                          color: Color(0xCC000000),
                          blurRadius: 1.5,
                          offset: Offset(0.5, -0.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
