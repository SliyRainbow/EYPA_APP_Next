import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/app_system_ui.dart';
import '../../design_system/components/media_image.dart';
import '../../domain/models/resource.dart';
import '../../platform/playback/playback_adapter.dart';
import '../playback/player_panel.dart';

/// Plays game showcase trailer videos using the shared [PlayerPanel].
class GameTrailerPlayerScreen extends StatefulWidget {
  const GameTrailerPlayerScreen({
    super.key,
    required this.player,
    required this.trailers,
    required this.initialIndex,
    required this.gameTitle,
    required this.images,
    this.posterSource = '',
  });

  final PlaybackAdapter player;
  final List<GameShowcaseMedia> trailers;
  final int initialIndex;
  final String gameTitle;
  final MediaImageCache images;
  final String posterSource;

  @override
  State<GameTrailerPlayerScreen> createState() =>
      _GameTrailerPlayerScreenState();
}

class _GameTrailerPlayerScreenState extends State<GameTrailerPlayerScreen> {
  late int _activeIndex;

  @override
  void initState() {
    super.initState();
    _activeIndex = widget.trailers.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.trailers.length - 1);
  }

  String _titleFor(int index) {
    final item = widget.trailers[index];
    if (item.label.isNotEmpty) return item.label;
    final suffix = widget.trailers.length > 1 ? '宣传视频 ${index + 1}' : '宣传视频';
    return widget.gameTitle.trim().isNotEmpty
        ? '${widget.gameTitle.trim()} · $suffix'
        : suffix;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeTrailer = widget.trailers[_activeIndex];
    final episodes = widget.trailers.length > 1
        ? [
            for (var i = 0; i < widget.trailers.length; i++)
              Episode(
                widget.trailers[i].label.isNotEmpty
                    ? widget.trailers[i].label
                    : '宣传视频 ${i + 1}',
                widget.trailers[i].source,
                id: i + 1,
                durationMs: widget.trailers[i].durationMs,
              ),
          ]
        : const <Episode>[];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.style(theme.brightness, video: true),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Center(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: PlayerPanel(
                key: const ValueKey('game-trailer-player'),
                player: widget.player,
                source: activeTrailer.source,
                title: _titleFor(_activeIndex),
                episodes: episodes,
                activeEpisodeIndex: _activeIndex,
                onSelectEpisode: episodes.isNotEmpty
                    ? (index) => setState(() => _activeIndex = index)
                    : null,
                showTopBar: true,
                poster: widget.posterSource.isNotEmpty
                    ? MediaImage(
                        source: widget.posterSource,
                        cache: widget.images,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
