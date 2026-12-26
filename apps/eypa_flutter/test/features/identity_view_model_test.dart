import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/core/paging/paged_list_view_model.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/notice_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';

class GatedMessages extends DemoMessageRepository {
  int sends = 0;
  final sent = Completer<ChatMessage>();
  @override
  Future<ChatMessage> send(int userId, String content) {
    sends++;
    return sent.future;
  }
}

class GatedComments extends DemoCommentRepository {
  final liked = Completer<LikeState>();
  @override
  Future<LikeState> toggleLike(int id) => liked.future;
}

void main() {
  test(
    'the shared session accepts another backend credential format',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      addTearDown(session.dispose);
      await session.login('first', 'password');
      expect(session.token, 'opaque.first.credential');
      expect(session.profile!.id, 1);
    },
  );
  test(
    'two send taps create one request and logout rejects the old result',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore()),
          repository = GatedMessages();
      await session.login('first', 'password');
      final model = ChatViewModel(repository, 2, session);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      final first = model.send('draft');
      expect(await model.send('draft'), isFalse);
      expect(repository.sends, 1);
      await session.logout();
      repository.sent.complete(
        const ChatMessage(1, 'draft', '', isMe: true, isRead: false),
      );
      expect(await first, isFalse);
      expect(model.messages.items, isEmpty);
    },
  );
  test(
    'a previous account reaction cannot change the next account comment state',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore()),
          repository = GatedComments();
      await session.login('first', 'password');
      final model = CommentsViewModel(repository, 3, session);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      final comment = Comment(1, 'author', '', 'text', '');
      model.comments.prepend(comment);
      final reaction = model.like(comment);
      await session.login('second', 'password');
      await Future<void>.delayed(Duration.zero);
      model.comments.prepend(comment);
      repository.liked.complete(const LikeState(true, 99));
      expect(await reaction, isFalse);
      expect(model.comments.items.single.likes, 0);
    },
  );
  test('private notice contents are discarded on identity changes', () async {
    final session = Session(AccountFixture(), MemoryTokenStore());
    final model = NoticeViewModel(
      const MessageSummary('1', 'private', 'body', ''),
      session,
    );
    addTearDown(() {
      model.dispose();
      session.dispose();
    });
    await session.logout();
    expect(model.message, isNull);
  });
  test(
    'refresh failure keeps earlier rows while a changed filter explicitly discards them',
    () async {
      var fail = false;
      final model = PagedListViewModel<int>((_) async {
        if (fail) throw const ApiException('offline');
        return PageSlice([1, 2], false);
      }, (value) => value);
      addTearDown(model.dispose);
      await model.refresh();
      fail = true;
      await model.refresh();
      expect(model.items, [1, 2]);
      await model.refresh(discard: true);
      expect(model.items, isEmpty);
    },
  );
}
