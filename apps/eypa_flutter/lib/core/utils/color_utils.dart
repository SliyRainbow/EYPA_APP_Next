import 'dart:ui';

/// Parses a 6-digit RGB hex color string (with optional leading `#`),
/// returning [fallback] if [raw] is malformed.
Color parseHexColor(String raw, {Color fallback = const Color(0xFFFFFFFF)}) {
  final cleaned = raw.trim().replaceFirst('#', '').trim();
  if (cleaned.length == 6) {
    final value = int.tryParse('FF$cleaned', radix: 16);
    if (value != null) return Color(value);
  }
  return fallback;
}
