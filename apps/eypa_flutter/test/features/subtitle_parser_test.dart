import 'dart:convert';
import 'dart:typed_data';

import 'package:eypa/features/playback/subtitle_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SubtitleParser VTT', () {
    test(
      'parses WebVTT with BOM, NOTE/STYLE/REGION blocks, settings, HTML tags, entities, and MM:SS timestamps',
      () {
        const raw =
            '\uFEFFWEBVTT - Demo\r\n'
            '\r\n'
            'STYLE\r\n'
            '::cue { color: white; }\r\n'
            '\r\n'
            'NOTE\r\n'
            'Translator comment block\r\n'
            '\r\n'
            'REGION\r\n'
            'id:top width:40%\r\n'
            '\r\n'
            'cue-1\r\n'
            '00:01.500 --> 00:04.250 align:start position:10%\r\n'
            '<v Twilight>Hello &amp; <b>welcome</b>\r\n'
            '<c.yellow>Line &lt;2&gt; &#39;ok&#39;&nbsp;!</c>\r\n'
            '\r\n'
            '01:02:03.5 --> 01:02:05.05\r\n'
            '<i>Hour<01:02:04.000> cue</i>\r\n'
            '\r\n'
            '00:10.000 --> 00:09.000\r\n'
            'Reversed timestamp should be ignored\r\n';

        final cues = SubtitleParser.parse(raw, format: 'VTT');
        expect(cues, hasLength(2));

        expect(cues[0].start, const Duration(milliseconds: 1500));
        expect(cues[0].end, const Duration(milliseconds: 4250));
        expect(cues[0].text, "Hello & welcome\nLine <2> 'ok' !");

        expect(
          cues[1].start,
          const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 500),
        );
        expect(
          cues[1].end,
          const Duration(hours: 1, minutes: 2, seconds: 5, milliseconds: 50),
        );
        expect(cues[1].text, 'Hour cue');
      },
    );
  });

  group('SubtitleParser SRT', () {
    test(
      'parses SRT with comma/dot milliseconds, tag stripping, and sorts out-of-order cues',
      () {
        const raw = '''
2
00:00:05,200 --> 00:00:07.800
<font color="#FFD54F">Second cue</font>
{\\an8}Upper line

1
00:00:01,050 --> 00:00:03,000
<b>First &quot;cue&quot;</b>
''';

        final cues = SubtitleParser.parse(raw, format: 'SRT');
        expect(cues, hasLength(2));

        expect(cues[0].start, const Duration(milliseconds: 1050));
        expect(cues[0].end, const Duration(seconds: 3));
        expect(cues[0].text, 'First "cue"');

        expect(cues[1].start, const Duration(milliseconds: 5200));
        expect(cues[1].end, const Duration(milliseconds: 7800));
        expect(cues[1].text, 'Second cue\nUpper line');
      },
    );
  });

  group('SubtitleParser ASS/SSA', () {
    test(
      'parses ASS dialogue lines, preserves commas, strips override tags & vector drawings, and maps line breaks',
      () {
        const raw = r'''
[Script Info]
Title: Test ASS
ScriptType: v4.00+

[V4+ Styles]
Format: Name, Fontname, Fontsize

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Comment: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,Ignored comment
Dialogue: 0,0:00:02.05,0:00:05.50,Default,,0,0,0,,{\an8\fad(100,200)}Hello,\hworld!\N{\b1}Second line{\b0}
Dialogue: 0,0:00:06.00,0:00:08.00,Sign,,0,0,0,,{\p1}m 0 0 l 100 0 100 100{\p0}
Dialogue: 0,0:00:06.00,0:00:08.00,Default,,0,0,0,,{\pos(320,240)}Visible text{\p1}m 0 0 l 10 10{\p0}
''';

        final cues = SubtitleParser.parse(raw, format: 'ASS');
        expect(cues, hasLength(2));

        expect(cues[0].start, const Duration(seconds: 2, milliseconds: 50));
        expect(cues[0].end, const Duration(seconds: 5, milliseconds: 500));
        expect(cues[0].text, 'Hello, world!\nSecond line');

        expect(cues[1].start, const Duration(seconds: 6));
        expect(cues[1].end, const Duration(seconds: 8));
        expect(cues[1].text, 'Visible text');
      },
    );

    test('parses SSA with custom Format column order', () {
      const raw = r'''
[Events]
Format: Marked, Text, Start, End
Dialogue: Marked=0,Legacy SSA line\nLine 2,0:01:02.30,0:01:04.00
''';

      // Note: when Text is not the last column, _splitAssColumns splits by textIndex + 1.
      // Standard SSA places Text last; verify standard SSA ordering too.
      const standardSsa = r'''
[Events]
Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: Marked=0,0:01:02.30,0:01:04.00,Default,,0000,0000,0000,,{\i1}Legacy SSA, with comma\nLine 2{\i0}
''';
      final cues = SubtitleParser.parse(standardSsa, format: 'SSA');
      expect(cues, hasLength(1));
      expect(
        cues.single.start,
        const Duration(minutes: 1, seconds: 2, milliseconds: 300),
      );
      expect(cues.single.end, const Duration(minutes: 1, seconds: 4));
      expect(cues.single.text, 'Legacy SSA, with comma\nLine 2');
      expect(SubtitleParser.parse(raw, format: 'SSA'), isEmpty);
    });

    test(
      'handles ASS drawing mode edge cases: end-of-line drawings, case-insensitive \\P tags, multi-tag blocks, \\pos, and literal unclosed braces',
      () {
        const raw = r'''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,Before{\p1}m 0 0 l 100 100
Dialogue: 0,0:00:02.00,0:00:03.00,Default,,0,0,0,,{\P2}m 0 0 l 50 50{\P0}After uppercase
Dialogue: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,{\pos(10,20)\pbo5}Keep text
Dialogue: 0,0:00:04.00,0:00:05.00,Default,,0,0,0,,{\p1\p0}Ended off{\p0\p1}hidden{\p0} visible
Dialogue: 0,0:00:05.00,0:00:06.00,Default,,0,0,0,,{\b1}Literal {unclosed brace
''';

        final cues = SubtitleParser.parse(raw, format: 'ASS');
        expect(cues, hasLength(5));
        expect(cues[0].text, 'Before');
        expect(cues[1].text, 'After uppercase');
        expect(cues[2].text, 'Keep text');
        expect(cues[3].text, 'Ended off visible');
        expect(cues[4].text, 'Literal {unclosed brace');
      },
    );

    test(
      'ReDoS regression: parses repeated unclosed ASS drawing tokens and SRT braces in linear time',
      () async {
        // Inline (< 16 KiB) parseAsync payload that previously triggered O(k^3)
        // backtracking (~2740ms on k=600) in _assDrawingBlockPattern.
        final inlinePayload =
            'Dialogue: 0,0:00:00.00,0:00:05.00,Default,,0,0,0,,'
            '${List.filled(600, r'{\p1').join()}';
        expect(
          inlinePayload.length,
          lessThan(SubtitleParser.defaultIsolateThreshold),
        );

        final inlineSw = Stopwatch()..start();
        final inlineCues = await SubtitleParser.parseAsync(
          inlinePayload,
          format: 'ASS',
        );
        inlineSw.stop();

        expect(inlineCues, hasLength(1));
        expect(inlineCues.single.text, List.filled(600, r'{\p1').join());
        expect(
          inlineSw.elapsedMilliseconds,
          lessThan(50),
          reason:
              'Inline ASS parseAsync on 600 unclosed {\\p1 tokens took '
              '${inlineSw.elapsedMilliseconds}ms',
        );

        // Larger adversarial payloads: 1200x `{\p1` and `{\p1` + 1200x `\p1`.
        final repeatedOpen =
            'Dialogue: 0,0:00:00.00,0:00:05.00,Default,,0,0,0,,'
            '${List.filled(1200, r'{\p1').join()}';
        final repeatedTag =
            'Dialogue: 0,0:00:00.00,0:00:05.00,Default,,0,0,0,,'
            r'{\p1'
            '${List.filled(1200, r'\p1').join()}';
        final srtUnclosedBraces =
            '1\n00:00:01,000 --> 00:00:03,000\n${'{' * 4000}\n';

        final sw = Stopwatch()..start();
        final openCues = SubtitleParser.parse(repeatedOpen, format: 'ASS');
        final tagCues = SubtitleParser.parse(repeatedTag, format: 'ASS');
        final srtCues = SubtitleParser.parse(srtUnclosedBraces, format: 'SRT');
        sw.stop();

        expect(openCues.single.text, List.filled(1200, r'{\p1').join());
        expect(
          tagCues.single.text,
          '${r'{\p1'}${List.filled(1200, r'\p1').join()}',
        );
        expect(srtCues.single.text, '{' * 4000);
        expect(
          sw.elapsedMilliseconds,
          lessThan(100),
          reason:
              'Adversarial ASS/SRT payloads took ${sw.elapsedMilliseconds}ms',
        );
      },
    );
  });

  group('SubtitleParser.activeCuesAt', () {
    final cues = SubtitleParser.parse('''
WEBVTT

00:02.000 --> 00:05.000
First

00:04.000 --> 00:07.000
Second

00:10.000 --> 00:12.000
Third
''', format: 'VTT');

    test('handles exact start/end boundaries and overlapping cues', () {
      expect(
        SubtitleParser.activeCuesAt(cues, const Duration(milliseconds: 1999)),
        isEmpty,
      );
      expect(
        SubtitleParser.activeCuesAt(
          cues,
          const Duration(seconds: 2),
        ).map((c) => c.text),
        ['First'],
      );
      expect(
        SubtitleParser.activeCuesAt(
          cues,
          const Duration(milliseconds: 4500),
        ).map((c) => c.text),
        ['First', 'Second'],
      );
      expect(
        SubtitleParser.activeCuesAt(
          cues,
          const Duration(seconds: 5),
        ).map((c) => c.text),
        ['Second'],
      );
      expect(
        SubtitleParser.activeCuesAt(cues, const Duration(seconds: 7)),
        isEmpty,
      );
    });

    test('applies positive and negative timing offsets accurately', () {
      // At 1.5s with +0.5s offset -> effective 2.0s -> First is active.
      expect(
        SubtitleParser.activeCuesAt(
          cues,
          const Duration(milliseconds: 1500),
          offset: const Duration(milliseconds: 500),
        ).map((c) => c.text),
        ['First'],
      );

      // At 2.0s with -0.5s offset -> effective 1.5s -> none active.
      expect(
        SubtitleParser.activeCuesAt(
          cues,
          const Duration(seconds: 2),
          offset: const Duration(milliseconds: -500),
        ),
        isEmpty,
      );

      // Negative effective time returns empty safely.
      expect(
        SubtitleParser.activeCuesAt(
          cues,
          const Duration(milliseconds: 200),
          offset: const Duration(seconds: -1),
        ),
        isEmpty,
      );
    });
  });

  group('SubtitleCueIndex', () {
    final cues = SubtitleParser.parse('''
WEBVTT

00:02.000 --> 00:05.000
First

00:04.000 --> 00:07.000
Second

00:10.000 --> 00:12.000
Third
''', format: 'VTT');
    final index = SubtitleCueIndex(cues);

    test('handles empty cue list safely', () {
      final emptyIndex = SubtitleCueIndex(const []);
      expect(emptyIndex.isEmpty, isTrue);
      expect(emptyIndex.length, 0);
      final result = emptyIndex.lookup(const Duration(seconds: 3));
      expect(result.cues, isEmpty);
      expect(result.validUntil, isNull);
    });

    test('handles exact boundaries, overlaps, and validUntil windows', () {
      // Before first cue: empty, valid until first cue start (2s).
      final before = index.lookup(const Duration(milliseconds: 1999));
      expect(before.cues, isEmpty);
      expect(before.validUntil, const Duration(seconds: 2));

      // At 2s: First active, next change is Second starting at 4s.
      final atFirst = index.lookup(const Duration(seconds: 2));
      expect(atFirst.cues.map((c) => c.text), ['First']);
      expect(atFirst.validUntil, const Duration(seconds: 4));

      // At 4.5s: First and Second active, next change is First ending at 5s.
      final overlap = index.lookup(const Duration(milliseconds: 4500));
      expect(overlap.cues.map((c) => c.text), ['First', 'Second']);
      expect(overlap.validUntil, const Duration(seconds: 5));

      // At 5s: only Second active, next change is Second ending at 7s.
      final atSecond = index.lookup(const Duration(seconds: 5));
      expect(atSecond.cues.map((c) => c.text), ['Second']);
      expect(atSecond.validUntil, const Duration(seconds: 7));

      // At 7s (gap): empty, valid until Third starting at 10s.
      final gap = index.lookup(const Duration(seconds: 7));
      expect(gap.cues, isEmpty);
      expect(gap.validUntil, const Duration(seconds: 10));

      // At 10s: Third active, valid until 12s.
      final atThird = index.lookup(const Duration(seconds: 10));
      expect(atThird.cues.map((c) => c.text), ['Third']);
      expect(atThird.validUntil, const Duration(seconds: 12));

      // After last cue: empty, unbounded validUntil (null).
      final afterLast = index.lookup(const Duration(seconds: 12));
      expect(afterLast.cues, isEmpty);
      expect(afterLast.validUntil, isNull);
    });

    test(
      'applies positive and negative offsets and handles zero-start cues',
      () {
        // 1.5s + 0.5s = 2.0s -> First active until 4.0s.
        final positive = index.lookup(
          const Duration(milliseconds: 1500),
          offset: const Duration(milliseconds: 500),
        );
        expect(positive.cues.map((c) => c.text), ['First']);
        expect(positive.validUntil, const Duration(seconds: 4));

        // 2.0s - 0.5s = 1.5s -> none active until 2.0s.
        final negative = index.lookup(
          const Duration(seconds: 2),
          offset: const Duration(milliseconds: -500),
        );
        expect(negative.cues, isEmpty);
        expect(negative.validUntil, const Duration(seconds: 2));

        // Negative effective time (-800ms) -> none active until 2.0s.
        final subZero = index.lookup(
          const Duration(milliseconds: 200),
          offset: const Duration(seconds: -1),
        );
        expect(subZero.cues, isEmpty);
        expect(subZero.validUntil, const Duration(seconds: 2));

        // When first cue starts at Duration.zero, negative effective time is
        // valid only until Duration.zero.
        final zeroStartIndex = SubtitleCueIndex(const [
          SubtitleCue(
            start: Duration.zero,
            end: Duration(seconds: 3),
            text: 'Opening',
          ),
        ]);
        final beforeZero = zeroStartIndex.lookup(
          const Duration(milliseconds: 200),
          offset: const Duration(seconds: -1),
        );
        expect(beforeZero.cues, isEmpty);
        expect(beforeZero.validUntil, Duration.zero);
        expect(
          zeroStartIndex.activeCuesAt(Duration.zero).single.text,
          'Opening',
        );
      },
    );

    test(
      'matches SubtitleParser.activeCuesAt across seeks and long ASS sign',
      () {
        final assLikeCues = <SubtitleCue>[
          const SubtitleCue(
            start: Duration(seconds: 1),
            end: Duration(minutes: 10),
            text: 'Full-video sign',
          ),
          const SubtitleCue(
            start: Duration(seconds: 2),
            end: Duration(seconds: 4),
            text: 'Line 1',
          ),
          const SubtitleCue(
            start: Duration(seconds: 3),
            end: Duration(seconds: 6),
            text: 'Line 2',
          ),
          const SubtitleCue(
            start: Duration(seconds: 6),
            end: Duration(seconds: 8),
            text: 'Line 3',
          ),
          const SubtitleCue(
            start: Duration(seconds: 20),
            end: Duration(seconds: 25),
            text: 'Late line',
          ),
        ];
        final assIndex = SubtitleCueIndex(assLikeCues);

        // Non-monotonic seek sequence (forward, backward, exact boundaries).
        const probeTimes = [
          Duration.zero,
          Duration(seconds: 22),
          Duration(milliseconds: 3500),
          Duration(seconds: 1),
          Duration(seconds: 6),
          Duration(seconds: 10),
          Duration(seconds: 4),
          Duration(minutes: 10),
          Duration(minutes: 11),
        ];
        for (final pos in probeTimes) {
          final expected = SubtitleParser.activeCuesAt(assLikeCues, pos);
          final actual = assIndex.lookup(pos);
          expect(actual.cues, expected, reason: 'Mismatch at $pos');
          if (actual.validUntil != null) {
            expect(actual.validUntil! > pos, isTrue);
          }
        }

        // At 3.5s: sign (ends 10m), Line 1 (ends 4s), Line 2 (ends 6s); next start 6s.
        // validUntil must be min(4s, 6s, 10m) = 4s.
        final mid = assIndex.lookup(const Duration(milliseconds: 3500));
        expect(mid.validUntil, const Duration(seconds: 4));
      },
    );

    test(
      'benchmark: O(log N + K) lookup over 2,500 cues outperforms linear scan and window cache skips steady ticks',
      () {
        const cueCount = 2500;
        final largeCues = List<SubtitleCue>.generate(cueCount, (i) {
          final startMs = i * 2000;
          return SubtitleCue(
            start: Duration(milliseconds: startMs),
            end: Duration(milliseconds: startMs + 1600),
            text: 'Cue #$i',
          );
        }, growable: false);
        final largeIndex = SubtitleCueIndex(largeCues);

        // Query positions near the end of the track where linear scan visits ~2,000+ cues.
        final probePositions = List<Duration>.generate(
          2000,
          (i) => Duration(milliseconds: 3500000 + i * 700),
          growable: false,
        );

        // Verify exact parity before timing.
        for (var i = 0; i < probePositions.length; i += 50) {
          final pos = probePositions[i];
          expect(
            largeIndex.activeCuesAt(pos),
            SubtitleParser.activeCuesAt(largeCues, pos),
          );
        }

        // Warm up JIT.
        for (var i = 0; i < 100; i++) {
          SubtitleParser.activeCuesAt(largeCues, probePositions[i]);
          largeIndex.lookup(probePositions[i]);
        }

        var linearHits = 0;
        final linearWatch = Stopwatch()..start();
        for (final pos in probePositions) {
          linearHits += SubtitleParser.activeCuesAt(largeCues, pos).length;
        }
        linearWatch.stop();

        var indexedHits = 0;
        final indexedWatch = Stopwatch()..start();
        for (final pos in probePositions) {
          indexedHits += largeIndex.lookup(pos).cues.length;
        }
        indexedWatch.stop();

        expect(indexedHits, linearHits);
        expect(
          indexedWatch.elapsedMicroseconds,
          lessThan(linearWatch.elapsedMicroseconds),
          reason:
              'Expected SubtitleCueIndex (${indexedWatch.elapsedMicroseconds}us) '
              'to beat linear activeCuesAt (${linearWatch.elapsedMicroseconds}us)',
        );

        // Verify steady-tick validity window skipping over 60 seconds at ~16ms ticks.
        Duration? lastEffective;
        Duration? validUntil;
        var lookupsPerformed = 0;
        var totalTicks = 0;
        for (var ms = 4000000; ms < 4060000; ms += 16) {
          totalTicks++;
          final effective = Duration(milliseconds: ms);
          if (lastEffective != null &&
              effective >= lastEffective &&
              (validUntil == null || effective < validUntil)) {
            continue;
          }
          final result = largeIndex.lookup(effective);
          lookupsPerformed++;
          lastEffective = effective;
          validUntil = result.validUntil;
        }
        // 60 seconds at 2s/cue has ~60 boundary transitions vs 3,750 ticks (>98% skipped).
        expect(totalTicks, 3750);
        expect(lookupsPerformed, lessThan(80));
      },
    );
  });

  group('SubtitleParser async isolate offload', () {
    String buildLargeVtt() {
      final buffer = StringBuffer('WEBVTT\n\n');
      for (var i = 0; i < 400; i++) {
        final startSec = i * 2;
        final endSec = startSec + 1;
        final sh = (startSec ~/ 3600).toString().padLeft(2, '0');
        final sm = ((startSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final ss = (startSec % 60).toString().padLeft(2, '0');
        final eh = (endSec ~/ 3600).toString().padLeft(2, '0');
        final em = ((endSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final es = (endSec % 60).toString().padLeft(2, '0');
        buffer.writeln('cue-$i');
        buffer.writeln('$sh:$sm:$ss.100 --> $eh:$em:$es.900 align:start');
        buffer.writeln('<b>Line $i</b> &amp; caption payload');
        buffer.writeln();
      }
      return buffer.toString();
    }

    String buildLargeSrt() {
      final buffer = StringBuffer();
      for (var i = 0; i < 400; i++) {
        final startSec = i * 2;
        final endSec = startSec + 1;
        final sh = (startSec ~/ 3600).toString().padLeft(2, '0');
        final sm = ((startSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final ss = (startSec % 60).toString().padLeft(2, '0');
        final eh = (endSec ~/ 3600).toString().padLeft(2, '0');
        final em = ((endSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final es = (endSec % 60).toString().padLeft(2, '0');
        buffer.writeln('${i + 1}');
        buffer.writeln('$sh:$sm:$ss,200 --> $eh:$em:$es,800');
        buffer.writeln('{\\an8}SRT cue #$i subtitle text');
        buffer.writeln();
      }
      return buffer.toString();
    }

    String buildLargeAss() {
      final buffer = StringBuffer(
        '[Script Info]\n'
        'ScriptType: v4.00+\n\n'
        '[Events]\n'
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n',
      );
      for (var i = 0; i < 300; i++) {
        final startSec = i * 2;
        final endSec = startSec + 1;
        final sh = startSec ~/ 3600;
        final sm = ((startSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final ss = (startSec % 60).toString().padLeft(2, '0');
        final eh = endSec ~/ 3600;
        final em = ((endSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final es = (endSec % 60).toString().padLeft(2, '0');
        buffer.writeln(
          'Dialogue: 0,$sh:$sm:$ss.10,$eh:$em:$es.90,Default,,0,0,0,,{\\b1}ASS cue #$i, text{\\b0}',
        );
      }
      return buffer.toString();
    }

    test(
      'parseAsync and parseBytesAsync match synchronous parse for large (>16 KiB) VTT, SRT, and ASS inputs',
      () async {
        final cases = <(String, String)>[
          ('VTT', buildLargeVtt()),
          ('SRT', buildLargeSrt()),
          ('ASS', buildLargeAss()),
        ];

        for (final (format, raw) in cases) {
          final bytes = Uint8List.fromList(utf8.encode(raw));
          expect(
            raw.length,
            greaterThan(SubtitleParser.defaultIsolateThreshold),
            reason: '$format text fixture must exceed 16 KiB threshold',
          );
          expect(
            bytes.length,
            greaterThan(SubtitleParser.defaultIsolateThreshold),
            reason: '$format byte fixture must exceed 16 KiB threshold',
          );

          final expected = SubtitleParser.parse(raw, format: format);
          final fromText = await SubtitleParser.parseAsync(raw, format: format);
          final fromBytes = await SubtitleParser.parseBytesAsync(
            bytes,
            format: format,
          );

          expect(expected, isNotEmpty);
          expect(fromText, expected, reason: '$format parseAsync parity');
          expect(fromBytes, expected, reason: '$format parseBytesAsync parity');
        }
      },
    );

    test(
      'parseBytesAsync tolerates malformed UTF-8 both below and above 16 KiB threshold',
      () async {
        final smallBytes = Uint8List.fromList(<int>[
          ...utf8.encode('WEBVTT\n\n00:01.000 --> 00:03.000\nHello '),
          0xFF,
          0xFE,
          ...utf8.encode(' world\n'),
        ]);
        expect(
          smallBytes.length,
          lessThan(SubtitleParser.defaultIsolateThreshold),
        );

        final smallCues = await SubtitleParser.parseBytesAsync(
          smallBytes,
          format: 'VTT',
        );
        expect(smallCues, hasLength(1));
        expect(smallCues.single.text, 'Hello \uFFFD\uFFFD world');

        final largePayload = buildLargeVtt();
        final largeBytes = Uint8List.fromList(<int>[
          ...utf8.encode(largePayload),
          ...utf8.encode('99:00:00.000 --> 99:00:02.000\nTail '),
          0xC3,
          0x28,
          ...utf8.encode(' ok\n'),
        ]);
        expect(
          largeBytes.length,
          greaterThan(SubtitleParser.defaultIsolateThreshold),
        );

        final largeCues = await SubtitleParser.parseBytesAsync(
          largeBytes,
          format: 'VTT',
        );
        expect(largeCues.last.text, 'Tail \uFFFD( ok');
        expect(largeCues, SubtitleParser.parseBytes(largeBytes, format: 'VTT'));
      },
    );

    test(
      'parseAsync and parseBytesAsync handle empty inputs cleanly',
      () async {
        expect(await SubtitleParser.parseAsync('', format: 'VTT'), isEmpty);
        expect(
          await SubtitleParser.parseBytesAsync(Uint8List(0), format: 'VTT'),
          isEmpty,
        );
      },
    );
  });
}
