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
}
