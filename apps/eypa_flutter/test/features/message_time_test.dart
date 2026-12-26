import 'package:eypa/features/messaging/message_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.parse('2026-11-05T09:00:00Z');
  test(
    'fractional UTC dates display in website timezone with minute precision',
    () {
      expect(
        formatMessageTime('2026-11-05T08:50:59.093140Z', now: now),
        '16:50',
      );
      expect(
        formatMessageTime('2026-11-05T16:50:59.093140', now: now),
        '16:50',
      );
      expect(formatMessageTime('2026-11-05T16:50:00+08:00', now: now), '16:50');
    },
  );
  test(
    'calendar days, midnight, older dates and years remain distinguishable',
    () {
      expect(
        formatMessageTime('2026-11-04T23:59:59', now: now, includeTime: true),
        '昨天 23:59',
      );
      expect(formatMessageTime('2026-11-04T23:59:59', now: now), '11-04');
      expect(formatMessageTime('2026-11-04T16:01:00Z', now: now), '00:01');
      expect(
        formatMessageTime('2026-10-15T10:20:30', now: now, includeTime: true),
        '10-15 10:20',
      );
      expect(formatMessageTime('2025-11-05T10:20:30', now: now), '2025-11-05');
    },
  );
  test('invalid server dates are never shown verbatim', () {
    for (final value in [
      '',
      'invalid',
      '2026-02-31T10:00:00',
      '2026-11-05T25:61:00',
    ]) {
      expect(formatMessageTime(value, now: now), '');
    }
  });
}
