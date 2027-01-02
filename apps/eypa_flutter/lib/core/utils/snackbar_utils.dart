import 'package:flutter/material.dart';

/// Displays a [SnackBar] with [message] and optional [action] if [context] is
/// mounted, [message] is non-empty, and an ancestor [ScaffoldMessenger] exists.
///
/// When [replaceCurrent] is true, any currently visible [SnackBar] is hidden
/// before showing the new one.
void showAppSnackBar(
  BuildContext context,
  String message, {
  bool replaceCurrent = false,
  SnackBarAction? action,
}) {
  if (!context.mounted || message.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  if (replaceCurrent) {
    messenger.hideCurrentSnackBar();
  }
  messenger.showSnackBar(SnackBar(content: Text(message), action: action));
}
