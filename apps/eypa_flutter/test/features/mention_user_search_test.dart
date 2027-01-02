import 'dart:async';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/comments/mention_user_search.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingProfileRepo extends DemoProfileRepository {
  _RecordingProfileRepo(this._onSearch);

  final Future<PageSlice<UserProfile>> Function(int page, String query)
  _onSearch;
  final List<(int page, String query)> calls = [];

  @override
  Future<PageSlice<UserProfile>> searchUsers(int page, String query) {
    calls.add((page, query));
    return _onSearch(page, query);
  }
}

UserProfile _user(int id) => UserProfile(id, 'User $id', '', '', '', level: 1);

void main() {
  group('searchMentionCandidates', () {
    test('returns empty unmodifiable list when repository is null', () async {
      final results = await searchMentionCandidates(
        null,
        'alice',
        isCancelled: () => false,
      );

      expect(results, isEmpty);
      expect(() => results.add(_user(1)), throwsUnsupportedError);
    });

    test(
      'returns empty list for blank query without calling repository',
      () async {
        final repo = _RecordingProfileRepo(
          (_, _) async => PageSlice([_user(1)], false),
        );

        final empty = await searchMentionCandidates(
          repo,
          '',
          isCancelled: () => false,
        );
        final spaces = await searchMentionCandidates(
          repo,
          '   \t\n  ',
          isCancelled: () => false,
        );

        expect(empty, isEmpty);
        expect(spaces, isEmpty);
        expect(repo.calls, isEmpty);
      },
    );

    test('skips repository call when cancelled before request', () async {
      final repo = _RecordingProfileRepo(
        (_, _) async => PageSlice([_user(1)], false),
      );

      final results = await searchMentionCandidates(
        repo,
        'alice',
        isCancelled: () => true,
      );

      expect(results, isEmpty);
      expect(repo.calls, isEmpty);
    });

    test(
      'returns empty list when cancelled while request is in flight',
      () async {
        final completer = Completer<PageSlice<UserProfile>>();
        final repo = _RecordingProfileRepo((_, _) => completer.future);
        var cancelled = false;

        final future = searchMentionCandidates(
          repo,
          'alice',
          isCancelled: () => cancelled,
        );
        expect(repo.calls, [(1, 'alice')]);

        cancelled = true;
        completer.complete(PageSlice([_user(1), _user(2)], false));

        final results = await future;
        expect(results, isEmpty);
      },
    );

    test('trims query and requests page 1', () async {
      final repo = _RecordingProfileRepo(
        (_, _) async => PageSlice([_user(42)], false),
      );

      final results = await searchMentionCandidates(
        repo,
        '  小马  ',
        isCancelled: () => false,
      );

      expect(repo.calls, [(1, '小马')]);
      expect(results.map((u) => u.id).toList(), [42]);
    });

    test(
      'caps results at default limit of 8 and respects custom limit',
      () async {
        final users = [for (var i = 1; i <= 12; i++) _user(i)];
        final repo = _RecordingProfileRepo(
          (_, _) async => PageSlice(users, true),
        );

        final defaultCapped = await searchMentionCandidates(
          repo,
          'user',
          isCancelled: () => false,
        );
        expect(defaultCapped.map((u) => u.id).toList(), [
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
        ]);

        final customCapped = await searchMentionCandidates(
          repo,
          'user',
          isCancelled: () => false,
          limit: 3,
        );
        expect(customCapped.map((u) => u.id).toList(), [1, 2, 3]);
      },
    );

    test('returns an unmodifiable list', () async {
      final repo = _RecordingProfileRepo(
        (_, _) async => PageSlice([_user(1), _user(2)], false),
      );

      final results = await searchMentionCandidates(
        repo,
        'user',
        isCancelled: () => false,
      );

      expect(results, hasLength(2));
      expect(() => results.add(_user(3)), throwsUnsupportedError);
    });
  });
}
