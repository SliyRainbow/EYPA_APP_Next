import 'package:flutter/material.dart';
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
      isMusic: isMusic,
    ),
  );
}

class _EpisodePickerSheet extends StatelessWidget {
  const _EpisodePickerSheet({
    required this.listenable,
    required this.episodesBuilder,
    required this.activeIndexBuilder,
    required this.onSelect,
    required this.isMusic,
  });

  final Listenable listenable;
  final List<Episode> Function() episodesBuilder;
  final int Function() activeIndexBuilder;
  final ValueChanged<int> onSelect;
  final bool isMusic;

  static String _formatDuration(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return '';
    final totalSec = (durationMs / 1000).round();
    final min = totalSec ~/ 60;
    final sec = (totalSec % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.65;

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final episodes = episodesBuilder();
        if (episodes.isEmpty) return const SizedBox.shrink();
        final activeIndex = activeIndexBuilder().clamp(0, episodes.length - 1);

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Row(
                  children: [
                    Text(
                      '选择${isMusic ? '曲目' : '分集'}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '共 ${episodes.length} ${isMusic ? '首' : '集'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: cs.outlineVariant.withValues(alpha: 0.35),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  itemCount: episodes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 2),
                  itemBuilder: (context, i) {
                    final selected = i == activeIndex;
                    final ep = episodes[i];
                    final durationLabel = _formatDuration(ep.durationMs);

                    return Material(
                      color: selected
                          ? cs.primary.withValues(alpha: 0.10)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          onSelect(i);
                          Navigator.pop(context);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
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
                                    color: selected ? cs.primary : cs.onSurface,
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
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
