import 'dart:io';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_smiley_catalog.dart';
import 'package:eypa/data/next/next_smilies.dart';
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
}
