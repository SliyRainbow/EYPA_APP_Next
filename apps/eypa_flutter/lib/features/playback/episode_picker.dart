import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/resource.dart';

/// Minimalist flat Material 3 single-row episode / track bar with symmetric
/// padding and flush edge alignment.
class EpisodeSectionCard extends StatelessWidget {
  const EpisodeSectionCard({
    super.key,
    required this.episodes,
    required this.activeIndex,
    required this.onSelect,
    required this.onOpenSheet,
    this.isMusic = false,
  });

  final List<Episode> episodes;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSheet;
  final bool isMusic;

  @override
  Widget build(BuildContext context) {
    if (episodes.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final safeIndex = activeIndex.clamp(0, episodes.length - 1);
    final currentEp = episodes[safeIndex];

    return Material(
      key: const ValueKey('episode-section-card'),
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('episode-section-header'),
        onTap: onOpenSheet,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            children: [
              Text(
                isMusic ? '曲目' : '选集',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Text(
                        '${safeIndex + 1}/${episodes.length} · ${currentEp.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: cs.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: cs.primary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showEpisodePickerSheet(
  BuildContext context, {
  required Listenable listenable,
  required List<Episode> Function() episodesBuilder,
  required int Function() activeIndexBuilder,
  required ValueChanged<int> onSelect,
  Listenable? autoPlayNextListenable,
  bool Function()? autoPlayNextBuilder,
  ValueChanged<bool>? onToggleAutoPlayNext,
  bool isMusic = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _EpisodePickerSheet(
      listenable: listenable,
      episodesBuilder: episodesBuilder,
      activeIndexBuilder: activeIndexBuilder,
      onSelect: onSelect,
      autoPlayNextListenable: autoPlayNextListenable,
      autoPlayNextBuilder: autoPlayNextBuilder,
      onToggleAutoPlayNext: onToggleAutoPlayNext,
      isMusic: isMusic,
    ),
  );
}

bool _sameEpisodes(List<Episode> a, List<Episode> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final left = a[i];
    final right = b[i];
    if (identical(left, right)) continue;
    if (left.id != right.id ||
        left.title != right.title ||
        left.url != right.url ||
        left.durationMs != right.durationMs) {
      return false;
    }
  }
  return true;
}

int _resolveActiveIndex(int rawIndex, int episodeCount) {
  if (episodeCount <= 0) return 0;
  return rawIndex.clamp(0, episodeCount - 1);
}

double _computeItemExtent(BuildContext context) {
  final textScaler = MediaQuery.textScalerOf(context);
  final titleHeight = textScaler.scale(14.5) * 1.25;
  final durationHeight = textScaler.scale(12.5) * 1.35;
  final contentHeight = math.max(18.0, math.max(titleHeight, durationHeight));
  // 20dp vertical row padding (10 top + 10 bottom) + 2dp inter-row gap.
  return (contentHeight + 20.0).ceilToDouble() + 2.0;
}

class _EpisodePickerSheet extends StatefulWidget {
  const _EpisodePickerSheet({
    required this.listenable,
    required this.episodesBuilder,
    required this.activeIndexBuilder,
    required this.onSelect,
    this.autoPlayNextListenable,
    this.autoPlayNextBuilder,
    this.onToggleAutoPlayNext,
    required this.isMusic,
  });

  final Listenable listenable;
  final List<Episode> Function() episodesBuilder;
  final int Function() activeIndexBuilder;
  final ValueChanged<int> onSelect;
  final Listenable? autoPlayNextListenable;
  final bool Function()? autoPlayNextBuilder;
  final ValueChanged<bool>? onToggleAutoPlayNext;
  final bool isMusic;

  @override
  State<_EpisodePickerSheet> createState() => _EpisodePickerSheetState();
}

class _EpisodePickerSheetState extends State<_EpisodePickerSheet> {
  static const double _listTopPadding = 7.0;
  static const double _listBottomPadding = 15.0;
  static const double _listVerticalPadding =
      _listTopPadding + _listBottomPadding;

  late List<Episode> _episodes;
  late int _activeIndex;

  @override
  void initState() {
    super.initState();
    _episodes = widget.episodesBuilder();
    _activeIndex = _resolveActiveIndex(
      widget.activeIndexBuilder(),
      _episodes.length,
    );
    widget.listenable.addListener(_onEpisodeStateChanged);
  }

  @override
  void didUpdateWidget(covariant _EpisodePickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onEpisodeStateChanged);
      widget.listenable.addListener(_onEpisodeStateChanged);
    }
    _episodes = widget.episodesBuilder();
    _activeIndex = _resolveActiveIndex(
      widget.activeIndexBuilder(),
      _episodes.length,
    );
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onEpisodeStateChanged);
    super.dispose();
  }

  void _onEpisodeStateChanged() {
    final nextEpisodes = widget.episodesBuilder();
    final nextActiveIndex = _resolveActiveIndex(
      widget.activeIndexBuilder(),
      nextEpisodes.length,
    );
    if (nextActiveIndex == _activeIndex &&
        _sameEpisodes(_episodes, nextEpisodes)) {
      return;
    }
    setState(() {
      _episodes = nextEpisodes;
      _activeIndex = nextActiveIndex;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_episodes.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.65;
    final itemExtent = _computeItemExtent(context);
    final naturalListHeight =
        _episodes.length * itemExtent + _listVerticalPadding;
    final showAutoPlay =
        !widget.isMusic &&
        widget.autoPlayNextBuilder != null &&
        widget.onToggleAutoPlayNext != null;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '选择${widget.isMusic ? '曲目' : '分集'}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '共 ${_episodes.length} ${widget.isMusic ? '首' : '集'}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  if (showAutoPlay)
                    _AutoPlayNextToggle(
                      listenable:
                          widget.autoPlayNextListenable ?? widget.listenable,
                      valueBuilder: widget.autoPlayNextBuilder!,
                      onChanged: widget.onToggleAutoPlayNext!,
                    ),
                ],
              ),
            ),
          ),
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: cs.outlineVariant.withValues(alpha: 0.35),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: naturalListHeight),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(
                  12,
                  _listTopPadding,
                  12,
                  _listBottomPadding,
                ),
                itemCount: _episodes.length,
                itemExtent: itemExtent,
                itemBuilder: (context, i) {
                  final selected = i == _activeIndex;
                  final ep = _episodes[i];
                  final durationLabel =
                      formatDurationMs(
                        ep.durationMs,
                        padMinutes: false,
                        includeHours: false,
                      ) ??
                      '';

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Material(
                      color: selected
                          ? cs.primary.withValues(alpha: 0.10)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          widget.onSelect(i);
                          Navigator.pop(context);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Center(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    ep.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.25,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: selected
                                          ? cs.primary
                                          : cs.onSurface,
                                    ),
                                  ),
                                ),
                                if (durationLabel.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Text(
                                    durationLabel,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: selected
                                          ? cs.primary.withValues(alpha: 0.85)
                                          : cs.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                                if (selected) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.equalizer_rounded,
                                    size: 18,
                                    color: cs.primary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AutoPlayNextToggle extends StatefulWidget {
  const _AutoPlayNextToggle({
    required this.listenable,
    required this.valueBuilder,
    required this.onChanged,
  });

  final Listenable listenable;
  final bool Function() valueBuilder;
  final ValueChanged<bool> onChanged;

  @override
  State<_AutoPlayNextToggle> createState() => _AutoPlayNextToggleState();
}

class _AutoPlayNextToggleState extends State<_AutoPlayNextToggle> {
  late bool _value;

  @override
  void initState() {
    super.initState();
    _value = widget.valueBuilder();
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _AutoPlayNextToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
    }
    _value = widget.valueBuilder();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final next = widget.valueBuilder();
    if (next != _value) {
      setState(() => _value = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '自动连播',
          style: TextStyle(
            fontSize: 12.5,
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 4),
        Transform.scale(
          scale: 0.82,
          alignment: Alignment.centerRight,
          child: Switch.adaptive(
            key: const ValueKey('episode-autoplay-switch'),
            value: _value,
            onChanged: widget.onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }
}
