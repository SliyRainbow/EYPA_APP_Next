import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/domain/models/recommendation_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

void main() {
  test(
    'interest overview, declare, skip, and remove map exact NEXT routes and JSON',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/recommendations/interests') {
          return {
            'options': [
              {'tagId': '101', 'name': '动画', 'selected': true},
              {'tagId': '102', 'name': '插画', 'selected': false},
            ],
            'declared': [
              {'id': '101', 'name': '动画'},
              {'id': '999', 'name': '旧标签'},
            ],
            'onboardingPending': true,
          };
        }
        if (request.method == 'PUT' &&
            request.url.path == '/api/v1/recommendations/interests') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['tagIds'], [101, 102]);
          return {
            'options': [
              {'tagId': '101', 'name': '动画', 'selected': true},
              {'tagId': '102', 'name': '插画', 'selected': true},
            ],
            'declared': [
              {'id': '101', 'name': '动画'},
              {'id': '102', 'name': '插画'},
            ],
            'onboardingPending': false,
          };
        }
        if (request.method == 'PUT' &&
            request.url.path ==
                '/api/v1/recommendations/interests/onboarding') {
          return http.Response('', 204);
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/v1/recommendations/interests/999') {
          return http.Response('', 204);
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextResourceRepository(fixture.client);

      final overview = await repo.interestOverview();
      expect(overview.onboardingPending, isTrue);
      expect(overview.shouldShowOnboarding, isTrue);
      expect(overview.options, hasLength(2));
      expect(overview.options[0].tagId, 101);
      expect(overview.options[0].name, '动画');
      expect(overview.options[0].selected, isTrue);
      expect(overview.declared.map((t) => t.id), [101, 999]);

      final updated = await repo.declareInterests([101, 102, 101, 0, -5]);
      expect(updated.shouldShowOnboarding, isFalse);
      expect(updated.declared.map((t) => t.id), [101, 102]);

      await repo.skipInterestOnboarding();
      await repo.removeDeclaredInterest(999);

      expect(fixture.requests.map((r) => '${r.method} ${r.url.path}'), [
        'GET /api/v1/recommendations/interests',
        'PUT /api/v1/recommendations/interests',
        'PUT /api/v1/recommendations/interests/onboarding',
        'DELETE /api/v1/recommendations/interests/999',
      ]);
    },
  );

  test(
    'recommendation privacy and feedback targets decode exact schemas',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/recommendations/privacy') {
          return {'historyEnabled': true, 'personalizedEnabled': false};
        }
        if (request.method == 'PUT' &&
            request.url.path == '/api/v1/recommendations/privacy') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {'historyEnabled': false, 'personalizedEnabled': true});
          return {'historyEnabled': false, 'personalizedEnabled': true};
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/recommendations/targets/42') {
          return {
            'articleId': '42',
            'author': {'id': '9', 'displayName': '星光作者'},
            'tags': [
              {'id': '101', 'name': '动画'},
              {'id': '102', 'name': '同人短片'},
            ],
          };
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextResourceRepository(fixture.client);

      final privacy = await repo.recommendationPrivacy();
      expect(privacy.historyEnabled, isTrue);
      expect(privacy.personalizedEnabled, isFalse);

      final updatedPrivacy = await repo.updateRecommendationPrivacy(
        const RecommendationPrivacySettings(
          historyEnabled: false,
          personalizedEnabled: true,
        ),
      );
      expect(updatedPrivacy.historyEnabled, isFalse);
      expect(updatedPrivacy.personalizedEnabled, isTrue);

      final targets = await repo.recommendationFeedbackTargets(42);
      expect(targets.articleId, 42);
      expect(targets.author?.id, 9);
      expect(targets.author?.displayName, '星光作者');
      expect(targets.tags.map((t) => (t.id, t.name)), [
        (101, '动画'),
        (102, '同人短片'),
      ]);
    },
  );

  test(
    'negative feedback endpoints for articles, authors, and tags map exact routes and responses',
    () async {
      final fixture = NextFixture((request) {
        final key = '${request.method} ${request.url.path}';
        return switch (key) {
          'PUT /api/v1/recommendations/feedback/articles/11' => http.Response(
            '',
            204,
          ),
          'DELETE /api/v1/recommendations/feedback/articles/11' =>
            http.Response('', 204),
          'DELETE /api/v1/recommendations/feedback/articles' => {'restored': 3},
          'GET /api/v1/recommendations/feedback/articles' => numbered([
            {
              'dismissedAt': '2026-12-29T04:00:00Z',
              'content': nextCard(11, type: 'VIDEO'),
            },
          ], last: false),
          'PUT /api/v1/recommendations/feedback/authors/9' => http.Response(
            '',
            204,
          ),
          'DELETE /api/v1/recommendations/feedback/authors/9' => http.Response(
            '',
            204,
          ),
          'GET /api/v1/recommendations/feedback/authors' => [
            {
              'id': '9',
              'displayName': '星光作者',
              'avatarUrl': 'https://next.example/a.png',
              'mutedAt': '2026-12-29T04:10:00Z',
            },
          ],
          'PUT /api/v1/recommendations/feedback/tags/101' => http.Response(
            '',
            204,
          ),
          'DELETE /api/v1/recommendations/feedback/tags/101' => http.Response(
            '',
            204,
          ),
          'GET /api/v1/recommendations/feedback/tags' => [
            {'id': '101', 'name': '动画', 'mutedAt': '2026-12-29T04:20:00Z'},
          ],
          _ => throw StateError('Unexpected request: $key'),
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextResourceRepository(fixture.client);

      await repo.dismissRecommendationArticle(11);
      final articlesPage = await repo.dismissedRecommendationArticles(
        1,
        size: 15,
      );
      expect(articlesPage.hasMore, isTrue);
      expect(articlesPage.items, hasLength(1));
      expect(articlesPage.items.single.content.id, 11);
      expect(articlesPage.items.single.dismissedAt, '2026-12-29 12:00');
      expect(fixture.requests[1].url.queryParameters, {
        'page': '1',
        'size': '15',
      });

      await repo.restoreRecommendationArticle(11);
      expect(await repo.restoreAllRecommendationArticles(), 3);

      await repo.muteRecommendationAuthor(9);
      final authors = await repo.mutedRecommendationAuthors();
      expect(authors, hasLength(1));
      expect(authors.single.id, 9);
      expect(authors.single.displayName, '星光作者');
      expect(authors.single.avatarUrl, 'https://next.example/a.png');
      expect(authors.single.mutedAt, '2026-12-29 12:10');
      await repo.unmuteRecommendationAuthor(9);

      await repo.muteRecommendationTag(101);
      final tags = await repo.mutedRecommendationTags();
      expect(tags, hasLength(1));
      expect(tags.single.id, 101);
      expect(tags.single.name, '动画');
      expect(tags.single.mutedAt, '2026-12-29 12:20');
      await repo.unmuteRecommendationTag(101);
    },
  );

  test(
    'session generation guard rejects stale interest response after logout',
    () async {
      final gate = Completer<Object?>();
      final fixture = NextFixture((request) => gate.future);
      addTearDown(fixture.dispose);
      await fixture.session.authorize();
      final repo = NextResourceRepository(fixture.client);

      final expectation = expectLater(
        repo.interestOverview(),
        throwsA(isA<ApiException>()),
      );
      await fixture.session.logout();
      gate.complete({'options': [], 'declared': [], 'onboardingPending': true});

      await expectation;
    },
  );
}
