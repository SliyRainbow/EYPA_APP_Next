import 'package:flutter/material.dart';
import '../../domain/models/danmaku_settings.dart';
import '../../domain/models/resource.dart';

/// Formats a danmaku timestamp in seconds as `MM:SS` or `HH:MM:SS`.
String formatDanmakuTimestamp(double timeSeconds) {
  final totalSeconds = (!timeSeconds.isFinite || timeSeconds <= 0)
      ? 0
      : timeSeconds.floor();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final hh = hours.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
  return '$mm:$ss';
}

/// Clamps a danmaku seek target between [Duration.zero] and [duration] when
/// [duration] is positive.
Duration clampDanmakuSeekPosition(Duration target, Duration duration) {
  if (target < Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target > duration) return duration;
  return target;
}

Duration _danmakuSeekDuration(double timeSeconds) {
  if (!timeSeconds.isFinite || timeSeconds <= 0) return Duration.zero;
  return Duration(milliseconds: (timeSeconds * 1000).round());
}

Future<void> showDanmakuListSheet(
  BuildContext context, {
  required Listenable listenable,
  required List<VideoDanmakuItem> Function() itemsBuilder,
  required DanmakuSettings Function() settingsBuilder,
  required ValueChanged<Duration> onSeek,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _DanmakuListSheet(
      listenable: listenable,
      itemsBuilder: itemsBuilder,
      settingsBuilder: settingsBuilder,
      onSeek: onSeek,
    ),
  );
}

class _DanmakuListSheet extends StatefulWidget {
  const _DanmakuListSheet({
    required this.listenable,
    required this.itemsBuilder,
    required this.settingsBuilder,
    required this.onSeek,
  });

  final Listenable listenable;
  final List<VideoDanmakuItem> Function() itemsBuilder;
  final DanmakuSettings Function() settingsBuilder;
  final ValueChanged<Duration> onSeek;

  @override
  State<_DanmakuListSheet> createState() => _DanmakuListSheetState();
}

class _DanmakuListSheetState extends State<_DanmakuListSheet> {
  List<VideoDanmakuItem>? _lastRawItems;
  DanmakuSettings? _lastSettings;
  List<VideoDanmakuItem> _visibleItems = const [];

  List<VideoDanmakuItem> _visibleItemsFor(
    List<VideoDanmakuItem> rawItems,
    DanmakuSettings settings,
  ) {
    if (identical(rawItems, _lastRawItems) && settings == _lastSettings) {
      return _visibleItems;
    }
    final filter = settings.compileFilter();
    _lastRawItems = rawItems;
    _lastSettings = settings;
    _visibleItems = rawItems
        .where(filter.shouldDisplay)
        .toList(growable: false);
    return _visibleItems;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return ListenableBuilder(
      listenable: widget.listenable,
      builder: (context, _) {
        final rawItems = widget.itemsBuilder();
        final settings = widget.settingsBuilder();
        final visibleItems = _visibleItemsFor(rawItems, settings);
        final hiddenCount = rawItems.length - visibleItems.length;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Row(
                  children: [
                    Text(
                      '弹幕列表',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '共 ${visibleItems.length} 条',
                      key: const ValueKey('danmaku-list-count'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    if (hiddenCount > 0)
                      Text(
                        '已屏蔽 $hiddenCount 条',
                        key: const ValueKey('danmaku-list-hidden-count'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.4),
              ),
              if (visibleItems.isEmpty)
                Padding(
                  key: const ValueKey('danmaku-list-empty'),
                  padding: const EdgeInsets.fromLTRB(24, 36, 24, 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        rawItems.isEmpty
                            ? Icons.chat_bubble_outline_rounded
                            : Icons.filter_alt_off_outlined,
                        size: 36,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.65),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        rawItems.isEmpty ? '当前暂无弹幕' : '当前弹幕已被屏蔽规则过滤',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        rawItems.isEmpty ? '发一条弹幕见证当下吧' : '可在弹幕设置中调整屏蔽规则',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    key: const ValueKey('danmaku-list-view'),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: visibleItems.length,
                    itemBuilder: (context, index) {
                      final item = visibleItems[index];
                      return InkWell(
                        key: ValueKey('danmaku-list-item-$index'),
                        onTap: () {
                          widget.onSeek(_danmakuSeekDuration(item.timeSeconds));
                          Navigator.of(context).pop();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 56),
                                child: Text(
                                  formatDanmakuTimestamp(item.timeSeconds),
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  item.text,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            ],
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
