import 'package:eypa/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatPlaybackDuration', () {
    test('clamps negative durations to zero', () {
      expect(formatPlaybackDuration(const Duration(seconds: -1)), '00:00');
      expect(formatPlaybackDuration(const Duration(minutes: -5)), '00:00');
      expect(
        formatPlaybackDuration(const Duration(seconds: -10), padMinutes: false),
        '0:00',
      );
    });

    test('formats zero duration', () {
      expect(formatPlaybackDuration(Duration.zero), '00:00');
      expect(formatPlaybackDuration(Duration.zero, padMinutes: false), '0:00');
    });

    test('formats sub-minute durations with truncation semantics', () {
      expect(
        formatPlaybackDuration(const Duration(milliseconds: 500)),
        '00:00',
      );
      expect(
        formatPlaybackDuration(const Duration(milliseconds: 1999)),
        '00:01',
      );
      expect(formatPlaybackDuration(const Duration(seconds: 5)), '00:05');
      expect(formatPlaybackDuration(const Duration(seconds: 45)), '00:45');
      expect(formatPlaybackDuration(const Duration(seconds: 59)), '00:59');
    });

    test('formats durations >= 60 minutes without splitting into hours', () {
      expect(formatPlaybackDuration(const Duration(minutes: 60)), '60:00');
      expect(
        formatPlaybackDuration(
          const Duration(hours: 1, minutes: 1, seconds: 1),
        ),
        '61:01',
      );
      expect(
        formatPlaybackDuration(const Duration(minutes: 125, seconds: 9)),
        '125:09',
      );
    });

    test('supports unpadded minutes when padMinutes is false', () {
      expect(
        formatPlaybackDuration(const Duration(seconds: 45), padMinutes: false),
        '0:45',
      );
      expect(
        formatPlaybackDuration(
          const Duration(minutes: 9, seconds: 5),
          padMinutes: false,
        ),
        '9:05',
      );
      expect(
        formatPlaybackDuration(
          const Duration(minutes: 10, seconds: 30),
          padMinutes: false,
        ),
        '10:30',
      );
      expect(
        formatPlaybackDuration(
          const Duration(minutes: 61, seconds: 1),
          padMinutes: false,
        ),
        '61:01',
      );
    });

    test('clamps upper bound at maxSeconds (default 359999)', () {
      expect(
        formatPlaybackDuration(const Duration(seconds: 359999)),
        '5999:59',
      );
      expect(
        formatPlaybackDuration(const Duration(seconds: 360000)),
        '5999:59',
      );
      expect(formatPlaybackDuration(const Duration(hours: 200)), '5999:59');
      expect(
        formatPlaybackDuration(
          const Duration(seconds: 400000),
          padMinutes: false,
        ),
        '5999:59',
      );
      expect(
        formatPlaybackDuration(const Duration(seconds: 120), maxSeconds: 90),
        '01:30',
      );
    });
  });
}
