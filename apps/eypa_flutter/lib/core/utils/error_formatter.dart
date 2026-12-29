import '../network/api_client.dart';

/// Formats an arbitrary error into a clean, user-facing Chinese message.
///
/// Known [ApiException] instances preserve their localized server/client
/// message, while unexpected runtime or parsing exceptions fall back to
/// [fallback] instead of leaking raw Dart exception strings.
String formatUserError(Object error, {String fallback = '操作失败，请稍后重试'}) {
  if (error is ApiException) {
    final message = error.message.trim();
    if (message.isNotEmpty) return message;
  }
  return fallback;
}
