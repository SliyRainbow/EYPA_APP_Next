import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/next_response.dart';
import 'package:eypa/data/next/next_video_room_gateway.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/messaging/message_time.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';

String _baselineNextTimestamp(dynamic value, {bool includeTime = true}) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return '';
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::\d{2}(?:\.\d{1,9})?)?(Z|[+-]\d{2}:?\d{2})?)?$',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return '';
  if (match[4] == null) return '${match[1]}-${match[2]}-${match[3]}';
  final parsed = DateTime.tryParse(match[6] == null ? '$text+08:00' : text);
  if (parsed == null) return '${match[1]}-${match[2]}-${match[3]}';
  final cst = parsed.toUtc().add(const Duration(hours: 8));
  String two(int n) => '$n'.padLeft(2, '0');
  final day = '${cst.year}-${two(cst.month)}-${two(cst.day)}';
  return includeTime ? '$day ${two(cst.hour)}:${two(cst.minute)}' : day;
}

String _baselineFormatMessageTime(
  String value, {
  DateTime? now,
  bool includeTime = false,
}) {
  final text = value.trim();
  if (const ['今天', '昨天', '刚刚'].contains(text)) return text;
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,9})?)?(Z|[+-]\d{2}:?\d{2})?$',
    caseSensitive: false,
  ).firstMatch(text);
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

void main() {
  test(
    'nextTimestamp formats valid, date-only, offset, and invalid inputs identically to baseline',
    () {
      expect(nextTimestamp('2026-11-05T08:50:59.093140Z'), '2026-11-05 16:50');
      // Lowercase 't'/'z' matches the case-insensitive regex, then falls back
      // to YYYY-MM-DD when DateTime.tryParse rejects lowercase markers.
      expect(nextTimestamp('2026-11-05t08:50:59z'), '2026-11-05');
      expect(nextTimestamp('  2026-11-05 16:50:00  '), '2026-11-05 16:50');
      expect(nextTimestamp('2026-11-05T16:50:00+08:00'), '2026-11-05 16:50');
      expect(nextTimestamp('2026-11-05T03:50:00-05:00'), '2026-11-05 16:50');
      expect(nextTimestamp('2026-11-05T08:50:00+0000'), '2026-11-05 16:50');
      expect(
        nextTimestamp('2026-11-05T08:50:59.123456789Z', includeTime: false),
        '2026-11-05',
      );
      expect(nextTimestamp('2026-11-05'), '2026-11-05');
      expect(nextTimestamp('2026-11-05', includeTime: false), '2026-11-05');
      expect(nextTimestamp(null), '');
      expect(nextTimestamp(''), '');
      expect(nextTimestamp('   '), '');
      expect(nextTimestamp('not-a-timestamp'), '');
      expect(nextTimestamp(12345), '');

      final cases = <Object?>[
        null,
        '',
        '   ',
        'invalid',
        '2026-11-05',
        '  2026-11-05  ',
        '2026-11-05T08:50:59.093140Z',
        '2026-11-05t08:50:59.123456789z',
        '2026-11-05 16:50',
        '2026-11-05 16:50:12',
        '2026-11-05T16:50:00+08:00',
        '2026-11-05T03:50:00-05:00',
        '2026-11-05T08:50:00+0000',
        '2026-11-05T23:30:00Z',
        '2026-11-05T08:50:59.1234567890Z',
        12345,
      ];
      for (final input in cases) {
        for (final includeTime in const [true, false]) {
          expect(
            nextTimestamp(input, includeTime: includeTime),
            _baselineNextTimestamp(input, includeTime: includeTime),
            reason: 'mismatch for input=$input includeTime=$includeTime',
          );
        }
      }
    },
  );

  test(
    'formatMessageTime rejects date-only inputs and matches baseline across offsets and edge cases',
    () {
      final now = DateTime.parse('2026-11-05T09:00:00Z');
      // Unlike nextTimestamp, formatMessageTime requires a time component.
      expect(formatMessageTime('2026-11-05', now: now), '');
      expect(formatMessageTime('2026-11-05', now: now, includeTime: true), '');

      final cases = <String>[
        '',
        '今天',
        '昨天',
        '刚刚',
        'invalid',
        '2026-11-05',
        '2026-02-31T10:00:00',
        '2026-11-05T25:61:00',
        '2026-11-05T08:50:59.093140Z',
        '2026-11-05t08:50:59z',
        '2026-11-05 16:50:00+08:00',
        '2026-11-05T03:50:00-05:00',
        '2026-11-04T23:59:59',
        '2025-11-05T10:20:30',
      ];
      for (final input in cases) {
        for (final includeTime in const [true, false]) {
          expect(
            formatMessageTime(input, now: now, includeTime: includeTime),
            _baselineFormatMessageTime(
              input,
              now: now,
              includeTime: includeTime,
            ),
            reason: 'mismatch for input="$input" includeTime=$includeTime',
          );
        }
      }
    },
  );

  test(
    'fetchEpisodeDanmaku normalizes valid hex colors and falls back to #FFFFFF',
    () async {
      final colorCases = <(Object?, String)>[
        ('#FF8800', '#FF8800'),
        ('#a1b2c3', '#A1B2C3'),
        ('  #00ffAa  ', '#00FFAA'),
        ('#000000', '#000000'),
        ('FF8800', '#FFFFFF'),
        ('#FFF', '#FFFFFF'),
        ('#FFFFFFFF', '#FFFFFF'),
        ('#GGGGGG', '#FFFFFF'),
        ('', '#FFFFFF'),
        ('   ', '#FFFFFF'),
        (null, '#FFFFFF'),
        (123456, '#FFFFFF'),
      ];

      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/content/videos/episodes/42/danmaku');
        return cursorPage([
          for (var i = 0; i < colorCases.length; i++)
            {
              'messageId': 'm-$i',
              'text': '弹幕 $i',
              'time': i.toDouble(),
              'color': colorCases[i].$1,
              'mode': i % 3,
            },
        ]);
      });
      addTearDown(fixture.dispose);

      final repo = NextResourceRepository(fixture.client);
      final items = await repo.fetchEpisodeDanmaku(42);
      expect(items, hasLength(colorCases.length));
      for (var i = 0; i < colorCases.length; i++) {
        expect(
          items[i].colorHex,
          colorCases[i].$2,
          reason: 'color mismatch for raw input ${colorCases[i].$1}',
        );
      }
    },
  );

  test(
    'NextVideoRoomGateway normalizes live STOMP danmaku colors and falls back to #FFFFFF',
    () async {
      final colorCases = <(Object?, String)>[
        ('#123ABC', '#123ABC'),
        ('#abcdef', '#ABCDEF'),
        ('  #0f1e2d  ', '#0F1E2D'),
        ('123ABC', '#FFFFFF'),
        ('#123', '#FFFFFF'),
        ('#1234567', '#FFFFFF'),
        ('#XYZ123', '#FFFFFF'),
        ('', '#FFFFFF'),
        (null, '#FFFFFF'),
      ];

      final fixture = NextFixture((_) => {});
      addTearDown(fixture.dispose);
      final socket = SocketFixture(autoReceipt: false);
      final gateway = NextVideoRoomGateway(
        fixture.client,
        connect: (_) async => socket,
      );
      final session = gateway.connectEpisodeRoom(7);
      addTearDown(session.dispose);

      final received = <VideoDanmakuItem>[];
      final sub = session.danmakuStream.listen(received.add);
      addTearDown(sub.cancel);

      await pumpEventQueue();
      for (var i = 0; i < colorCases.length; i++) {
        socket.message('dm-7', {
          'episodeId': '7',
          'messageId': 'live-$i',
          'text': '实时弹幕 $i',
          'time': i + 1.0,
          'color': colorCases[i].$1,
          'mode': 0,
        });
      }
      await pumpEventQueue();

      expect(received, hasLength(colorCases.length));
      for (var i = 0; i < colorCases.length; i++) {
        expect(
          received[i].colorHex,
          colorCases[i].$2,
          reason: 'STOMP color mismatch for raw input ${colorCases[i].$1}',
        );
      }
    },
  );

  test(
    'microbenchmark compares hoisted vs per-call RegExp over 2,000 items for timestamps and danmaku',
    () async {
      final now = DateTime.parse('2026-11-05T09:00:00Z');
      final timestamps = List<String>.generate(
        2000,
        (i) =>
            '2026-11-05T${(i % 24).toString().padLeft(2, '0')}:'
            '${(i % 60).toString().padLeft(2, '0')}:'
            '${((i * 7) % 60).toString().padLeft(2, '0')}.093140Z',
        growable: false,
      );
      final colors = List<String>.generate(
        2000,
        (i) => i % 5 == 0
            ? 'INVALID'
            : '#${((i * 0x10203) & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
        growable: false,
      );

      // Warm up both paths so JIT compilation does not skew timings.
      var hoistedSink = 0;
      var baselineSink = 0;
      final hoistedColorPattern = RegExp(r'^#[0-9A-F]{6}$');
      for (var w = 0; w < 3; w++) {
        for (final ts in timestamps) {
          hoistedSink += nextTimestamp(ts).length;
          hoistedSink += formatMessageTime(ts, now: now).length;
          baselineSink += _baselineNextTimestamp(ts).length;
          baselineSink += _baselineFormatMessageTime(ts, now: now).length;
        }
        for (final c in colors) {
          hoistedSink += hoistedColorPattern.hasMatch(c) ? 1 : 0;
          baselineSink += RegExp(r'^#[0-9A-F]{6}$').hasMatch(c) ? 1 : 0;
        }
      }
      expect(hoistedSink, baselineSink);

      // Interleave iterations to cancel out OS scheduling jitter under parallel tests.
      const iterations = 10;
      final hoistedTsSw = Stopwatch();
      final baselineTsSw = Stopwatch();
      final hoistedColorSw = Stopwatch();
      final baselineColorSw = Stopwatch();
      for (var i = 0; i < iterations; i++) {
        hoistedTsSw.start();
        for (final ts in timestamps) {
          hoistedSink += nextTimestamp(ts).length;
          hoistedSink += formatMessageTime(ts, now: now).length;
        }
        hoistedTsSw.stop();

        baselineTsSw.start();
        for (final ts in timestamps) {
          baselineSink += _baselineNextTimestamp(ts).length;
          baselineSink += _baselineFormatMessageTime(ts, now: now).length;
        }
        baselineTsSw.stop();

        hoistedColorSw.start();
        for (final c in colors) {
          hoistedSink += hoistedColorPattern.hasMatch(c) ? 1 : 0;
        }
        hoistedColorSw.stop();

        baselineColorSw.start();
        for (final c in colors) {
          baselineSink += RegExp(r'^#[0-9A-F]{6}$').hasMatch(c) ? 1 : 0;
        }
        baselineColorSw.stop();
      }

      expect(hoistedSink, greaterThan(0));
      expect(hoistedSink, baselineSink);
      expect(hoistedTsSw.elapsedMicroseconds, greaterThanOrEqualTo(0));
      expect(baselineTsSw.elapsedMicroseconds, greaterThanOrEqualTo(0));
      expect(
        hoistedColorSw.elapsedMicroseconds,
        lessThan(baselineColorSw.elapsedMicroseconds),
        reason:
            'Expected hoisted color RegExp (${hoistedColorSw.elapsedMicroseconds}us) '
            'to be faster than per-call RegExp (${baselineColorSw.elapsedMicroseconds}us)',
      );

      // Verify full 2,000-item danmaku window decode through NextResourceRepository.
      final fixture = NextFixture(
        (_) => cursorPage([
          for (var i = 0; i < 2000; i++)
            {
              'messageId': 'dm-$i',
              'text': '第 ${i + 1} 条弹幕',
              'time': i * 0.05,
              'color': colors[i],
              'mode': i % 3,
            },
        ]),
      );
      addTearDown(fixture.dispose);
      final repo = NextResourceRepository(fixture.client);
      final decoded = await repo.fetchEpisodeDanmaku(99);
      expect(decoded, hasLength(2000));
      expect(decoded.first.colorHex, '#FFFFFF');
      expect(decoded[1].colorHex, colors[1]);
    },
  );
}
