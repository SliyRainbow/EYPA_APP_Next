import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';
import '../support/comment_fixture.dart';

void main() {
  late Session session;
  late CommentFixture repository;
  late CommentsViewModel model;
  setUp(() async {
    session = Session(AccountFixture(), MemoryTokenStore());
    await session.login('first', 'fixture');
    repository = CommentFixture();
    model = CommentsViewModel(repository, 7, session);
  });
  tearDown(() {
    model.dispose();
    session.dispose();
  });

  test(
    'drafts separate new comments, replies and edits and retain deliberate empty edits',
    () {
      final reply = repository.sample;
      final editing = reply.children.single;
      model.rememberDraft('新评论', identityGeneration: session.generation);
      model.rememberDraft(
        '回复草稿',
        identityGeneration: session.generation,
        replying: reply,
      );
      model.rememberDraft(
        '',
        identityGeneration: session.generation,
        editing: editing,
      );
      expect(model.draft(), '新评论');
      expect(model.draft(replying: reply), '回复草稿');
      expect(model.draft(editing: editing), '');
      expect(model.draft(replying: editing), '');
      expect(model.draft(editing: reply), reply.rawText);
    },
  );

  test(
    'only eight draft targets are retained and an old account cannot write after a switch',
    () async {
      final generation = session.generation;
      for (var id = 1; id <= 10; id++) {
        model.rememberDraft(
          '草稿$id',
          identityGeneration: generation,
          replying: Comment(id, '作者', '', '', ''),
        );
      }
      expect(model.draft(replying: Comment(1, '作者', '', '', '')), '');
      expect(model.draft(replying: Comment(10, '作者', '', '', '')), '草稿10');
      await session.login('second', 'fixture');
      model.rememberDraft('旧账号文字', identityGeneration: generation);
      expect(model.draft(), '');
      expect(model.draft(replying: Comment(10, '作者', '', '', '')), '');
    },
  );

  test(
    'failed sends retain drafts, duplicate sends coalesce, and a successful retry clears only its target',
    () async {
      final reply = repository.sample;
      final pending = repository.pending = Completer<Comment>();
      model.rememberDraft('保留新评论', identityGeneration: session.generation);
      model.rememberDraft(
        '回复内容',
        identityGeneration: session.generation,
        replying: reply,
      );
      final first = model.save('回复内容', replying: reply);
      expect(await model.save('回复内容', replying: reply), isFalse);
      expect(repository.submissions, hasLength(1));
      pending.completeError(StateError('offline'));
      expect(await first, isFalse);
      expect(model.draft(replying: reply), '回复内容');
      repository.pending = null;
      expect(await model.save('回复内容', replying: reply), isTrue);
      expect(repository.submissions.last, (
        postId: 7,
        parentId: 90,
        text: '回复内容',
      ));
      expect(model.draft(replying: reply), '');
      expect(model.draft(), '保留新评论');
    },
  );

  test(
    'successful edit is not offered for resending when the subsequent list refresh fails',
    () async {
      final editing = repository.sample.children.single;
      model.rememberDraft(
        '已修改',
        identityGeneration: session.generation,
        editing: editing,
      );
      repository.failRefresh = true;
      expect(await model.save('已修改', editing: editing), isTrue);
      expect(repository.edits.single, (id: editing.id, text: '已修改'));
      expect(model.comments.error, isNotNull);
      expect(model.draft(editing: editing), editing.rawText);
    },
  );

  test(
    'empty and oversized comments are rejected while grapheme limits support composed emoji',
    () async {
      expect(await model.save(' \n '), isFalse);
      expect(await model.save(List.filled(4001, '字').join()), isFalse);
      expect(repository.submissions, isEmpty);
      final emoji = List.filled(4000, '👨‍👩‍👧‍👦').join();
      expect(await model.save(emoji), isTrue);
      expect(repository.submissions.single.text, emoji);
    },
  );

  test('an old send response cannot clear the next account draft', () async {
    final pending = repository.pending = Completer<Comment>();
    final sent = model.save('账号一的评论');
    await session.login('second', 'fixture');
    model.rememberDraft('账号二的草稿', identityGeneration: session.generation);
    pending.complete(Comment(101, 'first', '', '账号一的评论', ''));
    expect(await sent, isFalse);
    expect(model.draft(), '账号二的草稿');
  });
}
