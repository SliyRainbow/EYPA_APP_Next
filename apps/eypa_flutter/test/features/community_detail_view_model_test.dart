import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/features/community/community_detail_view_model.dart';
import '../support/account_fixture.dart';

const _summary = CommunityPost(
  id: 101,
  title: '主题摘要',
  author: '作者',
  avatar: '',
  body: '摘要',
  plate: '综合',
  date: '2026-01-01',
);

const _fullPost = CommunityPost(
  id: 101,
  title: '完整主题',
  author: '作者',
  avatar: '',
  body: '完整正文',
  plate: '综合',
  date: '2026-01-01',
  score: 9,
);

const _highlight = ForumHighlightReply(id: 1, author: '热心回复', text: '精选内容');

const _related = CommunityPost(
  id: 202,
  title: '相关讨论',
  author: '邻居',
  avatar: '',
  body: '内容',
  plate: '综合',
  date: '2026-01-02',
);

class GatedCommunityRepo extends DemoCommunityRepository {
  final detailGates = <Completer<CommunityPost>>[];
  final highlightGates = <Completer<List<ForumHighlightReply>>>[];
  final relatedGates = <Completer<List<CommunityPost>>>[];

  @override
  Future<CommunityPost> detail(int id) {
    final gate = Completer<CommunityPost>();
    detailGates.add(gate);
    return gate.future;
  }

  @override
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId) {
    final gate = Completer<List<ForumHighlightReply>>();
    highlightGates.add(gate);
    return gate.future;
  }

  @override
  Future<List<CommunityPost>> relatedTopics(int topicId) {
    final gate = Completer<List<CommunityPost>>();
    relatedGates.add(gate);
    return gate.future;
  }
}

class DelayedCommunityRepo extends DemoCommunityRepository {
  DelayedCommunityRepo(this.delay);

  final Duration delay;

  @override
  Future<CommunityPost> detail(int id) async {
    await Future<void>.delayed(delay);
    return _fullPost;
  }

  @override
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId) async {
    await Future<void>.delayed(delay);
    return const [_highlight];
  }

  @override
  Future<List<CommunityPost>> relatedTopics(int topicId) async {
    await Future<void>.delayed(delay);
    return const [_related];
  }
}

void main() {
  test(
    'highlightedReplies and relatedTopics start before detail completes',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final repo = GatedCommunityRepo();
      final model = CommunityDetailViewModel(repo, _summary, session);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      expect(repo.detailGates, hasLength(1));
      expect(repo.highlightGates, hasLength(1));
      expect(repo.relatedGates, hasLength(1));

      // Extras can complete before detail without being overwritten.
      repo.highlightGates.single.complete(const [_highlight]);
      repo.relatedGates.single.complete(const [_related]);
      await Future<void>.delayed(Duration.zero);

      expect(model.highlightedReplies, hasLength(1));
      expect(model.relatedTopics, hasLength(1));

      repo.detailGates.single.complete(_fullPost);
      await loadFuture;

      expect(model.loading, isFalse);
      expect(model.error, isNull);
      expect(model.post?.title, '完整主题');
      expect(model.highlightedReplies, hasLength(1));
      expect(model.relatedTopics, hasLength(1));
    },
  );

  test('secondary errors are isolated and do not set primary error', () async {
    final session = Session(AccountFixture(), MemoryTokenStore());
    final repo = GatedCommunityRepo();
    final model = CommunityDetailViewModel(repo, _summary, session);
    addTearDown(() {
      model.dispose();
      session.dispose();
    });

    final loadFuture = model.load();
    repo.highlightGates.single.completeError(Exception('highlights down'));
    repo.relatedGates.single.completeError(Exception('related down'));
    repo.detailGates.single.complete(_fullPost);
    await loadFuture;
    await Future<void>.delayed(Duration.zero);

    expect(model.error, isNull);
    expect(model.post?.id, _fullPost.id);
    expect(model.highlightedReplies, isEmpty);
    expect(model.relatedTopics, isEmpty);
  });

  test(
    'identity change and dispose discard stale in-flight extras and detail',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedCommunityRepo();
      final model = CommunityDetailViewModel(repo, _summary, session);
      addTearDown(session.dispose);

      final loadFuture = model.load();
      final staleDetail = repo.detailGates.single;
      final staleHighlights = repo.highlightGates.single;
      final staleRelated = repo.relatedGates.single;

      await session.login('second', 'password');
      staleHighlights.complete(const [_highlight]);
      staleRelated.complete(const [_related]);
      staleDetail.complete(_fullPost);
      await loadFuture;
      await Future<void>.delayed(Duration.zero);

      expect(model.post, isNull);
      expect(model.highlightedReplies, isEmpty);
      expect(model.relatedTopics, isEmpty);

      model.dispose();
      repo.highlightGates.last.complete(const [_highlight]);
      repo.relatedGates.last.complete(const [_related]);
      repo.detailGates.last.complete(_fullPost);
      await Future<void>.delayed(Duration.zero);

      expect(model.post, isNull);
      expect(model.highlightedReplies, isEmpty);
    },
  );

  test('parallelized detail and extras complete in roughly one RTT', () async {
    const rtt = Duration(milliseconds: 120);
    final session = Session(AccountFixture(), MemoryTokenStore());
    final model = CommunityDetailViewModel(
      DelayedCommunityRepo(rtt),
      _summary,
      session,
    );
    addTearDown(() {
      model.dispose();
      session.dispose();
    });

    final ready = Completer<void>();
    void checkReady() {
      if (!ready.isCompleted &&
          !model.loading &&
          model.highlightedReplies.isNotEmpty &&
          model.relatedTopics.isNotEmpty) {
        ready.complete();
      }
    }

    model.addListener(checkReady);
    final watch = Stopwatch()..start();
    await model.load();
    checkReady();
    await ready.future;
    watch.stop();
    model.removeListener(checkReady);

    expect(model.post?.id, _fullPost.id);
    expect(model.highlightedReplies, hasLength(1));
    expect(model.relatedTopics, hasLength(1));
    expect(watch.elapsedMilliseconds, lessThan(210));
  });
}
