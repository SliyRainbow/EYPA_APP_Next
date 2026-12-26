import 'dart:async';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'recommendations keep server seed and cursor despite a short page',
    () async {
      final fixture = NextFixture(
        (request) =>
            cursorPage([nextCard(1)], more: true, cursor: 'server-cursor'),
      );
      addTearDown(fixture.dispose);
      final repository = NextResourceRepository(fixture.client);
      final first = await repository.recommendations(1, seed: 42);
      expect(first.hasMore, isTrue);
      await repository.recommendations(2, seed: 42);
      expect(fixture.requests[0].url.queryParameters['seed'], '42');
      expect(
        fixture.requests[1].url.queryParameters['cursor'],
        'server-cursor',
      );
      expect(
        fixture.requests[1].url.queryParameters.containsKey('seed'),
        isFalse,
      );
    },
  );
  test('all five typed feeds and searches use actual NEXT endpoints', () async {
    final fixture = NextFixture(
      (request) => request.url.path == '/api/v1/search/result'
          ? numbered([nextCard(1, type: request.url.queryParameters['type']!)])
          : cursorPage([
              nextCard(1, type: request.url.queryParameters['type']!),
            ]),
    );
    addTearDown(fixture.dispose);
    final repository = NextResourceRepository(fixture.client);
    for (var category = 0; category < 5; category++) {
      final feed = await repository.page(1, category: category);
      final search = await repository.page(1, query: '测试', category: category);
      expect(search.items.single.kind, feed.items.single.kind);
      expect(fixture.requests.last.url.queryParameters['page'], '1');
    }
    expect(
      fixture.requests
          .map((request) => request.url.queryParameters['type'])
          .toSet(),
      {'VIDEO', 'MUSIC', 'GALLERY', 'GAME', 'LITERATURE'},
    );
  });
  test(
    'cursor failures preserve retry position and do not guess pagination',
    () async {
      var failing = true;
      final fixture = NextFixture((request) {
        if (request.url.queryParameters['cursor'] != null && failing) {
          throw const ApiException('offline');
        }
        return cursorPage([nextCard(1)], more: true, cursor: 'same-position');
      });
      addTearDown(fixture.dispose);
      final repository = NextResourceRepository(fixture.client);
      await repository.page(1);
      await expectLater(repository.page(2), throwsA(isA<ApiException>()));
      failing = false;
      await repository.page(2);
      expect(
        fixture.requests
            .skip(1)
            .map((request) => request.url.queryParameters['cursor']),
        ['same-position', 'same-position'],
      );
      await expectLater(repository.page(8), throwsA(isA<ApiException>()));
    },
  );
  test(
    'detail view-count reads coalesce and signed media never enters models',
    () async {
      final gate = Completer<void>();
      final fixture = NextFixture((request) async {
        await gate.future;
        return {
          ...nextCard(1),
          'content': {
            'kind': 'VIDEO',
            'episodes': [
              {
                'id': '1',
                'title': '第一集',
                'position': 0,
                'source': {
                  'id': '72',
                  'url': 'https://gateway.example/file?signature=secret',
                },
              },
            ],
          },
        };
      });
      addTearDown(fixture.dispose);
      final repository = NextResourceRepository(fixture.client);
      final first = repository.detail(1), second = repository.detail(1);
      gate.complete();
      expect((await first).episodes.single.url, 'eypa-asset:72');
      expect(await second, same(await first));
      expect(fixture.requests, hasLength(1));
    },
  );
  test(
    'explicit like intent does not interpret a mutation bool as state',
    () async {
      var liked = false;
      final fixture = NextFixture((request) {
        if (request.url.path.endsWith('/reactions/like')) {
          liked = request.method == 'PUT';
          return false;
        }
        if (request.url.path.endsWith('/status')) {
          return {'liked': liked, 'collected': false};
        }
        return nextCard(1);
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final repository = NextResourceRepository(fixture.client);
      await repository.detail(1);
      expect((await repository.setLike(1, true)).count, 5);
      expect((await repository.setLike(1, true)).count, 5);
      expect((await repository.setLike(1, false)).count, 4);
      expect(
        fixture.requests.every(
          (request) =>
              !(request.headers['cookie'] ?? '').contains('refresh-first'),
        ),
        isTrue,
      );
    },
  );
  test('a late identity change cannot populate a newer detail cache', () async {
    final gate = Completer<void>();
    final fixture = NextFixture((request) async {
      await gate.future;
      return nextCard(1);
    });
    addTearDown(fixture.dispose);
    final repository = NextResourceRepository(fixture.client);
    final detail = repository.detail(1);
    final checked = expectLater(detail, throwsA(isA<ApiException>()));
    await pumpEventQueue();
    await fixture.session.login('second', 'password');
    repository.clear();
    gate.complete();
    await checked;
    await repository.detail(1);
    expect(
      fixture.requests.where(
        (request) => request.url.path.endsWith('/articles/1'),
      ),
      hasLength(2),
    );
  });
}
