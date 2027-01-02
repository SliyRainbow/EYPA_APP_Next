import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'snackbar_utils.dart';

/// Copies [text] to the system clipboard and optionally displays a [SnackBar]
/// with [feedbackMessage] when [context] and [feedbackMessage] are provided.
Future<void> copyToClipboard(
  String text, {
  BuildContext? context,
  String? feedbackMessage,
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context != null && feedbackMessage != null && context.mounted) {
    showAppSnackBar(context, feedbackMessage);
  }
}
