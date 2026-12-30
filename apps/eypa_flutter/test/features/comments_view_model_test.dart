import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/page_slice.dart';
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

  test(
    'creator pin eligibility requires article authorship, root comment, non-pending, and non-forum',
    () async {
      final pinnableRepo = _PinnableCommentFixture();
      final creatorModel = CommentsViewModel(
        pinnableRepo,
        7,
        session,
        articleAuthorId: session.profile!.id,
      );
      addTearDown(creatorModel.dispose);
      await creatorModel.comments.loadNext();

      final otherRoot = creatorModel.comments.items[0];
      final secondRoot = creatorModel.comments.items[1];
      final childReply = otherRoot.children.single;
      final pendingRoot = Comment(
        99,
        '待审用户',
        '',
        '待审评论',
        '刚刚',
        authorId: 5,
        pending: true,
      );

      expect(creatorModel.owns(otherRoot), isFalse);
      expect(creatorModel.canPinComment(otherRoot), isTrue);
      expect(creatorModel.canPinComment(secondRoot), isTrue);
      expect(creatorModel.canPinComment(childReply), isFalse);
      expect(creatorModel.canPinComment(pendingRoot), isFalse);

      // Pinning secondRoot unpins otherRoot cleanly in local state even if refresh fails
      pinnableRepo.failRefresh = true;
      expect(await creatorModel.toggleSticky(secondRoot), isTrue);
      expect(
        creatorModel.comments.items
            .firstWhere((c) => c.id == otherRoot.id)
            .isSticky,
        isFalse,
      );
      expect(
        creatorModel.comments.items
            .firstWhere((c) => c.id == secondRoot.id)
            .isSticky,
        isTrue,
      );

      // Non-creator cannot pin even their own root comment
      final nonCreatorModel = CommentsViewModel(
        pinnableRepo,
        7,
        session,
        articleAuthorId: 999,
      );
      addTearDown(nonCreatorModel.dispose);
      expect(nonCreatorModel.canPinComment(secondRoot), isFalse);
      expect(await nonCreatorModel.toggleSticky(secondRoot), isFalse);

      // Updating articleAuthorId dynamically enables creator pinning
      nonCreatorModel.setArticleAuthorId(session.profile!.id);
      expect(nonCreatorModel.canPinComment(secondRoot), isTrue);

      // Forum mode never allows article creator pinning
      final forumModel = CommentsViewModel(
        pinnableRepo,
        7,
        session,
        forum: true,
        articleAuthorId: session.profile!.id,
      );
      addTearDown(forumModel.dispose);
      expect(forumModel.canPinComment(otherRoot), isFalse);
    },
  );
}

class _PinnableCommentFixture extends CommentFixture {
  @override
  bool get canPin => true;

  final List<Comment> _items = [
    Comment(
      90,
      '其他用户',
      '',
      '旧置顶评论',
      '刚刚',
      authorId: 2,
      isSticky: true,
      children: [
        Comment(91, '作者自己', '', '子回复', '刚刚', authorId: 1, parentId: 90),
      ],
    ),
    Comment(92, '作者自己', '', '第二条主评论', '刚刚', authorId: 1),
  ];

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async {
    if (failRefresh) throw const ApiException('刷新失败');
    return PageSlice(page == 1 ? _items : const [], false);
  }

  @override
  Future<bool> toggleSticky(int commentId) async {
    final target = _items.firstWhere((c) => c.id == commentId);
    return !target.isSticky;
  }
}
