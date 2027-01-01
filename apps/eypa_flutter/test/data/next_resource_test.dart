import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_gateway.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/resource_mapper.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/following_feed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  test(
    'followingFeed serializes source filter (ALL omits source, CONTENT and FORUM_TOPIC pass source) and preserves independent cursors',
    () async {
      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/feed/following');
        final source = request.url.queryParameters['source'];
        return {
          'items': const [],
          'nextCursor': 'cursor-${source ?? 'ALL'}',
          'hasMore': true,
          'followingAnyone': true,
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('tester', 'password');
      final repository = NextResourceRepository(fixture.client);

      final allPage1 = await repository.followingFeed(1);
      expect(
        fixture.requests.last.url.queryParameters.containsKey('source'),
        isFalse,
      );
      expect(allPage1.hasMore, isTrue);
      expect(allPage1.nextCursor, 'cursor-ALL');
      expect(allPage1.followingAnyone, isTrue);

      final contentPage1 = await repository.followingFeed(
        1,
        source: FollowingFeedSource.content,
      );
      expect(fixture.requests.last.url.queryParameters['source'], 'CONTENT');
      expect(contentPage1.nextCursor, 'cursor-CONTENT');

      final topicPage1 = await repository.followingFeed(
        1,
        source: FollowingFeedSource.forumTopic,
      );
      expect(
        fixture.requests.last.url.queryParameters['source'],
        'FORUM_TOPIC',
      );
      expect(topicPage1.nextCursor, 'cursor-FORUM_TOPIC');

      await repository.followingFeed(2, source: FollowingFeedSource.all);
      expect(fixture.requests.last.url.queryParameters['cursor'], 'cursor-ALL');
      expect(
        fixture.requests.last.url.queryParameters.containsKey('source'),
        isFalse,
      );

      await repository.followingFeed(2, source: FollowingFeedSource.forumTopic);
      expect(
        fixture.requests.last.url.queryParameters['cursor'],
        'cursor-FORUM_TOPIC',
      );
      expect(
        fixture.requests.last.url.queryParameters['source'],
        'FORUM_TOPIC',
      );
    },
  );

  test(
    'followingFeed serializes author filter and preserves independent cursors per source and author',
    () async {
      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/feed/following');
        final source = request.url.queryParameters['source'] ?? 'ALL';
        final author = request.url.queryParameters['author'] ?? 'all';
        return {
          'items': const [],
          'nextCursor': 'cursor-$source-$author',
          'hasMore': true,
          'followingAnyone': true,
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('tester', 'password');
      final repository = NextResourceRepository(fixture.client);

      final allPage1 = await repository.followingFeed(1);
      expect(
        fixture.requests.last.url.queryParameters.containsKey('author'),
        isFalse,
      );
      expect(allPage1.nextCursor, 'cursor-ALL-all');

      await repository.followingFeed(1, authorId: 0);
      expect(
        fixture.requests.last.url.queryParameters.containsKey('author'),
        isFalse,
      );

      final authorAllPage1 = await repository.followingFeed(1, authorId: 42);
      expect(fixture.requests.last.url.queryParameters['author'], '42');
      expect(
        fixture.requests.last.url.queryParameters.containsKey('source'),
        isFalse,
      );
      expect(authorAllPage1.nextCursor, 'cursor-ALL-42');

      final authorContentPage1 = await repository.followingFeed(
        1,
        source: FollowingFeedSource.content,
        authorId: 42,
      );
      expect(fixture.requests.last.url.queryParameters['source'], 'CONTENT');
      expect(fixture.requests.last.url.queryParameters['author'], '42');
      expect(authorContentPage1.nextCursor, 'cursor-CONTENT-42');

      await repository.followingFeed(2);
      expect(
        fixture.requests.last.url.queryParameters['cursor'],
        'cursor-ALL-all',
      );
      expect(
        fixture.requests.last.url.queryParameters.containsKey('author'),
        isFalse,
      );

      await repository.followingFeed(2, authorId: 42);
      expect(
        fixture.requests.last.url.queryParameters['cursor'],
        'cursor-ALL-42',
      );
      expect(fixture.requests.last.url.queryParameters['author'], '42');

      await repository.followingFeed(
        2,
        source: FollowingFeedSource.content,
        authorId: 42,
      );
      expect(
        fixture.requests.last.url.queryParameters['cursor'],
        'cursor-CONTENT-42',
      );
      expect(fixture.requests.last.url.queryParameters['source'], 'CONTENT');
      expect(fixture.requests.last.url.queryParameters['author'], '42');
    },
  );

  test(
    'followingFeed decodes mixed content and forum topic items and preserves followingAnyone metadata',
    () async {
      var callCount = 0;
      final fixture = NextFixture((request) {
        callCount++;
        if (callCount == 1) {
          return {
            'items': [
              {
                'kind': 'CONTENT',
                'publishedAt': '2026-04-02T10:00:00Z',
                'content': nextCard(101, type: 'VIDEO'),
                'topic': null,
                'liked': true,
                'favorited': false,
              },
              {
                'kind': 'FORUM_TOPIC',
                'publishedAt': '2026-04-02T09:30:00Z',
                'content': null,
                'topic': {
                  'id': '305',
                  'boardSlug': 'creative',
                  'boardName': '创作交流',
                  'type': 'QUESTION',
                  'solved': true,
                  'title': '分镜草图如何配合配乐节奏？',
                  'excerpt': '分享一下最近剪辑时的节拍对齐方法。',
                  'images': ['https://img.example/1.png', ''],
                  'previewWithheld': false,
                  'coverImage': 'https://img.example/cover.png',
                  'viewAccess': 'PUBLIC',
                  'author': {
                    'id': '88',
                    'displayName': '星野创作者',
                    'avatarUrl': 'https://img.example/avatar.png',
                  },
                  'labels': [
                    {'id': '1', 'kind': 'TOPIC', 'name': '幕后花絮'},
                    {'id': '2', 'kind': 'TAG', 'name': '分镜'},
                  ],
                  'viewCount': 512,
                  'replyCount': 24,
                  'favoriteCount': 19,
                  'publishedAt': '2026-04-02T09:30:00Z',
                },
                'liked': false,
                'favorited': true,
              },
              {'kind': 'UNKNOWN', 'publishedAt': '2026-04-02T08:00:00Z'},
            ],
            'nextCursor': 'next-1',
            'hasMore': true,
            'followingAnyone': true,
          };
        }
        return {
          'items': const [],
          'nextCursor': null,
          'hasMore': false,
          'followingAnyone': false,
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('tester', 'password');
      final repository = NextResourceRepository(fixture.client);

      final page = await repository.followingFeed(1);
      expect(page.followingAnyone, isTrue);
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 'next-1');
      expect(page.items, hasLength(2));

      final first = page.items[0] as FollowingContentItem;
      expect(first.content.id, 101);
      expect(first.liked, isTrue);
      expect(first.content.isLiked, isTrue);

      final second = page.items[1] as FollowingForumTopicItem;
      expect(second.topic.id, 305);
      expect(second.topic.title, '分镜草图如何配合配乐节奏？');
      expect(second.topic.plate, '创作交流');
      expect(second.topic.boardSlug, 'creative');
      expect(second.topic.author, '星野创作者');
      expect(second.topic.authorId, 88);
      expect(second.topic.isQuestion, isTrue);
      expect(second.topic.solved, isTrue);
      expect(second.topic.topicSubject, '幕后花絮');
      expect(second.topic.tags, ['分镜']);
      expect(second.topic.views, 512);
      expect(second.topic.replies, 24);
      expect(second.topic.favorites, 19);
      expect(second.favorited, isTrue);
      expect(second.excerpt, '分享一下最近剪辑时的节拍对齐方法。');
      expect(second.images, ['https://img.example/1.png']);
      expect(second.previewWithheld, isFalse);

      final empty = await repository.followingFeed(1);
      expect(empty.items, isEmpty);
      expect(empty.hasMore, isFalse);
      expect(empty.followingAnyone, isFalse);
    },
  );

  test(
    'suggestedCreators calls /api/v1/feed/following/suggestions with clamped size and decodes creators',
    () async {
      final fixture = NextFixture((request) {
        expect(request.url.path, '/api/v1/feed/following/suggestions');
        return [
          {
            'id': '42',
            'displayName': '星海画师',
            'avatarUrl': 'https://img.example/42.png',
            'bio': '原创插画与漫画连载',
            'level': 6,
            'works': 28,
            'likes': 1420,
          },
          {'id': '0', 'displayName': '无效账号'},
        ];
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('tester', 'password');
      final repository = NextResourceRepository(fixture.client);

      final creators = await repository.suggestedCreators(size: 50);
      expect(fixture.requests.last.url.queryParameters['size'], '24');
      expect(creators, hasLength(1));
      expect(creators.single.id, 42);
      expect(creators.single.displayName, '星海画师');
      expect(creators.single.bio, '原创插画与漫画连载');
      expect(creators.single.level, 6);
      expect(creators.single.works, 28);
      expect(creators.single.likes, 1420);
      expect(creators.single.following, isFalse);
    },
  );

  test(
    'decodeResource maps video subtitles with default track first, numbered duplicate labels, and preserved 字幕文件 attachments',
    () {
      final resource = decodeResource({
        'id': '77',
        'type': 'VIDEO',
        'title': '星光短片',
        'author': {'id': '2', 'displayName': '字幕组'},
        'content': {
          'kind': 'VIDEO',
          'episodes': [
            {
              'id': '901',
              'position': 0,
              'title': '第 1 话',
              'source': {
                'id': '5001',
                'url': 'https://media.example/video/ep1.mp4',
                'durationMs': 120000,
              },
              'subtitles': [
                {
                  'id': '11',
                  'languageTag': 'zh-CN',
                  'label': '简体中文',
                  'format': 'srt',
                  'position': 2,
                  'defaultSubtitle': false,
                  'source': {
                    'id': '6001',
                    'url': 'https://media.example/subs/zh-2.srt',
                    'byteSize': 1200,
                  },
                },
                {
                  'id': '12',
                  'languageTag': 'zh-CN',
                  'label': '简体中文',
                  'format': 'vtt',
                  'position': 3,
                  'defaultSubtitle': true,
                  'source': {
                    'id': '6002',
                    'url': 'https://media.example/subs/zh-default.vtt',
                    'byteSize': 1500,
                  },
                },
                {
                  'id': '13',
                  'languageTag': 'en',
                  'label': '',
                  'format': 'ASS',
                  'position': 1,
                  'defaultSubtitle': false,
                  'source': {
                    'id': '6003',
                    'url': 'https://media.example/subs/en.ass',
                    'byteSize': 2400,
                  },
                },
                {
                  'id': '14',
                  'languageTag': 'ja',
                  'label': '日文',
                  'format': 'SUP',
                  'position': 4,
                  'defaultSubtitle': false,
                  'source': {
                    'id': '6004',
                    'url': 'https://media.example/subs/ja.sup',
                    'byteSize': 4800,
                  },
                },
              ],
            },
          ],
        },
      }, Uri.parse('https://next.example'));

      expect(resource.episodes, hasLength(1));
      final subtitles = resource.episodes.single.subtitles;
      expect(subtitles, hasLength(3));
      // Default track moved first despite position 3.
      expect(subtitles[0].id, 12);
      expect(subtitles[0].label, '简体中文');
      expect(subtitles[0].format, 'VTT');
      expect(subtitles[0].isDefault, isTrue);
      expect(subtitles[0].source, 'eypa-asset:6002');
      // Position 1 falls back to languageTag when label is blank.
      expect(subtitles[1].id, 13);
      expect(subtitles[1].label, 'en');
      expect(subtitles[1].format, 'ASS');
      // Duplicate label receives numeric suffix.
      expect(subtitles[2].id, 11);
      expect(subtitles[2].label, '简体中文 2');
      expect(subtitles[2].format, 'SRT');

      // Downloadable 字幕文件 attachments remain intact for all subtitle files.
      final subAttachments = resource.attachments
          .where((item) => item.groupLabel == '字幕文件')
          .toList();
      expect(subAttachments, hasLength(4));
      expect(
        subAttachments.map((item) => item.source),
        containsAll([
          'eypa-asset:6001',
          'eypa-asset:6002',
          'eypa-asset:6003',
          'eypa-asset:6004',
        ]),
      );
    },
  );

  test(
    'fetchSubtitleText authorizes through MediaAccessCoordinator, caches per session generation, and leaves transport open',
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

      final first = await repository.fetchSubtitleText(
        'https://media.example/subs/ep1.vtt',
      );
      final cached = await repository.fetchSubtitleText(
        'https://media.example/subs/ep1.vtt',
      );

      expect(first, '[00:01.00]Lyric for /subs/ep1.vtt\n');
      expect(cached, first);
      expect(transport.requests, hasLength(1));
      expect(transport.requests.single.headers['Cookie'], 'lease=lyrics');
      expect(transport.closeCalls, 0);

      // Session generation change invalidates cached subtitle entries.
      await fixture.session.login('tester', 'password');
      await repository.fetchSubtitleText('https://media.example/subs/ep1.vtt');
      expect(transport.requests, hasLength(2));
      expect(transport.closeCalls, 0);
    },
  );

  test(
    'fetchSubtitleText offloads large (>16 KiB) UTF-8 decode and tolerates malformed bytes',
    () async {
      final fixture = NextFixture((request) => const {});
      final largePayload = <int>[
        ...utf8.encode('WEBVTT\n\n'),
        for (var i = 0; i < 400; i++)
          ...utf8.encode(
            '00:00:01.000 --> 00:00:02.000\nLine $i subtitle text payload\n\n',
          ),
        ...utf8.encode('00:50:00.000 --> 00:50:02.000\nBad '),
        0xFF,
        ...utf8.encode(' tail\n'),
      ];
      expect(largePayload.length, greaterThan(16 * 1024));

      var requests = 0;
      final transport = MockClient.streaming((request, bodyStream) async {
        requests++;
        return http.StreamedResponse(
          Stream<List<int>>.value(largePayload),
          200,
          contentLength: largePayload.length,
        );
      });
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

      final decoded = await repository.fetchSubtitleText(
        'https://media.example/subs/large.vtt',
      );
      expect(decoded, startsWith('WEBVTT\n\n'));
      expect(decoded, contains('Bad \uFFFD tail'));
      expect(requests, 1);

      final cached = await repository.fetchSubtitleText(
        'https://media.example/subs/large.vtt',
      );
      expect(cached, decoded);
      expect(requests, 1);
    },
  );

  test(
    'fetchLyricsText offloads large (>16 KiB) UTF-8 decode, tolerates malformed bytes, and respects session generation',
    () async {
      final fixture = NextFixture((request) => const {});
      final largePayload = <int>[
        for (var i = 0; i < 500; i++)
          ...utf8.encode(
            '[00:${(i % 60).toString().padLeft(2, '0')}.00]Line $i lyric text payload\n',
          ),
        ...utf8.encode('[50:00.00]Bad '),
        0xFF,
        ...utf8.encode(' tail\n'),
      ];
      expect(largePayload.length, greaterThan(16 * 1024));

      var requests = 0;
      final transport = MockClient.streaming((request, bodyStream) async {
        requests++;
        return http.StreamedResponse(
          Stream<List<int>>.value(largePayload),
          200,
          contentLength: largePayload.length,
        );
      });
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

      final decoded = await repository.fetchLyricsText(
        'https://media.example/lyrics/large.lrc',
      );
      expect(decoded, startsWith('[00:00.00]Line 0 lyric text payload\n'));
      expect(decoded, contains('Bad \uFFFD tail'));
      expect(requests, 1);

      final cached = await repository.fetchLyricsText(
        'https://media.example/lyrics/large.lrc',
      );
      expect(cached, decoded);
      expect(requests, 1);

      await fixture.session.login('tester', 'password');
      await repository.fetchLyricsText(
        'https://media.example/lyrics/large.lrc',
      );
      expect(requests, 2);
    },
  );

  test(
    'fetchLyricsText and fetchSubtitleText keep separate 24-entry FIFO caches and distinct error messages',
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

      // Empty source or missing media coordinator returns empty text without network calls.
      expect(await repository.fetchLyricsText(''), '');
      expect(await repository.fetchSubtitleText(''), '');
      expect(
        await NextResourceRepository(
          fixture.client,
        ).fetchLyricsText('https://media.example/lyrics/no-media.lrc'),
        '',
      );
      expect(transport.requests, isEmpty);

      // Populate lyrics cache, then load 25 distinct subtitles to trigger FIFO eviction
      // in _subtitleCache without evicting _lyricsCache.
      await repository.fetchLyricsText('https://media.example/lyrics/keep.lrc');
      for (var i = 0; i < 25; i++) {
        await repository.fetchSubtitleText(
          'https://media.example/subs/ep$i.vtt',
        );
      }
      expect(transport.requests, hasLength(26));

      // Cached lyric is still present (no extra request).
      await repository.fetchLyricsText('https://media.example/lyrics/keep.lrc');
      expect(transport.requests, hasLength(26));

      // Oldest subtitle (ep0) was evicted; newer subtitle (ep24) remains cached.
      await repository.fetchSubtitleText('https://media.example/subs/ep24.vtt');
      expect(transport.requests, hasLength(26));
      await repository.fetchSubtitleText('https://media.example/subs/ep0.vtt');
      expect(transport.requests, hasLength(27));

      // Non-200 status preserves distinct lyrics vs subtitle error messages and status codes.
      final failingTransport = MockClient.streaming(
        (request, bodyStream) async =>
            http.StreamedResponse(const Stream<List<int>>.empty(), 503),
      );
      final failingCoordinator = MediaAccessCoordinator(
        _StubMediaGateway(),
        fixture.session,
        transport: failingTransport,
      );
      addTearDown(failingCoordinator.dispose);
      final failingRepository = NextResourceRepository(
        fixture.client,
        media: failingCoordinator,
      );

      await expectLater(
        failingRepository.fetchLyricsText(
          'https://media.example/lyrics/fail.lrc',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', '歌词暂时无法加载')
              .having((e) => e.statusCode, 'statusCode', 503),
        ),
      );
      await expectLater(
        failingRepository.fetchSubtitleText(
          'https://media.example/subs/fail.vtt',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', '字幕暂时无法加载')
              .having((e) => e.statusCode, 'statusCode', 503),
        ),
      );
    },
  );
}
