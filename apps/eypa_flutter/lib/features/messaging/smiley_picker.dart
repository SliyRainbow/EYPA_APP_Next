import 'package:flutter/material.dart';
import '../../domain/models/message_content.dart';

/// Inserts [smiley]'s shortcode at [controller]'s current selection (or appends
/// when the selection is invalid), updating the cursor to a collapsed position
/// right after the inserted code. Returns `false` without mutating [controller]
/// when [canInsert] rejects the resulting text.
bool insertSmileyIntoController(
  TextEditingController controller,
  Smiley smiley, {
  bool Function(String nextText)? canInsert,
}) {
  final value = controller.value;
  final selection = value.selection;
  final start = selection.isValid ? selection.start : value.text.length;
  final end = selection.isValid ? selection.end : value.text.length;
  final nextText = value.text.replaceRange(start, end, smiley.code);
  if (canInsert != null && !canInsert(nextText)) {
    return false;
  }
  controller.value = TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: start + smiley.code.length),
  );
  return true;
}

class SmileyPicker extends StatefulWidget {
  const SmileyPicker({
    super.key,
    required this.categories,
    required this.onSelected,
    this.enabled = true,
  });
  final List<SmileyCategory> categories;
  final ValueChanged<Smiley> onSelected;
  final bool enabled;
  @override
  State<SmileyPicker> createState() => _SmileyPickerState();
}

class _SmileyPickerState extends State<SmileyPicker> {
  int _category = 0;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          if (constraints.maxHeight >= 68)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  for (var i = 0; i < widget.categories.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(widget.categories[i].name),
                        selected: _category == i,
                        onSelected: (_) => setState(() => _category = i),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: GridView.builder(
              key: ValueKey(_category),
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 56,
                mainAxisExtent: 48,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: widget.categories[_category].items.length,
              itemBuilder: (context, index) {
                final smiley = widget.categories[_category].items[index];
                return IconButton(
                  tooltip: smiley.label,
                  onPressed: widget.enabled
                      ? () => widget.onSelected(smiley)
                      : null,
                  icon: Image.asset(
                    smiley.asset,
                    width: 36,
                    height: 36,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.sentiment_satisfied_outlined),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
