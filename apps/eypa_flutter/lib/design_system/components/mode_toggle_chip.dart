import 'package:flutter/material.dart';

/// Animated pill toggle chip used for switching between sibling view modes
/// (for example video/gallery or cover/lyrics).
class ModeToggleChip extends StatelessWidget {
  const ModeToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
    this.fontWeight = FontWeight.w700,
    this.unselectedForegroundColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final EdgeInsetsGeometry padding;
  final FontWeight fontWeight;
  final Color? unselectedForegroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foregroundColor = selected
        ? scheme.onPrimary
        : (unselectedForegroundColor ?? scheme.onSurfaceVariant);
    final labelText = Text(
      label,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: fontWeight,
        color: foregroundColor,
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: padding,
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: icon != null
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 13, color: foregroundColor),
                  const SizedBox(width: 3),
                  labelText,
                ],
              )
            : labelText,
      ),
    );
  }
}
