import 'dart:io';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_html_images.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_smiley_catalog.dart';
import 'package:eypa/data/next/next_smilies.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import '../support/next_fixture.dart';

({String text, List<String> images}) _baselineExtractCommentContent(
  dynamic rawHtml,
) {
  final source = '${rawHtml ?? ''}';
  if (source.isEmpty) return (text: '', images: const <String>[]);
  final fragment = html.parseFragment(source);
  nextReplaceHtmlSmileyImages(fragment);
  final images = extractNextHtmlImageUrls(fragment);
  for (final br in fragment.querySelectorAll('br')) {
    br.replaceWith(html.parseFragment('\n'));
  }
  return (text: (fragment.text ?? '').trim(), images: images);
}

void main() {
  test('all catalog entries resolve to bundled files and canonical codes', () {
    expect(nextSmileyCategories.map((c) => c.name), ['经典', '小马']);
    expect(nextSmileyCategories.expand((c) => c.items), hasLength(298));
    for (final group in nextSmileyCategories) {
      for (final smiley in group.items) {
        expect(File(smiley.asset).existsSync(), isTrue, reason: smiley.asset);
        expect(nextMessageParts(smiley.code).single, isA<MessageSmiley>());
      }
    }
  });
  test(
    'mixed text, canonical codes and website history aliases keep their text identity',
    () {
      const text = '你好[g=经典/weixiao.gif]🙂[小马/aj.gif][经典/fs1.gif]';
      final parts = nextMessageParts(text);
      expect(parts.map((p) => p.text).join(), text);
      expect(parts.whereType<MessageSmiley>(), hasLength(3));
      expect(
        parts.whereType<MessageSmiley>().last.smiley.asset,
        endsWith('fluttershy.png'),
      );
      expect(nextMessagePreview(text), '你好[表情]🙂[表情][表情]');
      for (final token in [
        '[g=../secret]',
        '[g=经典/../../secret.gif]',
        '[g=经典/https://evil.example/x.gif]',
        '[天气/心情]',
      ]) {
        expect(nextMessageParts(token).whereType<MessageSmiley>(), isEmpty);
        expect(nextMessagePreview(token), token);
      }
    },
  );
  test(
    'history decodes escaped text and smileys and preserves them on read updates',
    () async {
      final fixture = NextFixture(
        (_) => {
          'list': [
            {
              'id': '1',
              'senderId': '1',
              'content': '&lt;3 &amp; [g=经典/weixiao.gif]',
              'status': 1,
            },
          ],
          'hasMore': false,
        },
      );
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'fixture');
      final repository = NextMessageRepository(fixture.client);
      addTearDown(repository.dispose);
      final message = (await repository.conversation(2, 1)).items.single;
      expect(message.text, '<3 & [g=经典/weixiao.gif]');
      expect(message.parts.whereType<MessageSmiley>(), hasLength(1));
      expect(message.read.parts, same(message.parts));
    },
  );

  test(
    'nextReplaceHtmlSmileyImages decodes valid smiley images, removes malformed URIs, and keeps other images',
    () {
      final fragment = html.parseFragment(
        '<p>hi '
        '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif">'
        '<img src="/smilies/%E0%A4%A/broken.gif">'
        '<img src="/smilies/%ZZ/invalid.gif">'
        '<img src="/smilies/%E5%B0%8F%E9%A9%AC/aj.gif">'
        '<img src="/uploads/photo.png" alt="keep">'
        '<img src="/smilies/经典/weixiao.gif?v=1">'
        '</p>',
      );
      nextReplaceHtmlSmileyImages(fragment);
      expect(fragment.text, 'hi [g=经典/weixiao.gif][g=小马/aj.gif]');
      final remainingSrcs = fragment
          .querySelectorAll('img[src]')
          .map((img) => img.attributes['src'])
          .toList();
      expect(remainingSrcs, [
        '/uploads/photo.png',
        '/smilies/经典/weixiao.gif?v=1',
      ]);
    },
  );

  test(
    'NextCommentRepository and NextCommunityRepository reuse smiley extraction while keeping their own HTML normalization',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path.endsWith('/comments')) {
          return {
            'items': [
              {
                'id': '11',
                'author': 'Alice',
                'contentHtml':
                    '第一行<br><img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"><img src="/smilies/%ZZ/bad.gif">第二行',
                'createdAt': '2026-01-01T00:00:00Z',
              },
            ],
            'hasMore': false,
          };
        }
        return {
          'id': '22',
          'title': '测试帖子',
          'accessible': true,
          'contentHtml':
              '<p>段落一<br><img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"></p>'
              '<p>段落二<img src="/smilies/%E0%A4%A/bad.gif"></p>',
          'createdAt': '2026-01-01T00:00:00Z',
        };
      });
      addTearDown(fixture.dispose);
      final commentRepo = NextCommentRepository(fixture.client);
      final comment = (await commentRepo.page(1, 1)).items.single;
      expect(comment.text, '第一行\n[g=经典/weixiao.gif]第二行');
      expect(comment.parts.whereType<MessageSmiley>(), hasLength(1));

      final communityRepo = NextCommunityRepository(fixture.client);
      final post = await communityRepo.detail(22);
      expect(post.editableText, '段落一\n[g=经典/weixiao.gif]\n\n段落二');
    },
  );

  test(
    'page, searchTopics, favoriteTopics, and copyWith defer editableText HTML parsing and memoize across copies',
    () async {
      const sampleHtml =
          '<p>段落一<br><img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"></p>'
          '<p>段落二<img src="/smilies/%E0%A4%A/bad.gif"></p>';
      const expectedText = '段落一\n[g=经典/weixiao.gif]\n\n段落二';

      Map<String, Object?> topicJson(
        int id, {
        String contentHtml = sampleHtml,
      }) => {
        'id': '$id',
        'title': '帖子 $id',
        'accessible': true,
        'contentHtml': contentHtml,
        'favoriteCount': 3,
        'createdAt': '2026-01-01T00:00:00Z',
      };

      final fixture = NextFixture((request) {
        final path = request.url.path;
        if (path == '/api/v1/forum/topics') {
          return cursorPage([
            topicJson(1),
            topicJson(2, contentHtml: '   \n\t  '),
          ]);
        }
        if (path == '/api/v1/search/result') {
          return numbered([topicJson(3)]);
        }
        if (path == '/api/v1/forum/topics/favorites') {
          return cursorPage([topicJson(4)]);
        }
        if (path == '/api/v1/forum/topics/5') {
          return topicJson(5);
        }
        throw StateError('Unexpected path: $path');
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'fixture');

      var parseCalls = 0;
      final repo = NextCommunityRepository(
        fixture.client,
        editablePlainText: (rawHtml) {
          parseCalls++;
          return NextCommunityRepository.parseEditablePlainText(rawHtml);
        },
      );

      final feedPage = await repo.page(1);
      final searchPage = await repo.searchTopics(1, '测试');
      final favoritePage = await repo.favoriteTopics(1);
      final detailPost = await repo.detail(5);

      // Decoding feed, search, favorites (which internally calls copyWith), and detail
      // must not eagerly parse HTML for editableText.
      expect(parseCalls, 0);

      // Blank/whitespace-only HTML returns '' without allocating or invoking the parser.
      final blankPost = feedPage.items[1];
      expect(blankPost.editableText, '');
      expect(blankPost.copyWith(solved: true).editableText, '');
      expect(parseCalls, 0);

      // copyWith() must not trigger HTML parsing.
      final feedPost = feedPage.items.first;
      final feedCopy = feedPost.copyWith(
        favorite: const CommunityFavoriteState(true, 4),
      );
      expect(parseCalls, 0);

      // Reading editableText on the copy parses once; subsequent reads on the copy
      // and the original reuse the memoized result.
      expect(feedCopy.editableText, expectedText);
      expect(parseCalls, 1);
      expect(feedCopy.editableText, expectedText);
      expect(feedPost.editableText, expectedText);
      expect(feedPost.copyWith(solved: true).editableText, expectedText);
      expect(parseCalls, 1);

      // Search, favorite, and detail items each resolve identically on demand.
      expect(searchPage.items.single.editableText, expectedText);
      expect(parseCalls, 2);
      expect(favoritePage.items.single.editableText, expectedText);
      expect(parseCalls, 3);
      expect(detailPost.editableText, expectedText);
      expect(parseCalls, 4);

      // Const CommunityPost with explicit editableText remains compatible.
      const staticPost = CommunityPost(
        id: 99,
        title: '静态帖子',
        author: '作者',
        avatar: '',
        body: '<p>正文</p>',
        editableText: '预设正文',
        plate: '广场',
        date: '2026-01-01',
      );
      expect(staticPost.editableText, '预设正文');
      expect(staticPost.copyWith(solved: true).editableText, '预设正文');
    },
  );

  test(
    '20-item HTML page decode benchmark defers editableText parsing until read',
    () async {
      final items = List.generate(
        20,
        (index) => {
          'id': '${index + 1}',
          'title': '社区帖子 ${index + 1}',
          'accessible': true,
          'contentHtml':
              '<p>第 ${index + 1} 篇第一段<br>'
              '包含表情 <img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"> '
              '与文本内容。</p>'
              '<p>第二段继续讨论 Flutter 列表解码性能 '
              '<img src="/smilies/%E5%B0%8F%E9%A9%AC/aj.gif">。</p>',
          'createdAt': '2026-01-01T00:00:00Z',
        },
      );

      final fixture = NextFixture((_) => cursorPage(items));
      addTearDown(fixture.dispose);

      var lazyParseCalls = 0;
      final lazyRepo = NextCommunityRepository(
        fixture.client,
        editablePlainText: (rawHtml) {
          lazyParseCalls++;
          return NextCommunityRepository.parseEditablePlainText(rawHtml);
        },
      );

      final lazyWatch = Stopwatch()..start();
      final lazySlice = await lazyRepo.page(1);
      lazyWatch.stop();

      expect(lazySlice.items, hasLength(20));
      expect(lazyParseCalls, 0);

      final eagerWatch = Stopwatch()..start();
      final resolvedTexts = [
        for (final post in lazySlice.items) post.editableText,
      ];
      eagerWatch.stop();

      expect(lazyParseCalls, 20);
      expect(
        resolvedTexts.first,
        '第 1 篇第一段\n包含表情 [g=经典/weixiao.gif] 与文本内容。\n\n'
        '第二段继续讨论 Flutter 列表解码性能 [g=小马/aj.gif]。',
      );
      expect(
        resolvedTexts.last,
        '第 20 篇第一段\n包含表情 [g=经典/weixiao.gif] 与文本内容。\n\n'
        '第二段继续讨论 Flutter 列表解码性能 [g=小马/aj.gif]。',
      );
      // Reading a second time hits the memoized cache with zero extra parses.
      for (var i = 0; i < lazySlice.items.length; i++) {
        expect(lazySlice.items[i].editableText, resolvedTexts[i]);
      }
      expect(lazyParseCalls, 20);
      expect(lazyWatch.elapsedMicroseconds, greaterThanOrEqualTo(0));
      expect(eagerWatch.elapsedMicroseconds, greaterThanOrEqualTo(0));
    },
  );

  test(
    'NextCommentRepository.extractCommentContent matches baseline across plain text, entities, control chars, tags, smilies, and inline images',
    () {
      final cases = <Object?>[
        null,
        '',
        '   ',
        '  \n\t  ',
        0,
        42,
        true,
        'plain ascii comment 123',
        '  leading and trailing whitespace  ',
        '小马宝莉：友谊是魔法！',
        'punctuation > "quotes" \'single\' / \\ [] {} () !@#%^*_+-=;:,.?',
        'emoji 🦄✨🎉 and surrogate pair 𝄞',
        'line1\nline2\tindented',
        'literal /smilies/经典/weixiao.gif without angle brackets',
        'Tom &amp; Jerry',
        '1 &lt; 2 &gt; 0 &quot;ok&quot; &#39;yes&#39;',
        'numeric hex &#x1F600; and dec &#169; and nbsp &nbsp; end',
        'bare ampersand A & B &unknown;',
        '&lt;br&gt; and &lt;img src="https://example.com/a.png"&gt;',
        'windows\r\nnewline\r\nsecond',
        'classic\rcarriage\rreturn',
        'mixed\r\nline1\nline2\rline3',
        '\u0000',
        'before\u0000after',
        '  &amp; spaced\r\nwith\u0000control  ',
        '<p>简单段落评论</p>',
        '<p>第一段</p><p>第二段</p>',
        '<div><b>bold</b> and <i>italic</i> &amp; text</div>',
        '<p>a<br>b<BR/>c<Br />d<br/>e</p>',
        'line1<br>line2<br>line3<br>line4<br>line5',
        '<p>表情 <img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"> '
            '<img src="/smilies/%E0%A4%A/broken.gif">'
            '<img src="/smilies/%ZZ/invalid.gif">'
            '<img src="/smilies/%E5%B0%8F%E9%A9%AC/aj.gif">'
            '<img src="/smilies/经典/weixiao.gif?v=1"></p>',
        '<p>配图<img src="https://cdn.example.com/a.png"></p>'
            '<p><IMG SRC="/api/v1/media/photo-1.webp" alt="p"></p>',
        '<p>混合<br>'
            '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif">'
            '<img src="https://cdn.example.com/pic1.jpg">'
            '<img src="javascript:alert(1)">'
            '<img src="//evil.example/a.png">'
            '<img src="/api/v1/media/../secret.png">'
            '<IMG SRC="https://cdn.example.com/pic2.png">'
            '<BR/>结尾 &amp; 换行\r\n\u0000</p>',
      ];

      for (final input in cases) {
        final actual = NextCommentRepository.extractCommentContent(input);
        final expected = _baselineExtractCommentContent(input);
        expect(
          actual.text,
          expected.text,
          reason: 'text mismatch for input: ${input.runtimeType} "$input"',
        );
        expect(
          actual.images,
          expected.images,
          reason: 'images mismatch for input: ${input.runtimeType} "$input"',
        );
      }

      // Verify exact parity for every single ASCII code unit 0x00..0x7F.
      for (var code = 0; code < 0x80; code++) {
        final ch = String.fromCharCode(code);
        final wrapped = 'a${ch}b';
        for (final sample in [ch, wrapped]) {
          final actual = NextCommentRepository.extractCommentContent(sample);
          final expected = _baselineExtractCommentContent(sample);
          expect(
            actual.text,
            expected.text,
            reason:
                'text mismatch for ASCII code unit 0x${code.toRadixString(16)}',
          );
          expect(
            actual.images,
            expected.images,
            reason:
                'images mismatch for ASCII code unit 0x${code.toRadixString(16)}',
          );
        }
      }

      // Spot-check expected extracted inline images and smiley shortcodes.
      final mixed = NextCommentRepository.extractCommentContent(
        '<p>你好<BR/>'
        '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif">'
        '<IMG SRC="https://cdn.example.com/1.png">'
        '<img src="/api/v1/media/2.webp">'
        '<img src="javascript:alert(1)">'
        '</p>',
      );
      expect(mixed.text, '你好\n[g=经典/weixiao.gif]');
      expect(mixed.images, [
        'https://cdn.example.com/1.png',
        '/api/v1/media/2.webp',
      ]);
    },
  );

  test(
    'NextCommentRepository.extractCommentContent microbenchmark improves plain-text and multi-<br> comment batches',
    () {
      final plainBatch = List<String>.generate(
        500,
        (i) => '  第 ${i + 1} 条纯文本评论：画风太赞了！Twilight Sparkle #${i % 41}  ',
        growable: false,
      );
      final multiBrBatch = List<String>.generate(
        200,
        (i) => '<p>第 ${i + 1} 条多行评论<br>第二行内容<br>第三行内容<BR/>第四行内容<br>第五行内容</p>',
        growable: false,
      );

      // Warm up both paths so JIT compilation does not skew timings.
      var sink = 0;
      for (var w = 0; w < 3; w++) {
        for (final s in plainBatch) {
          sink += NextCommentRepository.extractCommentContent(s).text.length;
          sink += _baselineExtractCommentContent(s).text.length;
        }
        for (final s in multiBrBatch) {
          sink += NextCommentRepository.extractCommentContent(s).text.length;
          sink += _baselineExtractCommentContent(s).text.length;
        }
      }

      const plainIterations = 10;
      final plainFastSw = Stopwatch()..start();
      for (var i = 0; i < plainIterations; i++) {
        for (final s in plainBatch) {
          sink += NextCommentRepository.extractCommentContent(s).text.length;
        }
      }
      plainFastSw.stop();

      final plainBaselineSw = Stopwatch()..start();
      for (var i = 0; i < plainIterations; i++) {
        for (final s in plainBatch) {
          sink += _baselineExtractCommentContent(s).text.length;
        }
      }
      plainBaselineSw.stop();

      const brIterations = 5;
      final brFastSw = Stopwatch()..start();
      for (var i = 0; i < brIterations; i++) {
        for (final s in multiBrBatch) {
          sink += NextCommentRepository.extractCommentContent(s).text.length;
        }
      }
      brFastSw.stop();

      final brBaselineSw = Stopwatch()..start();
      for (var i = 0; i < brIterations; i++) {
        for (final s in multiBrBatch) {
          sink += _baselineExtractCommentContent(s).text.length;
        }
      }
      brBaselineSw.stop();

      expect(sink, greaterThan(0));
      expect(
        plainFastSw.elapsedMicroseconds * 5,
        lessThan(plainBaselineSw.elapsedMicroseconds),
        reason:
            'Expected plain-text fast path (${plainFastSw.elapsedMicroseconds}us) '
            'to be at least 5x faster than baseline '
            '(${plainBaselineSw.elapsedMicroseconds}us)',
      );
      expect(
        brFastSw.elapsedMicroseconds,
        lessThan(brBaselineSw.elapsedMicroseconds),
        reason:
            'Expected multi-<br> fast path (${brFastSw.elapsedMicroseconds}us) '
            'to be faster than baseline (${brBaselineSw.elapsedMicroseconds}us)',
      );
    },
  );

  test(
    'nextExpandHtmlSmilies skips html.parseFragment for bracket-only text like [1] or [转载]',
    () {
      // Unclosed tags would be normalized to closed tags if html.parseFragment ran.
      const cases = [
        '<p>注释 [1] 参考资料',
        '<p>[转载] 原文链接 [2026]',
        'plain [bracket] text without slash',
        '<div>[a][b][c]',
      ];
      for (final raw in cases) {
        final result = nextExpandHtmlSmilies(raw);
        expect(
          identical(result, raw),
          isTrue,
          reason: 'Expected fast-path identity return for "$raw"',
        );
      }
    },
  );

  test(
    'nextExpandHtmlSmilies expands multiple and adjacent smilies in a single pass while preserving entities and siblings',
    () {
      const raw =
          '<p>a &lt; b [g=经典/aini.gif][g=小马/aj.gif] c &amp; d '
          '<b>[经典/fs1.gif]</b> '
          '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif">'
          '[unknown/none.gif]</p>';
      final expanded = nextExpandHtmlSmilies(raw);
      expect(
        expanded,
        '<p>a &lt; b '
        '<img data-eypa-smiley="assets/smilies/classic/aini.gif" alt="aini.gif">'
        '<img data-eypa-smiley="assets/smilies/pony/aj.gif" alt="aj.gif">'
        ' c &amp; d '
        '<b><img data-eypa-smiley="assets/smilies/pony/fluttershy.png" alt="fluttershy.png"></b> '
        '<img data-eypa-smiley="assets/smilies/classic/weixiao.gif" alt="weixiao.gif">'
        '[unknown/none.gif]</p>',
      );
    },
  );

  test(
    'expandSmiliesInFragment preserves pre, code, script, and style contents untouched',
    () {
      final fragment = html.parseFragment(
        '<p>[g=经典/aini.gif]</p>'
        '<pre>[g=经典/aini.gif]<span>[g=小马/aj.gif]</span></pre>'
        '<code>[g=经典/weixiao.gif]</code>'
        '<script>const s = "[g=经典/aini.gif]";</script>'
        '<style>/* [g=经典/aini.gif] */</style>',
      );
      expandSmiliesInFragment(fragment);
      final out = fragment.outerHtml;
      expect(
        out,
        contains(
          '<p><img data-eypa-smiley="assets/smilies/classic/aini.gif" alt="aini.gif"></p>',
        ),
      );
      expect(
        out,
        contains('<pre>[g=经典/aini.gif]<span>[g=小马/aj.gif]</span></pre>'),
      );
      expect(out, contains('<code>[g=经典/weixiao.gif]</code>'));
      expect(out, contains('<script>const s = "[g=经典/aini.gif]";</script>'));
      expect(out, contains('<style>/* [g=经典/aini.gif] */</style>'));
    },
  );

  test(
    'NextCommunityRepository list decoding skips eager smiley HTML expansion',
    () async {
      const rawHtml =
          '<p>[转载] 正文 [g=经典/aini.gif] '
          '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"></p>';
      final fixture = NextFixture(
        (_) => cursorPage([
          {
            'id': '101',
            'title': '测试列表帖子',
            'accessible': true,
            'contentHtml': rawHtml,
            'createdAt': '2026-01-01T00:00:00Z',
          },
        ]),
      );
      addTearDown(fixture.dispose);
      final repo = NextCommunityRepository(fixture.client);
      final slice = await repo.page(1);
      expect(slice.items.single.body, rawHtml);
      expect(slice.items.single.body, isNot(contains('data-eypa-smiley')));
    },
  );
}
