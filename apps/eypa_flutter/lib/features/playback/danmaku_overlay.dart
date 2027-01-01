import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/utils/color_utils.dart';
import '../../domain/models/danmaku_settings.dart';
import '../../domain/models/list_equality.dart';
import '../../domain/models/resource.dart';
import '../../platform/playback/playback_adapter.dart';

/// Position-driven video danmaku overlay with zero background timers so paused
/// playback and widget tests settle deterministically.
class DanmakuOverlay extends StatefulWidget {
  const DanmakuOverlay({
    super.key,
    required this.player,
    required this.items,
    this.settings = const DanmakuSettings.defaults(),
  });

  final PlaybackAdapter player;
  final List<VideoDanmakuItem> items;
  final DanmakuSettings settings;

  @override
  State<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _DanmakuOverlayState extends State<DanmakuOverlay> {
  late DanmakuFilter _filter;
  List<VideoDanmakuItem> _filteredItems = const [];
  List<Color> _filteredBaseColors = const [];
  List<Shadow> _shadows = const [];

  @override
  void initState() {
    super.initState();
    _rebuildShadows();
    _rebuildFilterCache();
  }

  static bool _filterConfigChanged(DanmakuSettings a, DanmakuSettings b) {
    if (identical(a, b)) return false;
    return a.allowScroll != b.allowScroll ||
        a.allowTop != b.allowTop ||
        a.allowBottom != b.allowBottom ||
        !listEquals(a.blockedKeywords, b.blockedKeywords) ||
        !listEquals(a.blockedRegexes, b.blockedRegexes);
  }

  @override
  void didUpdateWidget(covariant DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settings.opacity != oldWidget.settings.opacity) {
      _rebuildShadows();
    }
    if (!identical(widget.items, oldWidget.items) ||
        _filterConfigChanged(widget.settings, oldWidget.settings)) {
      _rebuildFilterCache();
    }
  }

  void _rebuildShadows() {
    final alpha = widget.settings.opacity;
    final shadowColor = Colors.black.withValues(alpha: 0.87 * alpha);
    _shadows = [
      Shadow(color: shadowColor, blurRadius: 3, offset: const Offset(0.8, 0.8)),
      Shadow(
        color: shadowColor,
        blurRadius: 2,
        offset: const Offset(-0.6, -0.6),
      ),
    ];
  }

  void _rebuildFilterCache() {
    _filter = widget.settings.compileFilter();
    if (widget.items.isEmpty) {
      _filteredItems = const [];
      _filteredBaseColors = const [];
      return;
    }

    final filteredItems = <VideoDanmakuItem>[];
    final filteredBaseColors = <Color>[];
    for (final item in widget.items) {
      if (!_filter.shouldDisplay(item)) continue;
      filteredItems.add(item);
      filteredBaseColors.add(parseHexColor(item.colorHex));
    }
    _filteredItems = List<VideoDanmakuItem>.unmodifiable(filteredItems);
    _filteredBaseColors = List<Color>.unmodifiable(filteredBaseColors);
  }

  @override
  Widget build(BuildContext context) {
    if (_filteredItems.isEmpty) return const SizedBox.shrink();
    final settings = widget.settings;
    final scrollDurationSec = settings.scrollDurationSec;
    const pinnedDurationSec = DanmakuSettings.pinnedDurationSec;
    final maxWindowSec = math.max(scrollDurationSec, pinnedDurationSec);
    final lineHeight = settings.fontSize * 1.65;

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          if (width <= 0 || height <= 0) return const SizedBox.shrink();
          final usableHeight = math.max(
            lineHeight,
            (height - 10.0) * settings.displayArea,
          );
          final laneCount = math.max(1, (usableHeight / lineHeight).floor());
          final maxPinnedSlots = math.min(3, laneCount);

          return ListenableBuilder(
            listenable: widget.player,
            builder: (context, _) {
              final nowSec = widget.player.position.inMilliseconds / 1000.0;
              final children = <Widget>[];
              var scrollIndex = 0;
              var topSlot = 0;
              var bottomSlot = 0;

              var start = 0, end = _filteredItems.length;
              final oldest = nowSec - maxWindowSec;
              while (start < end) {
                final mid = (start + end) >>> 1;
                if (_filteredItems[mid].timeSeconds < oldest) {
                  start = mid + 1;
                } else {
                  end = mid;
                }
              }
              for (var i = start; i < _filteredItems.length; i++) {
                final item = _filteredItems[i];
                final elapsed = nowSec - item.timeSeconds;
                if (elapsed < 0) {
                  if (item.timeSeconds > nowSec + 1.0) break;
                  continue;
                }
                if (item.mode == 1 || item.mode == 2) {
                  if (elapsed > pinnedDurationSec) continue;
                  final slot = item.mode == 1 ? topSlot++ : bottomSlot++;
                  if (slot >= maxPinnedSlots) continue;
                  final offsetY = 10.0 + slot * lineHeight;
                  children.add(
                    Positioned(
                      key: ValueKey(i),
                      left: 16,
                      right: 16,
                      top: item.mode == 1 ? offsetY : null,
                      bottom: item.mode == 2 ? offsetY + 28 : null,
                      child: Center(
                        child: _danmakuText(item, _filteredBaseColors[i]),
                      ),
                    ),
                  );
                } else {
                  if (elapsed > scrollDurationSec) continue;
                  final progress = (elapsed / scrollDurationSec).clamp(
                    0.0,
                    1.0,
                  );
                  final lane = (i + scrollIndex++) % laneCount;
                  final estTextWidth =
                      item.text.length * settings.fontSize + 24.0;
                  final x = width - (width + estTextWidth) * progress;
                  final y = 10.0 + lane * lineHeight;
                  if (lane > 0 &&
                      y + lineHeight > math.min(height, usableHeight + 10.0)) {
                    continue;
                  }
                  children.add(
                    Positioned(
                      key: ValueKey(i),
                      left: x,
                      top: y,
                      child: _danmakuText(item, _filteredBaseColors[i]),
                    ),
                  );
                }
                if (children.length >= 24) break;
              }

              if (children.isEmpty) return const SizedBox.shrink();
              return RepaintBoundary(
                child: ClipRect(child: Stack(children: children)),
              );
            },
          );
        },
      ),
    );
  }

  Widget _danmakuText(VideoDanmakuItem item, Color baseColor) {
    final settings = widget.settings;
    return Text(
      item.text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: TextStyle(
        fontSize: settings.fontSize,
        fontWeight: FontWeight.w600,
        color: baseColor.withValues(alpha: settings.opacity),
        shadows: _shadows,
      ),
    );
  }
}

Future<void> showDanmakuComposerSheet(
  BuildContext context, {
  required double currentSeconds,
  required Future<bool> Function(VideoDanmakuItem item) onSend,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) =>
        _DanmakuComposerSheet(currentSeconds: currentSeconds, onSend: onSend),
  );
}

class _DanmakuComposerSheet extends StatefulWidget {
  const _DanmakuComposerSheet({
    required this.currentSeconds,
    required this.onSend,
  });

  final double currentSeconds;
  final Future<bool> Function(VideoDanmakuItem item) onSend;

  @override
  State<_DanmakuComposerSheet> createState() => _DanmakuComposerSheetState();
}

class _DanmakuComposerSheetState extends State<_DanmakuComposerSheet> {
  static const _colors = [
    ('#FFFFFF', Color(0xFFFFFFFF), '白色'),
    ('#FFD54F', Color(0xFFFFD54F), '暖金'),
    ('#FF8A80', Color(0xFFFF8A80), '珊瑚'),
    ('#80D8FF', Color(0xFF80D8FF), '天蓝'),
    ('#B9F6CA', Color(0xFFB9F6CA), '薄荷'),
    ('#EA80FC', Color(0xFFEA80FC), '暮紫'),
  ];

  final _controller = TextEditingController();
  String _selectedHex = '#FFFFFF';
  int _mode = 0;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await widget.onSend(
        VideoDanmakuItem(
          text: text,
          timeSeconds: widget.currentSeconds,
          colorHex: _selectedHex,
          mode: _mode,
        ),
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        _sending = false;
        _error = '弹幕发送失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopScope(
      canPop: !_sending,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('发送弹幕', style: theme.textTheme.titleMedium),
                ),
                SegmentedButton<int>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(value: 0, label: Text('滚动')),
                    ButtonSegment(value: 1, label: Text('顶部')),
                    ButtonSegment(value: 2, label: Text('底部')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: _sending
                      ? null
                      : (s) => setState(() => _mode = s.first),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final entry in _colors)
                  Semantics(
                    label: '弹幕颜色 ${entry.$3}',
                    selected: _selectedHex == entry.$1,
                    button: true,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _sending
                          ? null
                          : () => setState(() => _selectedHex = entry.$1),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: entry.$2,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _selectedHex == entry.$1
                                ? scheme.primary
                                : scheme.outlineVariant,
                            width: _selectedHex == entry.$1 ? 2.5 : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('danmaku-input'),
                    controller: _controller,
                    autofocus: true,
                    enabled: !_sending,
                    maxLength: 100,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      isDense: true,
                      counterText: '',
                      hintText: '发个友善的弹幕见证当下…',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _sending ? null : _submit,
                  child: _sending
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('发送'),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}
