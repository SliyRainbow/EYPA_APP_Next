/// Formats a duration in milliseconds for display.
///
/// Returns `null` when [durationMs] is `null` or non-positive.
/// By default, formats as `MM:SS` (or `H:MM:SS` when >= 1 hour).
/// When [padMinutes] and [includeHours] are `false`, formats as `M:SS`
/// (e.g. `9:31`) for compact episode lists.
String? formatDurationMs(
  int? durationMs, {
  bool padMinutes = true,
  bool includeHours = true,
}) {
  if (durationMs == null || durationMs <= 0) return null;
  final totalSeconds = (durationMs / 1000).round();
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  if (includeHours) {
    final hours = totalSeconds ~/ 3600;
    final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(
      padMinutes || hours > 0 ? 2 : 1,
      '0',
    );
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
  final minutes = (totalSeconds ~/ 60).toString().padLeft(
    padMinutes ? 2 : 1,
    '0',
  );
  return '$minutes:$seconds';
}

/// Formats [value] compactly, using `万` (ten-thousands) for values >= 10,000.
String formatCompactNumber(int value) =>
    value < 10000 ? '$value' : '${(value / 10000).toStringAsFixed(1)}万';

/// Formats a numeric balance string for display, omitting trailing decimals
/// for whole numbers and falling back to `'0'` for blank or invalid values.
String formatBalance(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '0';
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) return '0';
  if (parsed == parsed.roundToDouble()) return '${parsed.round()}';
  return parsed.toStringAsFixed(2);
}
