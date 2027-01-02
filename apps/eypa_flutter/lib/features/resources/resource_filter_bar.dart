import 'package:flutter/material.dart';
import '../../domain/models/resource.dart';

const int kMaxResourceFilterKeywordLength = 100;

String? normalizeResourceFilterKeyword(String? raw, {int? maxLength}) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  if (maxLength != null && trimmed.length > maxLength) {
    return trimmed.substring(0, maxLength);
  }
  return trimmed;
}

class ResourceFilterBar extends StatelessWidget {
  const ResourceFilterBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.showClear,
    required this.selectedType,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onSelectType,
    this.kinds = ResourceKind.values,
    this.maxLength = kMaxResourceFilterKeywordLength,
    this.searchFieldKey,
    this.allChipKey,
    this.kindChipKeyBuilder,
    this.searchPadding = const EdgeInsets.fromLTRB(12, 8, 12, 4),
    this.chipsPadding = const EdgeInsets.fromLTRB(12, 4, 12, 8),
    this.showDivider = false,
    this.backgroundColor,
  });

  final TextEditingController controller;
  final String hintText;
  final bool showClear;
  final ResourceKind? selectedType;
  final List<ResourceKind> kinds;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final ValueChanged<ResourceKind?> onSelectType;
  final int maxLength;
  final Key? searchFieldKey;
  final Key? allChipKey;
  final Key Function(ResourceKind kind)? kindChipKeyBuilder;
  final EdgeInsetsGeometry searchPadding;
  final EdgeInsetsGeometry chipsPadding;
  final bool showDivider;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: searchPadding,
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final effectiveShowClear =
                  showClear ||
                  normalizeResourceFilterKeyword(value.text) != null;
              return TextField(
                key: searchFieldKey,
                controller: controller,
                maxLength: maxLength,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                decoration: InputDecoration(
                  isDense: true,
                  counterText: '',
                  hintText: hintText,
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: effectiveShowClear
                      ? IconButton(
                          tooltip: '清除搜索',
                          onPressed: onClear,
                          icon: const Icon(Icons.close, size: 18),
                        )
                      : null,
                ),
              );
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: chipsPadding,
          child: Row(
            children: [
              ChoiceChip(
                key: allChipKey,
                label: const Text('全部'),
                selected: selectedType == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onSelectType(null),
              ),
              for (final kind in kinds) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  key: kindChipKeyBuilder?.call(kind),
                  label: Text(kind.label),
                  selected: selectedType == kind,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onSelectType(kind),
                ),
              ],
            ],
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
      ],
    );
    if (backgroundColor != null) {
      return Material(color: backgroundColor, child: content);
    }
    return content;
  }
}
