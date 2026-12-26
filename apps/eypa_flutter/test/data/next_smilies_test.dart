import 'dart:io';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_smiley_catalog.dart';
import 'package:eypa/data/next/next_smilies.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
