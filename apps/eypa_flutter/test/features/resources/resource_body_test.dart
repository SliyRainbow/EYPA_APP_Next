import 'dart:async';

import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import '../../support/ui_dependencies.dart';

String _buildLargeChapterHtml({required String marker, int repeatCount = 80}) {
  final buffer = StringBuffer()
    ..write('<p>$marker 开头 [g=经典/aini.gif] ')
    ..write('<a href="https://example.com/chapters/$marker">')
    ..write('https://example.com/chapters/$marker</a></p>')
    ..write('<script>alert("xss-$marker")</script>')
    ..write('<style>.evil { display: none; }</style>')
    ..write('<iframe src="https://evil.example/embed"></iframe>')
    ..write('<form><input type="text"></form>')
    ..write('<code>[g=经典/aini.gif]</code>');
  for (var i = 0; i < repeatCount; i++) {
    buffer.write(
      '<p>第 $i 段正文内容（$marker），包含长文本以超过隔离阈值并验证异步清洗一致性。'
      '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"></p>',
    );
  }
  buffer.write('<p>$marker 结尾</p>');
  return buffer.toString();
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxAttempts = 50,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void main() {
  test(
    'sanitizeHtmlSync and sanitizeHtmlAsync produce identical output below and above threshold',
    () async {
      const smallHtml =
          '<p>短文 [g=经典/aini.gif] '
          '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"> '
          '<a href="https://example.com/a/b">https://example.com/a/b</a> '
          '<a href="https://example.com/keep">保留标题</a></p>'
          '<script>window.evil = 1;</script>'
          '<style>body{}</style>'
          '<iframe src="https://evil.example"></iframe>'
          '<object data="x"></object><embed src="y"><form></form>'
          '<code>[g=经典/aini.gif]</code>'
          '<pre>[g=小马/aj.gif]</pre>';

      expect(smallHtml.length, lessThan(htmlSanitizeIsolateThreshold));
      final syncSmall = ResourceBody.sanitizeHtmlSync(smallHtml);
      final asyncSmall = await ResourceBody.sanitizeHtmlAsync(smallHtml);
      expect(asyncSmall, equals(syncSmall));
      expect(syncSmall, isNot(contains('<script')));
      expect(syncSmall, isNot(contains('<style')));
      expect(syncSmall, isNot(contains('<iframe')));
      expect(syncSmall, isNot(contains('<object')));
      expect(syncSmall, isNot(contains('<embed')));
      expect(syncSmall, isNot(contains('<form')));
      expect(syncSmall, contains('>example.com</a>'));
      expect(syncSmall, contains('>保留标题</a>'));
      expect(
        syncSmall,
        contains('data-eypa-smiley="assets/smilies/classic/aini.gif"'),
      );
      expect(
        syncSmall,
        contains('data-eypa-smiley="assets/smilies/classic/weixiao.gif"'),
      );
      expect(syncSmall, contains('<code>[g=经典/aini.gif]</code>'));
      expect(syncSmall, contains('<pre>[g=小马/aj.gif]</pre>'));

      final largeHtml = _buildLargeChapterHtml(
        marker: 'PARITY',
        repeatCount: 60,
      );
      expect(
        largeHtml.length,
        greaterThanOrEqualTo(htmlSanitizeIsolateThreshold),
      );
      final syncLarge = ResourceBody.sanitizeHtmlSync(largeHtml);
      final asyncLarge = await ResourceBody.sanitizeHtmlAsync(largeHtml);
      expect(asyncLarge, equals(syncLarge));
      expect(asyncLarge, isNot(contains('<script')));
      expect(asyncLarge, isNot(contains('<iframe')));
      expect(asyncLarge, contains('>example.com</a>'));
      expect(
        asyncLarge,
        contains('data-eypa-smiley="assets/smilies/classic/aini.gif"'),
      );
      expect(asyncLarge, contains('<code>[g=经典/aini.gif]</code>'));
    },
  );

  testWidgets(
    'small payloads render synchronously on first frame without flicker',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      const smallHtml = '<p>同步首帧渲染内容</p><script>bad()</script>';
      expect(smallHtml.length, lessThan(htmlSanitizeIsolateThreshold));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ResourceBody(content: smallHtml, images: deps.images),
          ),
        ),
      );

      // Rendered immediately on the very first frame without any async pump.
      expect(find.byType(HtmlWidget), findsOneWidget);
      expect(
        find.textContaining('同步首帧渲染内容', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('bad()', findRichText: true), findsNothing);
    },
  );

  testWidgets(
    'rapid chapter updates discard stale async sanitization results and dispose safely',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      final chapterA = _buildLargeChapterHtml(marker: 'CHAPTER_A');
      final chapterB = _buildLargeChapterHtml(marker: 'CHAPTER_B');
      const chapterC = '<p>SMALL_CHAPTER_C</p>';
      expect(
        chapterA.length,
        greaterThanOrEqualTo(htmlSanitizeIsolateThreshold),
      );
      expect(
        chapterB.length,
        greaterThanOrEqualTo(htmlSanitizeIsolateThreshold),
      );
      expect(chapterC.length, lessThan(htmlSanitizeIsolateThreshold));

      final completerA = Completer<String>();
      final completerB = Completer<String>();
      final completerD = Completer<String>();

      Future<String> fakeSanitize(String raw) {
        if (raw.contains('CHAPTER_A')) return completerA.future;
        if (raw.contains('CHAPTER_B')) return completerB.future;
        if (raw.contains('CHAPTER_D')) return completerD.future;
        return Future.value(ResourceBody.sanitizeHtmlSync(raw));
      }

      Widget buildHost(String content) => MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ResourceBody(
              content: content,
              images: deps.images,
              sanitizeAsync: fakeSanitize,
            ),
          ),
        ),
      );

      // 1. Mount chapter A (in-flight async).
      await tester.pumpWidget(buildHost(chapterA));
      expect(find.byType(HtmlWidget), findsNothing);

      // 2. Rapidly switch to chapter B before A finishes.
      await tester.pumpWidget(buildHost(chapterB));
      expect(find.byType(HtmlWidget), findsNothing);

      // 3. Chapter B finishes first -> renders B.
      completerB.complete('<p>SANITIZED_CHAPTER_B</p>');
      await tester.pump();
      expect(
        find.textContaining('SANITIZED_CHAPTER_B', findRichText: true),
        findsOneWidget,
      );

      // 4. Stale chapter A completes late -> must be discarded by generation counter.
      completerA.complete('<p>SANITIZED_CHAPTER_A</p>');
      await tester.pump();
      expect(
        find.textContaining('SANITIZED_CHAPTER_B', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('SANITIZED_CHAPTER_A', findRichText: true),
        findsNothing,
      );

      // 5. Switch to large chapter D (in-flight), then immediately to small sync chapter C.
      final chapterD = _buildLargeChapterHtml(marker: 'CHAPTER_D');
      await tester.pumpWidget(buildHost(chapterD));
      expect(find.byType(HtmlWidget), findsNothing);

      await tester.pumpWidget(buildHost(chapterC));
      expect(
        find.textContaining('SMALL_CHAPTER_C', findRichText: true),
        findsOneWidget,
      );

      // Late completion of chapter D must be discarded.
      completerD.complete('<p>SANITIZED_CHAPTER_D</p>');
      await tester.pump();
      expect(
        find.textContaining('SMALL_CHAPTER_C', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('SANITIZED_CHAPTER_D', findRichText: true),
        findsNothing,
      );

      // 6. Start a new async sanitization, then unmount before completion -> no exception.
      final completerUnmount = Completer<String>();
      final chapterE = _buildLargeChapterHtml(marker: 'CHAPTER_E');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ResourceBody(
              content: chapterE,
              images: deps.images,
              sanitizeAsync: (_) => completerUnmount.future,
            ),
          ),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      completerUnmount.complete('<p>LATE_AFTER_DISPOSE</p>');
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'large HTML chapter offloads sanitization to isolate without blocking initial frame (box and sliver)',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      // ~15KB+ chapter with scripts, naked URLs, and smilies.
      final largeChapter = _buildLargeChapterHtml(
        marker: 'LARGE_ISOLATE',
        repeatCount: 140,
      );
      expect(
        largeChapter.length,
        greaterThanOrEqualTo(htmlSanitizeIsolateThreshold),
      );

      final sw = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                ResourceBody(
                  content: largeChapter,
                  images: deps.images,
                  asSliver: true,
                ),
              ],
            ),
          ),
        ),
      );
      sw.stop();

      // First frame renders the sliver placeholder immediately without
      // synchronously sanitizing or building HtmlWidget on the UI isolate.
      expect(find.byType(HtmlWidget), findsNothing);
      expect(sw.elapsedMilliseconds, lessThan(2000));

      // Wait for real compute() isolate sanitization (and HtmlWidget async build) to finish.
      final startText = find.textContaining(
        'LARGE_ISOLATE 开头',
        findRichText: true,
      );
      await _pumpUntilFound(tester, startText);
      expect(find.byType(HtmlWidget), findsOneWidget);
      expect(startText, findsOneWidget);
      expect(find.textContaining('alert(', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'caches customStylesBuilder, customWidgetBuilder, and onTapUrl across parent rebuilds and invalidates on theme change',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      const content =
          '<blockquote><p>引用正文</p></blockquote>'
          '<div data-hide-locked="signin"></div>';

      Widget buildHost({
        required ThemeData theme,
        required TextStyle textStyle,
      }) => MaterialApp(
        theme: theme,
        home: Scaffold(
          body: ResourceBody(
            content: content,
            images: deps.images,
            textStyle: textStyle,
          ),
        ),
      );

      final lightTheme = AppTheme.light();
      await tester.pumpWidget(
        buildHost(theme: lightTheme, textStyle: const TextStyle(fontSize: 16)),
      );

      final firstHtml = tester.widget<HtmlWidget>(find.byType(HtmlWidget));
      final firstStylesBuilder = firstHtml.customStylesBuilder;
      final firstWidgetBuilder = firstHtml.customWidgetBuilder;
      final firstOnTapUrl = firstHtml.onTapUrl;
      expect(firstStylesBuilder, isNotNull);
      expect(firstWidgetBuilder, isNotNull);
      expect(firstOnTapUrl, isNotNull);

      // Rebuild with a different textStyle (e.g. reader font size tweak) and
      // identical theme + images -> all three cached handlers stay identical.
      await tester.pumpWidget(
        buildHost(theme: lightTheme, textStyle: const TextStyle(fontSize: 20)),
      );

      final rebuiltHtml = tester.widget<HtmlWidget>(find.byType(HtmlWidget));
      expect(
        identical(rebuiltHtml.customStylesBuilder, firstStylesBuilder),
        isTrue,
      );
      expect(
        identical(rebuiltHtml.customWidgetBuilder, firstWidgetBuilder),
        isTrue,
      );
      expect(identical(rebuiltHtml.onTapUrl, firstOnTapUrl), isTrue);

      // Change theme colors -> customStylesBuilder and customWidgetBuilder
      // invalidate and refresh, while onTapUrl remains stable.
      final darkTheme = AppTheme.dark();
      await tester.pumpWidget(
        buildHost(theme: darkTheme, textStyle: const TextStyle(fontSize: 20)),
      );
      await tester.pumpAndSettle();

      final darkHtml = tester.widget<HtmlWidget>(find.byType(HtmlWidget));
      expect(
        identical(darkHtml.customStylesBuilder, firstStylesBuilder),
        isFalse,
      );
      expect(
        identical(darkHtml.customWidgetBuilder, firstWidgetBuilder),
        isFalse,
      );
      expect(identical(darkHtml.onTapUrl, firstOnTapUrl), isTrue);
    },
  );
}
