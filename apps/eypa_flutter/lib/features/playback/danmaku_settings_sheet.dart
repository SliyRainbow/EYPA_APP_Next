import 'package:flutter/material.dart';
import '../../domain/models/danmaku_settings.dart';

Future<void> showDanmakuSettingsSheet(
  BuildContext context, {
  required Listenable listenable,
  required DanmakuSettings Function() settingsBuilder,
  required ValueChanged<DanmakuSettings> onChanged,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _DanmakuSettingsSheet(
      listenable: listenable,
      settingsBuilder: settingsBuilder,
      onChanged: onChanged,
    ),
  );
}

class _DanmakuSettingsSheet extends StatefulWidget {
  const _DanmakuSettingsSheet({
    required this.listenable,
    required this.settingsBuilder,
    required this.onChanged,
  });

  final Listenable listenable;
  final DanmakuSettings Function() settingsBuilder;
  final ValueChanged<DanmakuSettings> onChanged;

  @override
  State<_DanmakuSettingsSheet> createState() => _DanmakuSettingsSheetState();
}

class _DanmakuSettingsSheetState extends State<_DanmakuSettingsSheet> {
  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const List<(double, String)> _areaOptions = [
    (0.25, '1/4屏'),
    (0.5, '半屏'),
    (0.75, '3/4屏'),
    (1.0, '全屏'),
  ];

  final _keywordController = TextEditingController();
  final _regexController = TextEditingController();
  String? _keywordError;
  String? _regexError;

  @override
  void dispose() {
    _keywordController.dispose();
    _regexController.dispose();
    super.dispose();
  }

  void _addKeyword(DanmakuSettings settings) {
    final trimmed = _keywordController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _keywordError = '请输入屏蔽关键词');
      return;
    }
    if (trimmed.length > DanmakuSettings.maxKeywordLength) {
      setState(
        () => _keywordError = '关键词不能超过 ${DanmakuSettings.maxKeywordLength} 个字符',
      );
      return;
    }
    if (settings.blockedKeywords.length >= DanmakuSettings.maxKeywords) {
      setState(
        () => _keywordError = '最多添加 ${DanmakuSettings.maxKeywords} 个关键词',
      );
      return;
    }
    setState(() => _keywordError = null);
    _keywordController.clear();
    widget.onChanged(
      settings.copyWith(
        blockedKeywords: [...settings.blockedKeywords, trimmed],
      ),
    );
  }

  void _addRegex(DanmakuSettings settings) {
    final trimmed = _regexController.text.trim();
    final validation = DanmakuSettings.validateRegex(trimmed);
    if (validation != null) {
      setState(() => _regexError = validation);
      return;
    }
    if (settings.blockedRegexes.length >= DanmakuSettings.maxRegexes) {
      setState(() => _regexError = '最多添加 ${DanmakuSettings.maxRegexes} 条正则');
      return;
    }
    setState(() => _regexError = null);
    _regexController.clear();
    widget.onChanged(
      settings.copyWith(blockedRegexes: [...settings.blockedRegexes, trimmed]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    return ListenableBuilder(
      listenable: widget.listenable,
      builder: (context, _) {
        final settings = widget.settingsBuilder();
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.viewInsetsOf(context).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '弹幕设置',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey('danmaku-settings-reset'),
                      onPressed: () {
                        setState(() {
                          _keywordError = null;
                          _regexError = null;
                        });
                        widget.onChanged(const DanmakuSettings.defaults());
                      },
                      child: const Text('恢复默认'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _sectionTitle(theme, '显示设置'),
                const SizedBox(height: 8),
                _sliderRow(
                  label: '不透明度',
                  valueLabel: '${(settings.opacity * 100).round()}%',
                  sliderKey: const ValueKey('danmaku-opacity-slider'),
                  value: settings.opacity,
                  min: DanmakuSettings.minOpacity,
                  max: DanmakuSettings.maxOpacity,
                  divisions: 16,
                  onChanged: (v) =>
                      widget.onChanged(settings.copyWith(opacity: v)),
                ),
                _sliderRow(
                  label: '字体大小',
                  valueLabel: '${settings.fontSize.toStringAsFixed(1)}px',
                  sliderKey: const ValueKey('danmaku-fontsize-slider'),
                  value: settings.fontSize,
                  min: DanmakuSettings.minFontSize,
                  max: DanmakuSettings.maxFontSize,
                  divisions: 28,
                  onChanged: (v) =>
                      widget.onChanged(settings.copyWith(fontSize: v)),
                ),
                const SizedBox(height: 6),
                Text('滚动速度', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final speed in _speedOptions)
                      ChoiceChip(
                        label: Text('${speed}x'),
                        selected: (settings.speed - speed).abs() < 0.02,
                        onSelected: (_) =>
                            widget.onChanged(settings.copyWith(speed: speed)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('显示区域', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final option in _areaOptions)
                      ChoiceChip(
                        label: Text(option.$2),
                        selected:
                            (settings.displayArea - option.$1).abs() < 0.02,
                        onSelected: (_) => widget.onChanged(
                          settings.copyWith(displayArea: option.$1),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(
                  height: 1,
                  color: cs.outlineVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 14),
                _sectionTitle(theme, '屏蔽类型'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      key: const ValueKey('danmaku-mode-scroll'),
                      label: const Text('滚动弹幕'),
                      selected: settings.allowScroll,
                      onSelected: (v) =>
                          widget.onChanged(settings.copyWith(allowScroll: v)),
                    ),
                    FilterChip(
                      key: const ValueKey('danmaku-mode-top'),
                      label: const Text('顶部弹幕'),
                      selected: settings.allowTop,
                      onSelected: (v) =>
                          widget.onChanged(settings.copyWith(allowTop: v)),
                    ),
                    FilterChip(
                      key: const ValueKey('danmaku-mode-bottom'),
                      label: const Text('底部弹幕'),
                      selected: settings.allowBottom,
                      onSelected: (v) =>
                          widget.onChanged(settings.copyWith(allowBottom: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _sectionTitle(theme, '屏蔽关键词'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('danmaku-keyword-input'),
                        controller: _keywordController,
                        maxLength: DanmakuSettings.maxKeywordLength,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addKeyword(settings),
                        decoration: const InputDecoration(
                          isDense: true,
                          counterText: '',
                          hintText: '输入要屏蔽的关键词',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      key: const ValueKey('danmaku-keyword-add'),
                      onPressed: () => _addKeyword(settings),
                      child: const Text('添加'),
                    ),
                  ],
                ),
                if (_keywordError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _keywordError!,
                      style: TextStyle(fontSize: 12, color: cs.error),
                    ),
                  ),
                if (settings.blockedKeywords.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final kw in settings.blockedKeywords)
                        InputChip(
                          label: Text(kw),
                          onDeleted: () => widget.onChanged(
                            settings.copyWith(
                              blockedKeywords: settings.blockedKeywords.where(
                                (item) => item != kw,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                _sectionTitle(theme, '屏蔽正则'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('danmaku-regex-input'),
                        controller: _regexController,
                        maxLength: DanmakuSettings.maxRegexLength,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addRegex(settings),
                        decoration: const InputDecoration(
                          isDense: true,
                          counterText: '',
                          hintText: '输入正则表达式（最多 64 字符）',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      key: const ValueKey('danmaku-regex-add'),
                      onPressed: () => _addRegex(settings),
                      child: const Text('添加'),
                    ),
                  ],
                ),
                if (_regexError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _regexError!,
                      style: TextStyle(fontSize: 12, color: cs.error),
                    ),
                  ),
                if (settings.blockedRegexes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final rx in settings.blockedRegexes)
                        InputChip(
                          label: Text('/$rx/'),
                          onDeleted: () => widget.onChanged(
                            settings.copyWith(
                              blockedRegexes: settings.blockedRegexes.where(
                                (item) => item != rx,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionTitle(ThemeData theme, String title) => Text(
    title,
    style: theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.primary,
    ),
  );

  Widget _sliderRow({
    required String label,
    required String valueLabel,
    required Key sliderKey,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) => Row(
    children: [
      SizedBox(width: 64, child: Text(label)),
      Expanded(
        child: Slider(
          key: sliderKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 52,
        child: Text(
          valueLabel,
          textAlign: TextAlign.end,
          style: const TextStyle(
            fontSize: 12,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
}
