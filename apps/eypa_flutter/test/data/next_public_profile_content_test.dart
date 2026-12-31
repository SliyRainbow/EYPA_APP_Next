import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_profile_repository.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'NextCommunityRepository.userTopics paginates via NextCursorPager and isolates session generations',
    () async {
      final seenCursors = <String?>[];
      final fixture = NextFixture((request) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/forum/users/42/topics');
        expect(request.url.queryParameters['size'], '20');
        final cursor = request.url.queryParameters['cursor'];
        seenCursors.add(cursor);
        if (cursor == null) {
          return {
            'items': [
              {
                'id': '101',
                'title': '第一页帖子',
                'excerpt': '<p>第一页摘要</p>',
                'boardName': '交流讨论',
                'boardSlug': 'chat',
                'publishedAt': '2026-12-20T08:00:00Z',
                'replyCount': 5,
                'viewCount': 88,
                'scoreTotal': 12,
                'author': {'id': '42', 'displayName': '创作者A', 'avatarUrl': ''},
              },
            ],
            'nextCursor': 'cursor-page-2',
            'hasMore': true,
          };
        }
        expect(cursor, 'cursor-page-2');
        return {
          'items': [
            {
              'id': '102',
              'title': '第二页帖子',
              'excerpt': '<p>第二页摘要</p>',
              'boardName': '资源交流',
              'boardSlug': 'resources',
              'publishedAt': '2026-12-19T08:00:00Z',
              'replyCount': 2,
              'viewCount': 30,
              'scoreTotal': 3,
              'author': {'id': '42', 'displayName': '创作者A', 'avatarUrl': ''},
            },
          ],
          'nextCursor': null,
          'hasMore': false,
        };
      });

      final repo = NextCommunityRepository(fixture.client);

      final page1 = await repo.userTopics(42, 1);
      expect(page1.items, hasLength(1));
      expect(page1.items.single.id, 101);
      expect(page1.items.single.title, '第一页帖子');
      expect(page1.items.single.plate, '交流讨论');
      expect(page1.hasMore, isTrue);

      final page2 = await repo.userTopics(42, 2);
      expect(page2.items, hasLength(1));
      expect(page2.items.single.id, 102);
      expect(page2.items.single.title, '第二页帖子');
      expect(page2.hasMore, isFalse);
      expect(seenCursors, [null, 'cursor-page-2']);

      // Refreshing page 1 resets cursor back to null.
      final refreshed = await repo.userTopics(42, 1);
      expect(refreshed.items.single.id, 101);
      expect(seenCursors.last, isNull);
    },
  );

  test(
    'NextCommentRepository.userComments uses numbered pagination and decodes UserProfileComment',
    () async {
      final seenPages = <String?>[];
      final fixture = NextFixture((request) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/interaction/users/42/comments');
        expect(request.url.queryParameters['size'], '20');
        final page = request.url.queryParameters['page'];
        seenPages.add(page);
        if (page == '1') {
          return numbered([
            {
              'id': '901',
              'content': '<p>很棒的作品！</p>',
              'createTime': '2026-12-20T09:30:00Z',
              'articleId': '501',
              'articleTitle': '星光回响 MV',
              'articleType': 'VIDEO',
              'articleCover': '/api/v1/media/88/content',
              'articleSummary': '同人动画剪辑',
              'articleAuthorName': '导演甲',
              'likeCount': 14,
              'replyToUser': '观众乙',
              'replyExcerpt': '前排支持',
            },
          ], last: false);
        }
        return numbered([
          {
            'id': '902',
            'content': '第二页评论',
            'createTime': '2026-12-18T12:00:00Z',
            'articleId': '502',
            'articleTitle': '同人短篇集',
            'articleType': 'LITERATURE',
            'likeCount': 0,
          },
        ], last: true);
      });

      final repo = NextCommentRepository(fixture.client);

      final page1 = await repo.userComments(42, 1);
      expect(page1.hasMore, isTrue);
      expect(page1.items, hasLength(1));
      final first = page1.items.single;
      expect(first.id, 901);
      expect(first.content, '很棒的作品！');
      expect(first.createdAt, '2026-12-20 17:30');
      expect(first.articleId, 501);
      expect(first.articleTitle, '星光回响 MV');
      expect(first.articleKind, ResourceKind.video);
      expect(first.articleCover, '/api/v1/media/88/content');
      expect(first.articleSummary, '同人动画剪辑');
      expect(first.articleAuthorName, '导演甲');
      expect(first.likeCount, 14);
      expect(first.replyToUser, '观众乙');
      expect(first.replyExcerpt, '前排支持');
      final summary = first.toResourceSummary();
      expect(summary.id, 501);
      expect(summary.kind, ResourceKind.video);
      expect(summary.title, '星光回响 MV');

      final page2 = await repo.userComments(42, 2);
      expect(page2.hasMore, isFalse);
      expect(page2.items.single.id, 902);
      expect(page2.items.single.articleKind, ResourceKind.article);
      expect(seenPages, ['1', '2']);
    },
  );

  test(
    'NextProfileRepository.get decodes optional storefront metadata when present and handles null/absent',
    () async {
      final fixture = NextFixture((request) {
        expect(request.method, 'GET');
        if (request.url.path == '/api/v1/users/42') {
          return {
            'id': '42',
            'nickname': '星光创作者',
            'bio': '同人周边与音乐制作',
            'storefront': {
              'merchantId': '7001',
              'shopName': '星光 &amp; 周边社',
              'activeProductCount': 8,
            },
          };
        }
        if (request.url.path == '/api/v1/users/43') {
          return {'id': '43', 'nickname': '普通用户', 'storefront': null};
        }
        if (request.url.path == '/api/v1/users/44') {
          return {
            'id': '44',
            'nickname': '无字段用户',
            'storefront': {'merchantId': '0', 'shopName': '无效店铺'},
          };
        }
        return {'id': '45', 'nickname': '新开小店'};
      });

      final repo = NextProfileRepository(fixture.client);

      final withStorefront = await repo.get(42);
      expect(withStorefront.id, 42);
      expect(withStorefront.storefront, isNotNull);
      expect(withStorefront.storefront!.merchantId, 7001);
      expect(withStorefront.storefront!.shopName, '星光 & 周边社');
      expect(withStorefront.storefront!.activeProductCount, 8);

      final withNullStorefront = await repo.get(43);
      expect(withNullStorefront.id, 43);
      expect(withNullStorefront.storefront, isNull);

      final withInvalidMerchantId = await repo.get(44);
      expect(withInvalidMerchantId.id, 44);
      expect(withInvalidMerchantId.storefront, isNull);

      final withoutStorefrontField = await repo.get(45);
      expect(withoutStorefrontField.id, 45);
      expect(withoutStorefrontField.storefront, isNull);
    },
  );
}
