import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_gateway.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

class _TrackingLyricsClient extends http.BaseClient {
  final requests = <http.BaseRequest>[];
  int closeCalls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (closeCalls > 0) {
      throw StateError('Media transport was unexpectedly closed');
    }
    requests.add(request);
    if (request.url.path.endsWith('.png')) {
      return http.StreamedResponse(
        Stream<List<int>>.value(const [137, 80, 78, 71]),
        200,
        headers: const {'content-type': 'image/png'},
      );
    }
    final body = utf8.encode('[00:01.00]Lyric for ${request.url.path}\n');
    return http.StreamedResponse(
      Stream<List<int>>.value(body),
      200,
      contentLength: body.length,
      headers: const {'content-type': 'text/plain; charset=utf-8'},
    );
  }

  @override
  void close() {
    closeCalls++;
  }
}

class _StubMediaGateway implements MediaGateway {
  @override
  String keyFor(String source) => source;

  @override
  Future<MediaGrant> preview(String source, String credential) async =>
      MediaGrant(Uri.parse(source), const {
        'Cookie': 'lease=lyrics',
      }, const Duration(seconds: 120));

  @override
  void clear() {}

  @override
  void dispose() {}
}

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

  test(
    'fetchLyricsText sends through MediaAccessCoordinator.transport and leaves it open',
    () async {
      final fixture = NextFixture((request) => const {});
      final transport = _TrackingLyricsClient();
      final coordinator = MediaAccessCoordinator(
        _StubMediaGateway(),
        fixture.session,
        transport: transport,
      );
      addTearDown(() {
        coordinator.dispose();
        fixture.dispose();
      });

      final repository = NextResourceRepository(
        fixture.client,
        media: coordinator,
      );

      final first = await repository.fetchLyricsText(
        'https://media.example/lyrics/song1.lrc',
      );
      final second = await repository.fetchLyricsText(
        'https://media.example/lyrics/song2.lrc',
      );

      expect(first, '[00:01.00]Lyric for /lyrics/song1.lrc\n');
      expect(second, '[00:01.00]Lyric for /lyrics/song2.lrc\n');
      expect(transport.requests, hasLength(2));
      expect(
        transport.requests.every((r) => r.headers['Cookie'] == 'lease=lyrics'),
        isTrue,
      );
      expect(transport.closeCalls, 0);

      final image = await coordinator.imageBytes(
        'https://media.example/covers/song1.png',
      );
      expect(image, [137, 80, 78, 71]);
      expect(transport.requests, hasLength(3));
      expect(transport.closeCalls, 0);
    },
  );

  test(
    'searchAll serializes sort, publishedWithin, tags, and excludeTags with validation bounds',
    () async {
      final fixture = NextFixture(
        (request) => numbered([nextCard(1, type: 'VIDEO')]),
      );
      addTearDown(fixture.dispose);
      final repository = NextResourceRepository(fixture.client);

      await repository.searchAll(
        2,
        query: '  pony  ',
        category: 0,
        sort: SearchSort.popular,
        publishedWithin: SearchPublishedWithin.month,
        tags: [
          ' 动画 ',
          '同人短片',
          '动画',
          'x' * 61,
          ...List.generate(12, (i) => 'tag$i'),
        ],
        excludeTags: [
          '剧透',
          'NSFW',
          'y' * 61,
          ...List.generate(12, (i) => 'ex$i'),
        ],
      );

      final params = fixture.requests.single.url.queryParameters;
      expect(fixture.requests.single.url.path, '/api/v1/search/result');
      expect(params['keyword'], 'pony');
      expect(params['type'], 'VIDEO');
      expect(params['page'], '2');
      expect(params['size'], '20');
      expect(params['sort'], 'POPULAR');
      expect(params['publishedWithin'], 'MONTH');
      final sentTags = params['tags']!.split(',');
      expect(sentTags, hasLength(10));
      expect(sentTags.take(3), ['动画', '同人短片', 'tag0']);
      final sentExcludeTags = params['excludeTags']!.split(',');
      expect(sentExcludeTags, hasLength(10));
      expect(sentExcludeTags.take(3), ['剧透', 'NSFW', 'ex0']);
    },
  );

  test(
    'searchAll omits optional filter params when unset and supports every sort/time wire value',
    () async {
      final fixture = NextFixture(
        (request) => numbered([nextCard(1, type: 'LITERATURE')]),
      );
      addTearDown(fixture.dispose);
      final repository = NextResourceRepository(fixture.client);

      await repository.searchAll(1, query: 'story', category: 4, tag: 'legacy');
      final legacyParams = fixture.requests.last.url.queryParameters;
      expect(legacyParams['type'], 'LITERATURE');
      expect(legacyParams['tag'], 'legacy');
      expect(legacyParams.containsKey('sort'), isFalse);
      expect(legacyParams.containsKey('publishedWithin'), isFalse);
      expect(legacyParams.containsKey('tags'), isFalse);
      expect(legacyParams.containsKey('excludeTags'), isFalse);

      for (final sort in SearchSort.values) {
        for (final window in SearchPublishedWithin.values) {
          await repository.searchAll(
            1,
            query: 'story',
            sort: sort,
            publishedWithin: window,
          );
        }
      }
      final sortValues = fixture.requests
          .skip(1)
          .map((r) => r.url.queryParameters['sort'])
          .toSet();
      final timeValues = fixture.requests
          .skip(1)
          .map((r) => r.url.queryParameters['publishedWithin'])
          .toSet();
      expect(sortValues, {'RELEVANCE', 'NEWEST', 'POPULAR'});
      expect(timeValues, {'ALL', 'DAY', 'WEEK', 'MONTH', 'YEAR'});
    },
  );

  test(
    'trendingSearchTerms decodes TrendingSearchTerm entries, clamps limit, and skips blank terms',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/search/trending') {
          return [
            {
              'term': ' 音乐 ',
              'tagId': '9007199254740993',
              'count': 42,
              'score': 12.5,
            },
            {'term': '   ', 'tagId': '2', 'count': 5, 'score': 1.0},
            {'term': '同人短片', 'tagId': null, 'count': '18', 'score': 8},
          ];
        }
        return const [];
      });
      addTearDown(fixture.dispose);
      final repository = NextResourceRepository(fixture.client);

      final defaultTerms = await repository.trendingSearchTerms();
      expect(fixture.requests.last.url.path, '/api/v1/search/trending');
      expect(fixture.requests.last.url.queryParameters['limit'], '10');
      expect(defaultTerms, const [
        TrendingSearchTerm(
          term: '音乐',
          tagId: '9007199254740993',
          count: 42,
          score: 12.5,
        ),
        TrendingSearchTerm(term: '同人短片', tagId: null, count: 18, score: 8.0),
      ]);

      final clampedHigh = await repository.trendingSearchTerms(limit: 99);
      expect(fixture.requests.last.url.queryParameters['limit'], '10');
      expect(clampedHigh, hasLength(2));

      final clampedLow = await repository.trendingSearchTerms(limit: 0);
      expect(fixture.requests.last.url.queryParameters['limit'], '1');
      expect(clampedLow, const [
        TrendingSearchTerm(
          term: '音乐',
          tagId: '9007199254740993',
          count: 42,
          score: 12.5,
        ),
      ]);
    },
  );
}
