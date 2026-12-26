import 'package:flutter/material.dart';
import '../../app/app_settings.dart';

/// Opens a compact Material 3 modal bottom sheet for instant theme mode
/// (`跟随系统 / 浅色 / 深色`) switching.
Future<void> showAppearanceQuickSheet(
  BuildContext context,
  AppSettings settings,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _AppearanceQuickSheet(settings: settings),
);

class _AppearanceQuickSheet extends StatelessWidget {
  const _AppearanceQuickSheet({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final currentMode = settings.themeMode;
        final largeText = MediaQuery.textScalerOf(context).scale(13) > 18;
        const modes = [
          (
            mode: ThemeMode.system,
            icon: Icons.brightness_auto_outlined,
            label: '跟随系统',
          ),
          (mode: ThemeMode.light, icon: Icons.light_mode_outlined, label: '浅色'),
          (mode: ThemeMode.dark, icon: Icons.dark_mode_outlined, label: '深色'),
        ];

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '外观显示',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: largeText
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final item in modes)
                              _ThemeModeTile(
                                icon: item.icon,
                                label: item.label,
                                selected: currentMode == item.mode,
                                onTap: () => settings.setThemeMode(item.mode),
                              ),
                          ],
                        )
                      : Row(
                          children: [
                            for (final item in modes)
                              Expanded(
                                child: _ThemeModeTile(
                                  icon: item.icon,
                                  label: item.label,
                                  selected: currentMode == item.mode,
                                  onTap: () => settings.setThemeMode(item.mode),
                                ),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThemeModeTile extends StatelessWidget {
  const _ThemeModeTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
