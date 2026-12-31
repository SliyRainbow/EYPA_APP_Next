import 'dart:math' as math;
import 'package:flutter/material.dart';

enum DanmakuControlTone { surface, overlay }

/// Unified stadium capsule combining the danmaku toggle button and compose
/// trigger. Toggling danmaku off smoothly collapses the compose input into the
/// anchored toggle button.
class DanmakuControlPill extends StatefulWidget {
  const DanmakuControlPill({
    super.key,
    required this.enabled,
    this.onToggle,
    this.onCompose,
    this.onOpenList,
    this.onSettings,
    this.placeholder = '点我发弹幕',
    this.toggleLeading = false,
    this.tone = DanmakuControlTone.surface,
    this.composeMinWidth = 108,
    this.composeMaxWidth = 160,
    this.composeKey,
    this.toggleKey,
    this.listKey,
    this.settingsKey,
  });

  final bool enabled;
  final VoidCallback? onToggle;
  final VoidCallback? onCompose;
  final VoidCallback? onOpenList;
  final VoidCallback? onSettings;
  final String placeholder;

  /// When `true` (e.g. left-aligned fullscreen bar), the toggle sits on the
  /// left and the compose area expands/collapses to its right. When `false`
  /// (e.g. right-aligned inline TabBar), the toggle sits on the right and the
  /// compose area expands/collapses to its left.
  final bool toggleLeading;
  final DanmakuControlTone tone;
  final double composeMinWidth;
  final double composeMaxWidth;
  final Key? composeKey;
  final Key? toggleKey;
  final Key? listKey;
  final Key? settingsKey;

  @override
  State<DanmakuControlPill> createState() => _DanmakuControlPillState();
}

class _DanmakuControlPillState extends State<DanmakuControlPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.enabled ? 1.0 : 0.0,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 220),
  );

  late final Animation<double> _widthFactor = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.2, 1.0, curve: Curves.easeOut),
    reverseCurve: const Interval(0.25, 1.0, curve: Curves.easeIn),
  );

  @override
  void didUpdateWidget(covariant DanmakuControlPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      if (widget.enabled) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOverlay = widget.tone == DanmakuControlTone.overlay;
    final cs = Theme.of(context).colorScheme;
    final height = isOverlay ? 34.0 : 32.0;
    final baseToggleWidth = isOverlay ? 40.0 : 38.0;

    final bgColor = isOverlay
        ? Colors.white.withValues(alpha: widget.enabled ? 0.16 : 0.11)
        : (widget.enabled ? cs.surfaceContainerHigh : cs.surfaceContainer);
    final borderColor = isOverlay
        ? Colors.white.withValues(alpha: widget.enabled ? 0.16 : 0.10)
        : cs.outlineVariant.withValues(alpha: widget.enabled ? 0.45 : 0.30);
    final dividerColor = isOverlay
        ? Colors.white.withValues(alpha: 0.22)
        : cs.outlineVariant.withValues(alpha: 0.55);
    final textColor = isOverlay
        ? Colors.white.withValues(alpha: 0.80)
        : cs.onSurfaceVariant;
    final activeIconColor = isOverlay ? const Color(0xFFD0BCFF) : cs.primary;
    final inactiveIconColor = isOverlay ? Colors.white70 : cs.onSurfaceVariant;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasToggle = widget.onToggle != null;
        final hasSettings = widget.onSettings != null;
        final hasList = widget.onOpenList != null;
        final toggleWidth = hasToggle
            ? (constraints.maxWidth.isFinite
                  ? math.min(baseToggleWidth, constraints.maxWidth)
                  : baseToggleWidth)
            : 0.0;
        const baseSettingsWidth = 32.0;
        const baseListWidth = 32.0;
        final remainingAfterToggle = constraints.maxWidth.isFinite
            ? math.max(0.0, constraints.maxWidth - toggleWidth - 2.0)
            : double.infinity;
        final canFitSettings =
            hasSettings && remainingAfterToggle >= (baseSettingsWidth + 1.0);
        final remainingAfterSettings = canFitSettings
            ? remainingAfterToggle - (baseSettingsWidth + 1.0)
            : remainingAfterToggle;
        final canFitList =
            hasList && remainingAfterSettings >= (baseListWidth + 1.0);
        final remainingAfterList = canFitList
            ? remainingAfterSettings - (baseListWidth + 1.0)
            : remainingAfterSettings;
        final boundedMax = remainingAfterList.isFinite
            ? remainingAfterList.clamp(0.0, widget.composeMaxWidth)
            : widget.composeMaxWidth;
        final maxBoxWidth = math.max(0.0, boundedMax - 1);
        final minBoxWidth = math.min(widget.composeMinWidth, maxBoxWidth);

        final toggleSegment = hasToggle && toggleWidth > 0
            ? Tooltip(
                message: widget.enabled ? '关闭弹幕' : '开启弹幕',
                child: InkWell(
                  key: widget.toggleKey,
                  onTap: widget.onToggle,
                  child: SizedBox(
                    width: toggleWidth,
                    height: height,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        transitionBuilder: (child, anim) => ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.86,
                            end: 1.0,
                          ).animate(anim),
                          child: FadeTransition(opacity: anim, child: child),
                        ),
                        child: Icon(
                          widget.enabled
                              ? Icons.subtitles_rounded
                              : Icons.subtitles_off_outlined,
                          key: ValueKey<bool>(widget.enabled),
                          size: isOverlay ? 19 : 18.5,
                          color: widget.enabled
                              ? activeIconColor
                              : inactiveIconColor,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : const SizedBox.shrink();

        final settingsButton = canFitSettings
            ? Tooltip(
                message: '弹幕设置',
                child: InkWell(
                  key: widget.settingsKey,
                  onTap: widget.onSettings,
                  child: SizedBox(
                    width: baseSettingsWidth,
                    height: height,
                    child: Center(
                      child: Icon(
                        Icons.tune_rounded,
                        size: isOverlay ? 16.5 : 16,
                        color: textColor,
                      ),
                    ),
                  ),
                ),
              )
            : null;

        final listButton = canFitList
            ? Tooltip(
                message: '弹幕列表',
                child: InkWell(
                  key: widget.listKey,
                  onTap: widget.onOpenList,
                  child: SizedBox(
                    width: baseListWidth,
                    height: height,
                    child: Center(
                      child: Icon(
                        Icons.format_list_bulleted_rounded,
                        size: isOverlay ? 16.5 : 16,
                        color: textColor,
                      ),
                    ),
                  ),
                ),
              )
            : null;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: height,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Material(
              type: MaterialType.transparency,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final factor = _widthFactor.value;
                  final showCompose =
                      widget.onCompose != null &&
                      maxBoxWidth >= 44 &&
                      factor > 0.001;
                  final showSettings = settingsButton != null && factor > 0.001;
                  final showList = listButton != null && factor > 0.001;
                  final showCollapsible =
                      showCompose || showSettings || showList;

                  final composeBox = showCompose
                      ? ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: minBoxWidth,
                            maxWidth: maxBoxWidth,
                          ),
                          child: InkWell(
                            key: widget.composeKey,
                            onTap: widget.onCompose,
                            child: Container(
                              height: height,
                              alignment: Alignment.centerLeft,
                              padding: EdgeInsets.fromLTRB(
                                widget.toggleLeading ? 11 : 12,
                                0,
                                widget.toggleLeading ? 13 : 10,
                                0,
                              ),
                              child: Text(
                                widget.placeholder,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.1,
                                  color: textColor,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        )
                      : null;

                  final divider = Container(
                    width: 1,
                    height: 14,
                    color: dividerColor,
                  );

                  final orderedItems = widget.toggleLeading
                      ? <Widget>[
                          if (showSettings) settingsButton,
                          if (showList) listButton,
                          ?composeBox,
                        ]
                      : <Widget>[
                          ?composeBox,
                          if (showList) listButton,
                          if (showSettings) settingsButton,
                        ];

                  final collapsibleChildren = <Widget>[
                    if (widget.toggleLeading && hasToggle) divider,
                    for (var i = 0; i < orderedItems.length; i++) ...[
                      if (i > 0) divider,
                      orderedItems[i],
                    ],
                    if (!widget.toggleLeading && hasToggle) divider,
                  ];

                  final collapsibleSegment = showCollapsible
                      ? IgnorePointer(
                          ignoring: !widget.enabled,
                          child: ClipRect(
                            child: Align(
                              alignment: widget.toggleLeading
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              widthFactor: factor,
                              child: Opacity(
                                opacity: _opacity.value,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: collapsibleChildren,
                                ),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink();

                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: widget.toggleLeading
                        ? [toggleSegment, collapsibleSegment]
                        : [collapsibleSegment, toggleSegment],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
