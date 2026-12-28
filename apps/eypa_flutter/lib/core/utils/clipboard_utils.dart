import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Copies [text] to the system clipboard and optionally displays a [SnackBar]
/// with [feedbackMessage] when [context] and [feedbackMessage] are provided.
Future<void> copyToClipboard(
  String text, {
  BuildContext? context,
  String? feedbackMessage,
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context != null &&
      feedbackMessage != null &&
      feedbackMessage.isNotEmpty &&
      context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(feedbackMessage)));
  }
}
