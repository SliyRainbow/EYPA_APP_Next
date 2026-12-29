import 'dart:io';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_smiley_catalog.dart';
import 'package:eypa/data/next/next_smilies.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import '../support/next_fixture.dart';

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
}
