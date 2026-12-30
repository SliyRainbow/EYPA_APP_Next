import 'package:flutter/material.dart';

/// Shows a consistent Chinese confirmation dialog before discarding unsaved
/// form edits. Returns `true` only when the user explicitly confirms discard.
Future<bool> showDiscardChangesDialog(
  BuildContext context, {
  String title = '放弃未保存的修改？',
  String content = '当前表单内容尚未保存，离开后将丢失已填写的内容。',
  String keepLabel = '继续编辑',
  String discardLabel = '放弃',
}) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(keepLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(discardLabel),
        ),
      ],
    ),
  );
  return discard == true;
}
