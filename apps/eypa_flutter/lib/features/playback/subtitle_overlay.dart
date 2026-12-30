import 'package:flutter/material.dart';
import '../../platform/playback/playback_adapter.dart';
import 'subtitle_parser.dart';

/// Position-driven closed-caption overlay synced to [PlaybackAdapter.position]
/// plus an optional timing [offset]. Listens directly to [player] so pure
/// position ticks never rebuild the enclosing video surface.
class SubtitleOverlay extends StatelessWidget {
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
  Widget build(BuildContext context) {
    if (cues.isEmpty) return const SizedBox.shrink();

    return IgnorePointer(
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final active = SubtitleParser.activeCuesAt(
            cues,
            player.position,
            offset: offset,
          );
          if (active.isEmpty) return const SizedBox.shrink();

          final lines = <String>[];
          for (final cue in active) {
            if (!lines.contains(cue.text)) {
              lines.add(cue.text);
            }
          }
          final display = lines.join('\n');
          if (display.isEmpty) return const SizedBox.shrink();

          return SafeArea(
            top: false,
            bottom: isFullscreen,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPadding),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isFullscreen ? 720 : 520,
                  ),
                  child: DecoratedBox(
                    key: const ValueKey('video-subtitle-pill'),
                    decoration: BoxDecoration(
                      color: const Color(0xB8000000),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isFullscreen ? 12 : 10,
                        vertical: isFullscreen ? 5 : 4,
                      ),
                      child: Text(
                        display,
                        key: const ValueKey('video-subtitle-text'),
                        textAlign: TextAlign.center,
                        softWrap: true,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isFullscreen ? 16 : 13.5,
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
          );
        },
      ),
    );
  }
}
