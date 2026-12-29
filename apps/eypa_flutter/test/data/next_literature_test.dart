import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_literature_repository.dart';
import 'package:eypa/data/next/resource_mapper.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

Map<String, dynamic> chapterJson(
  int id, {
  int articleId = 9,
  String body = '<p>章节正文</p>',
}) => {
  'id': '$id',
  'articleId': '$articleId',
  'position': 0,
  'title': '独立章节',
  'bodyHtml': body,
  'wordCount': 4,
  'previousChapterId': null,
  'nextChapterId': '12',
};

void main() {
  test(
    'literature metadata keeps the ordered directory separate from the introduction',
    () {
      final resource = decodeResource({
        ...nextCard(9, type: 'LITERATURE'),
        'bodyHtml': '<p>仅为简介</p>',
        'content': {
          'kind': 'LITERATURE',
          'wordCount': 40,
          'readingMinutes': 1,
          'chapters': [
            {'id': '12', 'position': 4, 'title': '后章', 'wordCount': 20},
            {'id': '11', 'position': 0, 'title': '首章', 'wordCount': 20},
          ],
        },
      }, Uri.parse('https://next.example/'));
      expect(resource.body, '<p>仅为简介</p>');
      expect(resource.literature!.chapters.map((item) => item.id), [11, 12]);
      expect(
        resource.copyWith(like: const LikeState(true, 1)).literature,
        same(resource.literature),
      );
      expect(resource.literature!.chapters, isA<List>());
    },
  );
  test(
    'chapter reads use the public chapter endpoint and only coalesce active requests',
    () async {
      final gate = Completer<Object>();
      final fixture = NextFixture((_) => gate.future);
      addTearDown(fixture.dispose);
      final source = NextLiteratureRepository(fixture.client);
      final first = source.readChapter(9, 11),
          second = source.readChapter(9, 11);
      expect(identical(first, second), isTrue);
      gate.complete(chapterJson(11));
      expect((await first).body, '<p>章节正文</p>');
      expect(
        fixture.requests.single.url.path,
        '/api/v1/content/articles/9/chapters/11',
      );
      expect(fixture.requests.single.method, 'GET');
      await source.readChapter(9, 11);
      expect(fixture.requests, hasLength(2));
    },
  );
  test(
    'failed reads can retry, and identity changes reject an old response',
    () async {
      var fail = true;
      final fixture = NextFixture(
        (_) => fail
            ? http.Response(
                jsonEncode({'status': 503, 'code': 'api.unavailable'}),
                503,
              )
            : chapterJson(11),
      );
      addTearDown(fixture.dispose);
      final source = NextLiteratureRepository(fixture.client);
      await expectLater(
        source.readChapter(9, 11),
        throwsA(isA<ApiException>()),
      );
      fail = false;
      expect((await source.readChapter(9, 11)).id, 11);
      final gate = Completer<Object>();
      final changed = NextFixture((_) => gate.future);
      addTearDown(changed.dispose);
      final other = NextLiteratureRepository(changed.client);
      final stale = other.readChapter(9, 11);
      final checked = expectLater(stale, throwsA(isA<ApiException>()));
      await changed.session.login('second', 'fixture');
      gate.complete(chapterJson(11));
      await checked;
    },
  );
  test(
    'foreign bodies, mismatched chapter IDs and missing HTML fail closed',
    () async {
      for (final value in [
        chapterJson(11, articleId: 10),
        chapterJson(20),
        {...chapterJson(11), 'bodyHtml': null},
      ]) {
        final fixture = NextFixture((_) => value);
        addTearDown(fixture.dispose);
        await expectLater(
          NextLiteratureRepository(fixture.client).readChapter(9, 11),
          throwsA(isA<ApiException>()),
        );
      }
    },
  );
  test(
    'rating restrictions and missing chapters retain the server failure semantics',
    () async {
      for (final entry in [
        (403, 'content.rating_restricted'),
        (404, 'api.not_found'),
      ]) {
        final fixture = NextFixture(
          (_) => http.Response(
            jsonEncode({'status': entry.$1, 'code': entry.$2}),
            entry.$1,
          ),
        );
        addTearDown(fixture.dispose);
        await expectLater(
          NextLiteratureRepository(fixture.client).readChapter(9, 11),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'status', entry.$1)
                .having((e) => e.errorCode, 'code', entry.$2),
          ),
        );
      }
    },
  );
  test('invalidation does not evade the bound on active reads', () async {
    final gate = Completer<Object>();
    final fixture = NextFixture((_) => gate.future);
    addTearDown(fixture.dispose);
    final source = NextLiteratureRepository(fixture.client);
    final checks = [
      for (var i = 1; i <= 4; i++)
        expectLater(source.readChapter(9, i), throwsA(isA<ApiException>())),
    ];
    source.clear();
    await expectLater(source.readChapter(9, 11), throwsA(isA<ApiException>()));
    gate.complete(chapterJson(11));
    await Future.wait(checks);
    expect(fixture.requests, hasLength(4));
  });

  test(
    'reading progress GET parses saved progress and returns null when server data is null',
    () async {
      Object? response = {
        'articleId': '9',
        'chapterId': '12',
        'scrollRatio': 1.4,
        'updatedAt': '2026-09-27T12:00:00Z',
      };
      final fixture = NextFixture((_) => response);
      addTearDown(fixture.dispose);
      await fixture.session.login('reader', 'fixture');
      final source = NextLiteratureRepository(fixture.client);

      final loaded = await source.fetchReadingProgress(9);
      expect(loaded, isNotNull);
      expect(loaded!.articleId, 9);
      expect(loaded.chapterId, 12);
      expect(loaded.scrollRatio, 1.0);
      expect(loaded.updatedAt, DateTime.utc(2026, 9, 27, 12));
      expect(
        fixture.requests.last.url.path,
        '/api/v1/content/articles/9/reading/progress',
      );
      expect(fixture.requests.last.method, 'GET');

      response = null;
      expect(await source.fetchReadingProgress(9), isNull);
    },
  );

  test(
    'reading progress PUT sends integer chapterId, clamped scrollRatio, and ISO updatedAt',
    () async {
      final fixture = NextFixture(
        (_) => {
          'articleId': '9',
          'chapterId': '12',
          'scrollRatio': 0.65,
          'updatedAt': '2026-09-27T12:30:00Z',
        },
      );
      addTearDown(fixture.dispose);
      await fixture.session.login('reader', 'fixture');
      final source = NextLiteratureRepository(fixture.client);

      final saved = await source.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 9,
          chapterId: 12,
          scrollRatio: 0.65,
          updatedAt: DateTime.utc(2026, 9, 27, 12, 30),
        ),
      );
      expect(saved.articleId, 9);
      expect(saved.chapterId, 12);
      expect(saved.scrollRatio, 0.65);
      final req = fixture.requests.single;
      expect(req.method, 'PUT');
      expect(req.url.path, '/api/v1/content/articles/9/reading/progress');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['chapterId'], 12);
      expect(body['scrollRatio'], 0.65);
      expect(body['updatedAt'], '2026-09-27T12:30:00.000Z');
    },
  );

  test(
    'reading progress endpoints require login and reject mismatched articleId',
    () async {
      final fixture = NextFixture(
        (_) => {
          'articleId': '99',
          'chapterId': '12',
          'scrollRatio': 0.25,
          'updatedAt': '2026-09-27T12:00:00Z',
        },
      );
      addTearDown(fixture.dispose);
      final source = NextLiteratureRepository(fixture.client);

      await expectLater(
        source.fetchReadingProgress(9),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
      expect(fixture.requests, isEmpty);

      await fixture.session.login('reader', 'fixture');
      await expectLater(
        source.fetchReadingProgress(9),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test(
    'DemoLiteratureRepository returns null progress and fails offline writes',
    () async {
      final demo = DemoLiteratureRepository();
      expect(await demo.fetchReadingProgress(9), isNull);
      await expectLater(
        demo.saveReadingProgress(
          LiteratureReadingProgress(
            articleId: 9,
            chapterId: 11,
            scrollRatio: 0.3,
            updatedAt: DateTime.utc(2026, 9, 27),
          ),
        ),
        throwsA(isA<ApiException>()),
      );
    },
  );
}
