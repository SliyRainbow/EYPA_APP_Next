import 'package:flutter/material.dart';
import '../../app/app_settings.dart';
import '../../core/auth/session.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/brand_emblem_badge.dart';
import 'open_source_licenses_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    required this.changes,
    this.settings,
    this.session,
    this.onSecurity,
    this.onPrivacy,
    this.onModeration,
    this.onDocs,
    this.cacheBytes,
    this.onClearCache,
  });

  final ThemeMode Function() themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final Listenable changes;
  final AppSettings? settings;
  final Session? session;
  final VoidCallback? onSecurity;
  final VoidCallback? onPrivacy;
  final VoidCallback? onModeration;
  final VoidCallback? onDocs;
  final int Function()? cacheBytes;
  final VoidCallback? onClearCache;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _confirmLogout(
    BuildContext context,
    Session activeSession,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定要退出当前登录的账号吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('退出登录'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await activeSession.logout();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已退出当前账号')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本机登录凭据清理失败，请重试')));
      }
    }
  }

  void _handleClearCache(BuildContext context) {
    final clear = widget.onClearCache;
    if (clear == null) return;
    clear();
    setState(() {});
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已清理图片与列表缓存')));
  }

  static String _formatCacheSize(int bytes) {
    if (bytes <= 0) return '当前无图片缓存占用';
    if (bytes < 1024 * 1024) {
      return '已缓存 ${(bytes / 1024).toStringAsFixed(0)} KB · 点击释放';
    }
    return '已缓存 ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB · 点击释放';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appSettings = widget.settings;
    final activeSession = widget.session;
    final listenable = activeSession == null
        ? widget.changes
        : Listenable.merge([widget.changes, activeSession]);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sidePad = constraints.maxWidth > 640 ? 20.0 : 10.0;
              final largeText =
                  MediaQuery.textScalerOf(context).scale(14) > 19.0;
              return ListenableBuilder(
                listenable: listenable,
                builder: (context, _) {
                  final isLoggedIn =
                      activeSession != null && activeSession.isLoggedIn;
                  final accountRows = <Widget>[
                    if (widget.onClearCache != null)
                      _SettingsActionRow(
                        key: const ValueKey('settings-clear-cache-tile'),
                        icon: Icons.cleaning_services_outlined,
                        title: '清理图片与列表缓存',
                        subtitle: _formatCacheSize(
                          widget.cacheBytes?.call() ?? 0,
                        ),
                        onTap: () => _handleClearCache(context),
                      ),
                    if (widget.onSecurity != null && isLoggedIn)
                      _SettingsActionRow(
                        key: const ValueKey('settings-security-tile'),
                        icon: Icons.verified_user_outlined,
                        title: '账号安全',
                        subtitle: '查看活跃登录设备并远程下线其他会话',
                        onTap: widget.onSecurity!,
                      ),
                    if (widget.onPrivacy != null && isLoggedIn)
                      _SettingsActionRow(
                        key: const ValueKey('settings-privacy-tile'),
                        icon: Icons.shield_outlined,
                        title: '隐私与黑名单',
                        subtitle: '管理私信接收权限、主页可见度与屏蔽名单',
                        onTap: widget.onPrivacy!,
                      ),
                    if (widget.onModeration != null && isLoggedIn)
                      _SettingsActionRow(
                        key: const ValueKey('settings-moderation-tile'),
                        icon: Icons.gavel_outlined,
                        title: '举报与处罚记录',
                        subtitle: '查看举报处理进度、处罚记录与在线申诉',
                        onTap: widget.onModeration!,
                      ),
                    if (widget.onDocs != null)
                      _SettingsActionRow(
                        key: const ValueKey('settings-docs-tile'),
                        icon: Icons.menu_book_outlined,
                        title: '站点文档与规则',
                        subtitle: '查看社区创作规范、使用帮助与服务说明',
                        onTap: widget.onDocs!,
                      ),
                  ];

                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(sidePad, 6, sidePad, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHeader(scheme, '外观与主题'),
                        _buildCard(
                          scheme,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: _ThemePreviewSelector(
                              selectedMode: widget.themeMode(),
                              onChanged: widget.onThemeChanged,
                              largeText: largeText,
                            ),
                          ),
                        ),
                        if (appSettings != null) ...[
                          const SizedBox(height: 16),
                          _sectionHeader(scheme, '播放与互动'),
                          _buildCard(
                            scheme,
                            child: Column(
                              children: [
                                _SettingsSwitchRow(
                                  key: const ValueKey(
                                    'settings-danmaku-switch',
                                  ),
                                  icon: Icons.subtitles_outlined,
                                  title: '默认开启视频弹幕',
                                  subtitle: '进入视频详情页时自动加载并显示实时弹幕',
                                  value: appSettings.defaultDanmakuEnabled,
                                  onChanged:
                                      appSettings.setDefaultDanmakuEnabled,
                                ),
                                _indentedDivider(scheme),
                                _SettingsSwitchRow(
                                  key: const ValueKey(
                                    'settings-autoplay-switch',
                                  ),
                                  icon: Icons.play_circle_outline_rounded,
                                  title: '视频自动开播',
                                  subtitle: '打开视频作品后无需手动点击立即开始播放',
                                  value: appSettings.autoPlayVideo,
                                  onChanged: appSettings.setAutoPlayVideo,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          _sectionHeader(scheme, '文学阅读排版'),
                          _buildCard(
                            scheme,
                            child: Padding(
                              padding: const EdgeInsets.all(15),
                              child: _ReaderTypographyPanel(
                                settings: appSettings,
                                largeText: largeText,
                              ),
                            ),
                          ),
                        ],
                        if (accountRows.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _sectionHeader(scheme, '存储与服务'),
                          _buildCard(
                            scheme,
                            child: Column(
                              children: [
                                for (
                                  var i = 0;
                                  i < accountRows.length;
                                  i++
                                ) ...[
                                  if (i > 0) _indentedDivider(scheme),
                                  accountRows[i],
                                ],
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        _sectionHeader(scheme, '关于应用'),
                        _buildCard(
                          scheme,
                          child: Column(
                            children: [
                              InkWell(
                                key: const ValueKey('settings-about-tile'),
                                onTap: () => Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const OpenSourceLicensesScreen(),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 15,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      const BrandEmblemBadge(
                                        size: 46,
                                        radius: 13,
                                      ),
                                      const SizedBox(width: 13),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  'EYPA APP',
                                                  style: theme
                                                      .textTheme
                                                      .titleMedium
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                ),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 7.5,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        scheme.primaryContainer,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    'Version 0.6.1012A',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: scheme
                                                          .onPrimaryContainer,
                                                      fontFeatures: const [
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '马国记忆跨平台客户端 · 查看开源许可',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 20,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activeSession != null &&
                            activeSession.isLoggedIn) ...[
                          const SizedBox(height: 16),
                          _buildCard(
                            scheme,
                            child: InkWell(
                              key: const ValueKey('settings-logout-tile'),
                              onTap: () =>
                                  _confirmLogout(context, activeSession),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 13,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: scheme.errorContainer.withValues(
                                          alpha: 0.72,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        Icons.logout_rounded,
                                        size: 19,
                                        color: scheme.onErrorContainer,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        '退出当前账号',
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          color: scheme.error,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: scheme.error.withValues(
                                        alpha: 0.75,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(ColorScheme scheme, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: scheme.primary,
        letterSpacing: 0.2,
      ),
    ),
  );

  Widget _indentedDivider(ColorScheme scheme) => Divider(
    height: 1,
    indent: 63,
    endIndent: 15,
    color: scheme.outlineVariant.withValues(alpha: 0.35),
  );

  Widget _buildCard(ColorScheme scheme, {required Widget child}) =>
      DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: AppTheme.cardShadowOf(scheme),
        ),
        child: Card(
          clipBehavior: Clip.antiAlias,
          shape: AppTheme.cardShapeOf(scheme, radius: 18),
          child: child,
        ),
      );
}

class _ThemePreviewSelector extends StatelessWidget {
  const _ThemePreviewSelector({
    required this.selectedMode,
    required this.onChanged,
    required this.largeText,
  });

  final ThemeMode selectedMode;
  final ValueChanged<ThemeMode> onChanged;
  final bool largeText;

  @override
  Widget build(BuildContext context) {
    const items = [
      (
        mode: ThemeMode.system,
        label: '跟随系统',
        icon: Icons.brightness_auto_outlined,
      ),
      (mode: ThemeMode.light, label: '浅色', icon: Icons.light_mode_outlined),
      (mode: ThemeMode.dark, label: '深色', icon: Icons.dark_mode_outlined),
    ];

    if (largeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _ThemePreviewCard(
              mode: items[i].mode,
              label: items[i].label,
              icon: items[i].icon,
              selected: selectedMode == items[i].mode,
              compactHorizontal: true,
              onTap: () => onChanged(items[i].mode),
            ),
          ],
        ],
      );
    }

    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 9),
          Expanded(
            child: _ThemePreviewCard(
              mode: items[i].mode,
              label: items[i].label,
              icon: items[i].icon,
              selected: selectedMode == items[i].mode,
              onTap: () => onChanged(items[i].mode),
            ),
          ),
        ],
      ],
    );
  }
}

class _ThemePreviewCard extends StatelessWidget {
  const _ThemePreviewCard({
    required this.mode,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.compactHorizontal = false,
  });

  final ThemeMode mode;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool compactHorizontal;

  Widget _miniMockup() {
    Widget half({required bool dark}) {
      final canvas = dark ? const Color(0xFF0F0D13) : const Color(0xFFF3EFF8);
      final surface = dark ? const Color(0xFF211E29) : const Color(0xFFFFFFFF);
      final accent = dark ? const Color(0xFFD0BCFF) : const Color(0xFF4F378B);
      final line = dark ? const Color(0xFF464150) : const Color(0xFFDDD6E8);
      return ColoredBox(
        color: canvas,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 14,
                    height: 5,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: line,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FractionallySizedBox(
                        widthFactor: 0.78,
                        child: Container(
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: line,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      FractionallySizedBox(
                        widthFactor: 0.48,
                        child: Container(
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 62,
        width: compactHorizontal ? 84 : double.infinity,
        child: switch (mode) {
          ThemeMode.light => half(dark: false),
          ThemeMode.dark => half(dark: true),
          ThemeMode.system => Row(
            children: [
              Expanded(child: half(dark: false)),
              Expanded(child: half(dark: true)),
            ],
          ),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.36)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: selected ? 1.8 : 1,
            ),
          ),
          child: compactHorizontal
              ? Row(
                  children: [
                    _miniMockup(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected ? scheme.primary : scheme.onSurface,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      children: [
                        _miniMockup(),
                        if (selected)
                          Positioned(
                            right: 5,
                            top: 5,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 11,
                                  color: scheme.onPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          size: 14,
                          color: selected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ReaderTypographyPanel extends StatelessWidget {
  const _ReaderTypographyPanel({
    required this.settings,
    required this.largeText,
  });

  final AppSettings settings;
  final bool largeText;

  static (Color paper, Color ink, Color border) _paperColors(
    ColorScheme scheme,
    ReaderPaperPreset preset,
  ) => switch (preset) {
    ReaderPaperPreset.followTheme => (
      scheme.surface,
      scheme.onSurface,
      scheme.outlineVariant.withValues(alpha: 0.55),
    ),
    ReaderPaperPreset.warmPaper => (
      const Color(0xFFFBF5E6),
      const Color(0xFF2D2318),
      const Color(0xFFE0D2B8),
    ),
    ReaderPaperPreset.eyeGreen => (
      const Color(0xFFE3EFE6),
      const Color(0xFF1C2C21),
      const Color(0xFFBDD4C3),
    ),
    ReaderPaperPreset.nightDark => (
      const Color(0xFF181A1F),
      const Color(0xFFE4E6EB),
      const Color(0xFF343944),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (paperBg, paperInk, paperBorder) = _paperColors(
      scheme,
      settings.readerPaper,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: paperBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: paperBorder),
          ),
          child: Text(
            '暮光闪闪翻开古老的羊皮卷，星光在坎特洛特的夜空中静静流淌。',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: paperInk,
              fontSize: settings.readerFontSize,
              height: settings.readerLineHeight,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '纸张底色',
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in ReaderPaperPreset.values)
              _buildPaperChip(scheme, preset),
          ],
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.3)),
        const SizedBox(height: 10),
        _StepperSettingRow(
          label: '默认正文字号',
          valueLabel: '${settings.readerFontSize.round()} px',
          decreaseTooltip: '减小默认字号',
          increaseTooltip: '增大默认字号',
          onDecrease: settings.readerFontSize <= 14
              ? null
              : () => settings.setReaderFontSize(settings.readerFontSize - 1),
          onIncrease: settings.readerFontSize >= 24
              ? null
              : () => settings.setReaderFontSize(settings.readerFontSize + 1),
        ),
        const SizedBox(height: 8),
        _StepperSettingRow(
          label: '段落行距',
          valueLabel: '${settings.readerLineHeight.toStringAsFixed(2)}x',
          decreaseTooltip: '减小段落行距',
          increaseTooltip: '增大段落行距',
          onDecrease: settings.readerLineHeight <= 1.46
              ? null
              : () => settings.setReaderLineHeight(
                  double.parse(
                    (settings.readerLineHeight - 0.15).toStringAsFixed(2),
                  ),
                ),
          onIncrease: settings.readerLineHeight >= 2.19
              ? null
              : () => settings.setReaderLineHeight(
                  double.parse(
                    (settings.readerLineHeight + 0.15).toStringAsFixed(2),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPaperChip(ColorScheme scheme, ReaderPaperPreset preset) {
    final selected = settings.readerPaper == preset;
    final (swatchColor, _, swatchBorder) = _paperColors(scheme, preset);
    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => settings.setReaderPaper(preset),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.55),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  color: swatchColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: swatchBorder),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                preset.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepperSettingRow extends StatelessWidget {
  const _StepperSettingRow({
    required this.label,
    required this.valueLabel,
    required this.decreaseTooltip,
    required this.increaseTooltip,
    required this.onDecrease,
    required this.onIncrease,
  });

  final String label;
  final String valueLabel;
  final String decreaseTooltip;
  final String increaseTooltip;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: decreaseTooltip,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 30,
                ),
                padding: EdgeInsets.zero,
                onPressed: onDecrease,
                icon: const Icon(Icons.remove_rounded, size: 16),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48),
                child: Text(
                  valueLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: increaseTooltip,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 30,
                ),
                padding: EdgeInsets.zero,
                onPressed: onIncrease,
                icon: const Icon(Icons.add_rounded, size: 16),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  const _SettingsSwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: scheme.secondaryContainer.withValues(
                  alpha: isDark ? 0.48 : 0.62,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 19, color: scheme.onSecondaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _SettingsActionRow extends StatelessWidget {
  const _SettingsActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: scheme.secondaryContainer.withValues(
                  alpha: isDark ? 0.48 : 0.62,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 19, color: scheme.onSecondaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
