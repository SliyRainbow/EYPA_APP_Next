import 'package:flutter/material.dart';

/// Displays a confirmation dialog before blocking a user.
///
/// Returns `true` when the user confirms, and `false` when canceled or
/// dismissed.
Future<bool> showConfirmBlockUserDialog(
  BuildContext context, {
  required String displayName,
  String? description,
}) async {
  final trimmedName = displayName.trim();
  final targetName = trimmedName.isEmpty ? '该用户' : trimmedName;
  final trimmedDescription = description?.trim();
  final contentText =
      trimmedDescription != null && trimmedDescription.isNotEmpty
      ? trimmedDescription
      : '拉黑 $targetName 后，双方将无法互相发送私信、关注、评论或提及对方，且会自动解除互相关注关系。你可以随时在聊天页、用户主页或隐私设置中解除拉黑。';

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('拉黑用户'),
      content: Text(contentText),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('确认拉黑'),
        ),
      ],
    ),
  );
  return confirmed == true;
}
