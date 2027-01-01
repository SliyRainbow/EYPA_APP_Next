import 'package:eypa/data/next/next_mention_html.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('escapeNextParagraphText', () {
    test('escapes HTML element characters and converts newlines to <br>', () {
      expect(
        escapeNextParagraphText('a & b <script>alert("x")</script>\nline 2'),
        'a &amp; b &lt;script&gt;alert("x")&lt;/script&gt;<br>line 2',
      );
    });

    test('handles empty string', () {
      expect(escapeNextParagraphText(''), '');
    });
  });

  group('serializeNextMentionParagraphHtml', () {
    test('serializes empty and plain text without mentions', () {
      expect(serializeNextMentionParagraphHtml(''), '<p></p>');
      expect(
        serializeNextMentionParagraphHtml('hello & <world>\nnext line'),
        '<p>hello &amp; &lt;world&gt;<br>next line</p>',
      );
    });

    test('serializes multiple mentions with surrounding text and newlines', () {
      const text = '你好 @小马\n请看 <细节> & 抄送 @Alice';
      final claims = claimCommentMentions(text, const [
        CommentMention(id: 42, name: '小马'),
        CommentMention(id: 7, name: 'Alice'),
      ]);

      expect(
        serializeNextMentionParagraphHtml(text, claims: claims),
        '<p>你好 <span data-mention="42">@小马</span><br>'
        '请看 &lt;细节&gt; &amp; 抄送 <span data-mention="7">@Alice</span></p>',
      );
    });

    test('serializes adjacent mentions with no separator', () {
      const text = '@Alice@Bob';
      final claims = claimCommentMentions(text, const [
        CommentMention(id: 1, name: 'Alice'),
        CommentMention(id: 2, name: 'Bob'),
      ]);

      expect(
        serializeNextMentionParagraphHtml(text, claims: claims),
        '<p><span data-mention="1">@Alice</span>'
        '<span data-mention="2">@Bob</span></p>',
      );
    });

    test('escapes special HTML characters inside mention names', () {
      const text = 'hi @A&<B> bye';
      const claims = [
        CommentMentionClaim(start: 3, end: 9, id: 12, name: 'A&<B>'),
      ];

      expect(
        serializeNextMentionParagraphHtml(text, claims: claims),
        '<p>hi <span data-mention="12">@A&amp;&lt;B&gt;</span> bye</p>',
      );
    });

    test('handles out-of-order claims without dropping or throwing', () {
      const text = 'hi @Alice and @Bob!';
      const claims = [
        CommentMentionClaim(start: 14, end: 18, id: 2, name: 'Bob'),
        CommentMentionClaim(start: 3, end: 9, id: 1, name: 'Alice'),
      ];

      expect(
        serializeNextMentionParagraphHtml(text, claims: claims),
        '<p>hi <span data-mention="1">@Alice</span> and '
        '<span data-mention="2">@Bob</span>!</p>',
      );
    });

    test('skips overlapping and invalid-range claims safely', () {
      const text = 'hi @Alice_Bob end';
      const claims = [
        CommentMentionClaim(start: -1, end: 4, id: 99, name: 'Neg'),
        CommentMentionClaim(start: 10, end: 10, id: 98, name: 'Empty'),
        CommentMentionClaim(start: 12, end: 8, id: 97, name: 'Inverted'),
        CommentMentionClaim(start: 3, end: 9, id: 1, name: 'Alice'),
        CommentMentionClaim(start: 6, end: 13, id: 2, name: 'Overlap'),
        CommentMentionClaim(start: 14, end: 50, id: 96, name: 'PastEnd'),
      ];

      expect(
        serializeNextMentionParagraphHtml(text, claims: claims),
        '<p>hi <span data-mention="1">@Alice</span>_Bob end</p>',
      );
    });

    test('respects [start, end) slice bounds for multi-paragraph sources', () {
      const text = '第一段 @小马\n\n第二段 @Alice & 大家';
      final claims = claimCommentMentions(text, const [
        CommentMention(id: 42, name: '小马'),
        CommentMention(id: 7, name: 'Alice'),
      ]);
      final split = text.indexOf('\n\n');

      expect(
        serializeNextMentionParagraphHtml(
          text,
          claims: claims,
          start: 0,
          end: split,
        ),
        '<p>第一段 <span data-mention="42">@小马</span></p>',
      );
      expect(
        serializeNextMentionParagraphHtml(
          text,
          claims: claims,
          start: split + 2,
          end: text.length,
        ),
        '<p>第二段 <span data-mention="7">@Alice</span> &amp; 大家</p>',
      );
    });
  });
}
