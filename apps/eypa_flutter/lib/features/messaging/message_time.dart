final RegExp _messageTimePattern = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,9})?)?(Z|[+-]\d{2}:?\d{2})?$',
  caseSensitive: false,
);

/// Message dates use the same UTC+08:00 display timezone as the website.
String formatMessageTime(
  String value, {
  DateTime? now,
  bool includeTime = false,
}) {
  final text = value.trim();
  if (const ['今天', '昨天', '刚刚'].contains(text)) return text;
  final match = _messageTimePattern.firstMatch(text);
  if (match == null) return '';
  final fields = [for (var i = 1; i <= 6; i++) int.parse(match[i] ?? '0')];
  final checked = DateTime.utc(
    fields[0],
    fields[1],
    fields[2],
    fields[3],
    fields[4],
    fields[5],
  );
  if (checked.year != fields[0] ||
      checked.month != fields[1] ||
      checked.day != fields[2] ||
      checked.hour != fields[3] ||
      checked.minute != fields[4] ||
      checked.second != fields[5]) {
    return '';
  }
  final parsed = DateTime.tryParse(match[7] == null ? '$text+08:00' : text);
  if (parsed == null) return '';
  const offset = Duration(hours: 8);
  final date = parsed.toUtc().add(offset),
      current = (now ?? DateTime.now()).toUtc().add(offset);
  String two(int value) => '$value'.padLeft(2, '0');
  final time = '${two(date.hour)}:${two(date.minute)}';
  final day = DateTime.utc(date.year, date.month, date.day),
      today = DateTime.utc(current.year, current.month, current.day);
  if (day == today) return time;
  if (includeTime && today.difference(day).inDays == 1) return '昨天 $time';
  final shortDate = '${two(date.month)}-${two(date.day)}';
  final label = date.year == current.year
      ? shortDate
      : '${date.year}-$shortDate';
  return includeTime ? '$label $time' : label;
}
