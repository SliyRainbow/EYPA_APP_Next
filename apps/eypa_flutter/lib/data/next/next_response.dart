import 'dart:math';
import 'package:html/parser.dart' as html;
import '../../core/network/api_client.dart';
import '../../domain/models/page_slice.dart';
import 'next_error.dart';

/// Generates a cryptographically random RFC 4122 UUID v4 for `Idempotency-Key` headers.
String nextUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

/// Unwraps the `/api/v1` `{"data": ...}` envelope or returns `null` for `204`.
dynamic nextData(dynamic value) {
  if (value == null) return null;
  final envelope = jsonObject(value);
  if (!envelope.containsKey('data')) {
    throw nextApiError(200, envelope);
  }
  return envelope['data'];
}

int number(dynamic value) => int.tryParse('$value') ?? 0;
int identifier(dynamic value) {
  final result = int.tryParse('$value');
  if (result == null || result <= 0) throw const ApiException('数据标识无效，请稍后重试');
  return result;
}

String? nullableMoney(dynamic value) {
  if (value == null) return null;
  final text = '$value'.trim();
  if (text.isEmpty || text == 'null') return null;
  final parsed = double.tryParse(text);
  return parsed != null && parsed.isFinite ? parsed.toStringAsFixed(2) : text;
}

int? nullableInt(dynamic value) =>
    value == null ? null : int.tryParse('$value');

int? positiveIntOrNull(dynamic value) {
  final parsed = nullableInt(value);
  return parsed != null && parsed > 0 ? parsed : null;
}

JsonMap objectOrEmpty(dynamic value) => value is Map ? jsonObject(value) : {};
List<JsonMap> objects(dynamic value) {
  if (value is! List) throw const ApiException('列表数据格式异常，请稍后重试');
  return value.map(jsonObject).toList(growable: false);
}

String plainText(dynamic value) {
  if (value == null) return '';
  final raw = value is String ? value : '$value';
  if (raw.isEmpty) return '';
  for (var i = 0; i < raw.length; i++) {
    final codeUnit = raw.codeUnitAt(i);
    if (codeUnit == 0x3C || // '<'
        codeUnit == 0x26 || // '&'
        codeUnit == 0x0D || // '\r'
        codeUnit == 0x00) {
      return html.parseFragment(raw).text ?? '';
    }
  }
  return raw;
}

final RegExp _nextTimestampPattern = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::\d{2}(?:\.\d{1,9})?)?(Z|[+-]\d{2}:?\d{2})?)?$',
  caseSensitive: false,
);

/// Converts NEXT ISO timestamps into UTC+08:00 `YYYY-MM-DD HH:mm` without raw ISO markers.
String nextTimestamp(dynamic value, {bool includeTime = true}) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return '';
  final match = _nextTimestampPattern.firstMatch(text);
  if (match == null) return '';
  if (match[4] == null) return '${match[1]}-${match[2]}-${match[3]}';
  final parsed = DateTime.tryParse(match[6] == null ? '$text+08:00' : text);
  if (parsed == null) return '${match[1]}-${match[2]}-${match[3]}';
  final cst = parsed.toUtc().add(const Duration(hours: 8));
  String two(int n) => '$n'.padLeft(2, '0');
  final day = '${cst.year}-${two(cst.month)}-${two(cst.day)}';
  return includeTime ? '$day ${two(cst.hour)}:${two(cst.minute)}' : day;
}

PageSlice<T> numberedPage<T>(dynamic value, T Function(JsonMap) decode) {
  final page = jsonObject(value);
  if (page['last'] is! bool) throw const ApiException('分页数据格式异常，请稍后重试');
  return PageSlice(objects(page['content']).map(decode), page['last'] == false);
}
