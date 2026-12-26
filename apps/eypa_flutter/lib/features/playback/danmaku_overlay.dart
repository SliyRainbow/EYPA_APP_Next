import 'package:flutter/material.dart';
import '../../domain/models/resource.dart';
import '../../platform/playback/playback_adapter.dart';

/// Position-driven video danmaku overlay with zero background timers so paused
/// playback and widget tests settle deterministically.
class DanmakuOverlay extends StatelessWidget {
  const DanmakuOverlay({super.key, required this.player, required this.items});

  final PlaybackAdapter player;
  final List<VideoDanmakuItem> items;

  static const double _scrollDurationSec = 6.5;
  static const double _pinnedDurationSec = 4.0;
  static const int _laneCount = 4;

  static Color _parseHexColor(String raw) {
    final cleaned = raw.replaceFirst('#', '').trim();
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    }
    return Colors.white;
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          if (width <= 0 || height <= 0) return const SizedBox.shrink();
          return ListenableBuilder(
            listenable: player,
            builder: (context, _) {
              final nowSec = player.position.inMilliseconds / 1000.0;
              final children = <Widget>[];
              var scrollIndex = 0;
              var topSlot = 0;
              var bottomSlot = 0;

              var start = 0, end = items.length;
              final oldest =
                  nowSec -
                  (_scrollDurationSec > _pinnedDurationSec
                      ? _scrollDurationSec
                      : _pinnedDurationSec);
              while (start < end) {
                final mid = (start + end) >>> 1;
                if (items[mid].timeSeconds < oldest) {
                  start = mid + 1;
                } else {
                  end = mid;
                }
              }
              for (var i = start; i < items.length; i++) {
                final item = items[i];
                final elapsed = nowSec - item.timeSeconds;
                if (elapsed < 0) {
                  if (item.timeSeconds > nowSec + 1.0) break;
                  continue;
                }
                if (item.mode == 1 || item.mode == 2) {
                  if (elapsed > _pinnedDurationSec) continue;
                  final slot = item.mode == 1 ? topSlot++ : bottomSlot++;
                  if (slot >= 3) continue;
                  final offsetY = 10.0 + slot * 24.0;
                  children.add(
                    Positioned(
                      left: 16,
                      right: 16,
                      top: item.mode == 1 ? offsetY : null,
                      bottom: item.mode == 2 ? offsetY + 28 : null,
                      child: Center(child: _danmakuText(item)),
                    ),
                  );
                } else {
                  if (elapsed > _scrollDurationSec) continue;
                  final progress = (elapsed / _scrollDurationSec).clamp(
                    0.0,
                    1.0,
                  );
                  final lane = (i + scrollIndex++) % _laneCount;
                  final estTextWidth = item.text.length * 14.0 + 24.0;
                  final x = width - (width + estTextWidth) * progress;
                  final y = 10.0 + lane * 24.0;
                  if (y + 22 > height) continue;
                  children.add(
                    Positioned(left: x, top: y, child: _danmakuText(item)),
                  );
                }
                if (children.length >= 24) break;
              }

              if (children.isEmpty) return const SizedBox.shrink();
              return ClipRect(child: Stack(children: children));
            },
          );
        },
      ),
    );
  }

  Widget _danmakuText(VideoDanmakuItem item) => Text(
    item.text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.visible,
    style: TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: _parseHexColor(item.colorHex),
      shadows: const [
        Shadow(color: Colors.black87, blurRadius: 3, offset: Offset(0.8, 0.8)),
        Shadow(
          color: Colors.black87,
          blurRadius: 2,
          offset: Offset(-0.6, -0.6),
        ),
      ],
    ),
  );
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
    final ok = await widget.onSend(
      VideoDanmakuItem(
        text: text,
        timeSeconds: widget.currentSeconds,
        colorHex: _selectedHex,
        mode: _mode,
      ),
    );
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
    return Padding(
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
              Expanded(child: Text('发送弹幕', style: theme.textTheme.titleMedium)),
              SegmentedButton<int>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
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
    );
  }
}
