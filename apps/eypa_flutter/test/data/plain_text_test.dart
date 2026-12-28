import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/data/next/next_response.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import '../support/next_fixture.dart';

String _baselinePlainText(dynamic value) =>
    html.parseFragment('${value ?? ''}').text ?? '';

void main() {
  test(
    'plainText matches html.parseFragment across plain text, HTML, entities and control characters',
    () {
      final cases = <Object?>[
        null,
        '',
        '   ',
        0,
        42,
        -3.14,
        true,
        false,
        'plain ascii text 123',
        '小马宝莉：友谊是魔法！',
        'punctuation > "quotes" \'single\' / \\ [] {} () !@#%^*_+-=;:,.?',
        'emoji 🦄✨🎉 and surrogate pair 𝄞',
        'line1\nline2\tindented',
        '<b>bold</b> and <i>italic</i>',
        '<div class="x">nested <span>content</span></div>',
        'unclosed <tag without end',
        'comment <!-- hidden --> visible',
        'Tom &amp; Jerry',
        '1 &lt; 2 &gt; 0 &quot;ok&quot; &#39;yes&#39;',
        'numeric hex &#x1F600; and dec &#169; and nbsp &nbsp; end',
        'bare ampersand A & B &unknown;',
        'windows\r\nnewline\r\nsecond',
        'classic\rcarriage\rreturn',
        'mixed\r\nline1\nline2\rline3',
        '\u0000',
        'before\u0000after',
        '<b>tag</b> &amp; crlf\r\nand null\u0000end',
      ];

      for (final input in cases) {
        expect(
          plainText(input),
          _baselinePlainText(input),
          reason: 'mismatch for input: ${input.runtimeType} "$input"',
        );
      }

      // Verify exact parity for every single ASCII code unit 0x00..0x7F.
      for (var code = 0; code < 0x80; code++) {
        final ch = String.fromCharCode(code);
        final wrapped = 'a${ch}b';
        expect(
          plainText(ch),
          _baselinePlainText(ch),
          reason:
              'mismatch for single ASCII code unit 0x${code.toRadixString(16)}',
        );
        expect(
          plainText(wrapped),
          _baselinePlainText(wrapped),
          reason:
              'mismatch for wrapped ASCII code unit 0x${code.toRadixString(16)}',
        );
      }
    },
  );

  test(
    'searchSuggestions decodes HTML, trims whitespace and drops empty entries',
    () async {
      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/commerce/storefront/suggest');
        expect(request.url.queryParameters['keyword'], '小马');
        return [
          '  小马公仔  ',
          '<b>限定</b> &amp; 徽章',
          '   ',
          null,
          '',
          '<span>   </span>',
          123,
        ];
      });
      addTearDown(fixture.dispose);

      final repository = NextCommerceRepository(fixture.client);
      final suggestions = await repository.searchSuggestions('  小马  ');
      expect(suggestions, ['小马公仔', '限定 & 徽章', '123']);
    },
  );

  test(
    'plainText decodes 2,000 plain danmaku strings at least 5x faster than html.parseFragment',
    () {
      final danmaku = List<String>.generate(
        2000,
        (i) => '第 ${i + 1} 条弹幕：前方高能预警！Twilight Sparkle 233333 #${i % 97}',
        growable: false,
      );

      // Warm up both paths so JIT compilation does not skew timings.
      var sink = 0;
      for (var w = 0; w < 3; w++) {
        for (final s in danmaku) {
          sink += plainText(s).length;
          sink += _baselinePlainText(s).length;
        }
      }

      const iterations = 10;
      final fastSw = Stopwatch()..start();
      for (var i = 0; i < iterations; i++) {
        for (final s in danmaku) {
          sink += plainText(s).length;
        }
      }
      fastSw.stop();

      final baselineSw = Stopwatch()..start();
      for (var i = 0; i < iterations; i++) {
        for (final s in danmaku) {
          sink += _baselinePlainText(s).length;
        }
      }
      baselineSw.stop();

      expect(sink, greaterThan(0));
      expect(
        fastSw.elapsedMicroseconds * 5,
        lessThan(baselineSw.elapsedMicroseconds),
        reason:
            'Expected plainText fast path (${fastSw.elapsedMicroseconds}us) '
            'to be at least 5x faster than html.parseFragment '
            '(${baselineSw.elapsedMicroseconds}us)',
      );
    },
  );
}
