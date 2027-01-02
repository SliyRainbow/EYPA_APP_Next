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

/// Formats a playback [duration] as `MM:SS` (or `M:SS` when [padMinutes] is
/// `false`), truncating sub-second precision and clamping total seconds to
/// `[0, maxSeconds]`.
String formatPlaybackDuration(
  Duration duration, {
  bool padMinutes = true,
  int maxSeconds = 359999,
}) {
  final totalSeconds = duration.inSeconds.clamp(0, maxSeconds);
  final minutes = (totalSeconds ~/ 60).toString().padLeft(
    padMinutes ? 2 : 1,
    '0',
  );
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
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

/// Parses a decimal money string into integer cents, returning `null` if blank
/// or invalid.
int? parseMoneyCents(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) return null;
  return (parsed * 100).round();
}

/// Formats integer cents into a fixed two-decimal money string (e.g. `150.00`).
String formatMoneyCents(int cents) {
  final negative = cents < 0;
  final absCents = cents.abs();
  final whole = absCents ~/ 100;
  final fraction = (absCents % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$whole.$fraction';
}

/// Returns `true` when [raw] parses to a strictly positive monetary amount.
bool isPositiveMoney(String? raw) => (parseMoneyCents(raw) ?? 0) > 0;

/// Formats a cash and/or points value while omitting `¥0.00` whenever cash is
/// not payable or zero alongside positive points.
String formatDualCurrency({
  String? amount,
  int points = 0,
  bool? cashPayable,
  bool? pointsPayable,
  String separator = ' / ',
  String zeroFallback = '¥0.00',
}) {
  final cents = parseMoneyCents(amount);
  final hasPositiveCash = (cents ?? 0) > 0;
  final hasPositivePoints = points > 0;
  final normalizedCash = formatMoneyCents(cents ?? 0);

  if (cashPayable != null || pointsPayable != null) {
    final allowCash = cashPayable ?? false;
    final allowPoints = pointsPayable ?? false;
    if (allowCash && !allowPoints) {
      return '¥$normalizedCash';
    }
    if (!allowCash && allowPoints) {
      return '$points 积分';
    }
    if (allowCash && allowPoints) {
      final parts = <String>[
        if (hasPositiveCash || !hasPositivePoints) '¥$normalizedCash',
        if (hasPositivePoints) '$points 积分',
      ];
      return parts.join(separator);
    }
  }

  final parts = <String>[
    if (hasPositiveCash) '¥$normalizedCash',
    if (hasPositivePoints) '$points 积分',
  ];
  return parts.isEmpty ? zeroFallback : parts.join(separator);
}

/// Formats shipping fees for a checkout quote, showing `shippingPoints` on
/// points-only quotes and never prepending `¥0.00` when cash is not payable.
String formatShippingFee({
  String? amount,
  int points = 0,
  required bool cashPayable,
  required bool pointsPayable,
  String separator = ' / ',
}) {
  final cents = parseMoneyCents(amount) ?? 0;
  final hasCashFee = cashPayable && cents > 0;
  final hasPointsFee = pointsPayable && points > 0;
  if (!hasCashFee && !hasPointsFee) {
    return cashPayable && !pointsPayable ? '包邮 (¥0.00)' : '包邮';
  }
  final parts = <String>[
    if (hasCashFee) '¥${formatMoneyCents(cents)}',
    if (hasPointsFee) '$points 积分',
  ];
  return parts.join(separator);
}

/// Parses a profile points string (e.g. `'120'` or `'120.00'`) into an integer
/// balance, returning `null` if [raw] is null, blank, or non-numeric.
int? parsePointsBalance(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final direct = int.tryParse(trimmed);
  if (direct != null) return direct;
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed.floor();
}

/// Formats a byte count into a human-readable `KB`/`MB`/`GB` string.
///
/// Returns `''` when [bytes] is non-positive.
String formatByteSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
