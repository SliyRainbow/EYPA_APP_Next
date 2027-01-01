import 'dart:convert';
import 'dart:typed_data';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_error.dart';
import 'package:eypa/data/next/next_media_uploader.dart';
import 'package:eypa/data/next/next_profile_repository.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/next_response.dart';
import 'package:eypa/data/next/next_smilies.dart';
import 'package:eypa/data/next/next_user_center_repository.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;

import '../support/next_fixture.dart';

void main() {
  final uuidV4Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  test(
    'nextUuidV4 generates valid RFC 4122 UUID v4 and NextMediaUploader attaches it to Idempotency-Key',
    () async {
      for (var i = 0; i < 8; i++) {
        expect(nextUuidV4(), matches(uuidV4Pattern));
      }
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/uploads') {
          expect(
            request.headers['Idempotency-Key'],
            allOf(isNotNull, matches(uuidV4Pattern)),
          );
          return {'status': 'COMPLETED', 'assetId': '701'};
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final uploader = NextMediaUploader(fixture.client);
      final assetUrl = await uploader.uploadPublicImage(
        UploadableImage(
          bytes: Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47]),
          fileName: 'avatar.png',
          mimeType: 'image/png',
        ),
      );
      expect(assetUrl, '/api/v1/media/701/content');
    },
  );

  test(
    'profile mapping separates MM-DD birthdayMonthDay from ISO birthday and normalizes SECRET gender to UNKNOWN',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/me/profile' &&
            request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body['gender'], 'UNKNOWN');
          expect(body['birthday'], '2004-05-12');
          return {
            'id': '1',
            'nickname': '云宝',
            'gender': 'UNKNOWN',
            'birthday': '2004-05-12',
          };
        }
        if (request.url.path == '/api/v1/me/privacy') {
          if (request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, Object?>;
            expect(body['directMessagePolicy'], 'MUTUAL_FOLLOW');
            expect(body['followerListPublic'], isFalse);
          }
          return {
            'directMessagePolicy': 'MUTUAL_FOLLOW',
            'followerListPublic': false,
            'followingListPublic': true,
            'birthdayPublic': false,
            'profileVisibility': 'PRIVATE',
          };
        }
        if (request.url.path == '/api/v1/me/blocks') {
          return [
            {
              'userId': '12',
              'username': 'passerby',
              'nickname': '路人甲',
              'blockedAt': '2026-12-20T09:00:00Z',
            },
          ];
        }
        if (request.url.path == '/api/v1/me/blocks/12') {
          return {
            'blocked': request.method == 'GET' || request.method == 'PUT',
          };
        }
        return {
          'id': '9',
          'nickname': '云宝',
          'birthday': '05-12',
          'standing': 'MUTED',
          'followerListVisible': false,
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final repo = NextProfileRepository(fixture.client);

      final publicUser = await repo.get(9);
      expect(publicUser.birthday, '');
      expect(publicUser.birthdayMonthDay, '05-12');
      expect(publicUser.standing, 'MUTED');
      expect(publicUser.followerListVisible, isFalse);

      await expectLater(
        repo.updateMyProfile(const UserProfilePatch(birthday: '05-12')),
        throwsA(isA<ApiException>()),
      );

      final updated = await repo.updateMyProfile(
        const UserProfilePatch(gender: 'SECRET', birthday: '2004-05-12'),
      );
      expect(updated.birthday, '2004-05-12');

      final privacy = await repo.updatePrivacySettings(
        const UserPrivacySettings(
          directMessagePolicy: DirectMessagePolicy.mutualFollow,
          followerListPublic: false,
          birthdayPublic: false,
          profileVisibility: ProfileVisibilityLevel.privateProfile,
        ),
      );
      expect(privacy.directMessagePolicy, DirectMessagePolicy.mutualFollow);
      expect(privacy.followerListPublic, isFalse);
      expect((await repo.blockedUsers()).single.userId, 12);
      expect(await repo.isBlocked(12), isTrue);
    },
  );

  test(
    'RFC 9457 domain codes and safe CJK business details map cleanly without leaking secrets',
    () {
      expect(
        nextApiError(409, {
          'code': 'content_pass.shorter_pass_unconfirmed',
        }).message,
        contains('有效期将缩短'),
      );
      expect(
        nextApiError(409, {'code': 'commerce.order.price_changed'}).message,
        contains('价格已变动'),
      );
      expect(
        nextApiError(400, {
          'code': 'api.invalid_request',
          'detail': '单次最多选择 3 个投票选项',
        }).message,
        '单次最多选择 3 个投票选项',
      );
      expect(
        nextApiError(400, {
          'code': 'api.invalid_request',
          'detail': 'Bearer secret-token https://internal.local',
        }).message,
        '请求无法处理，请检查输入',
      );
    },
  );

  test(
    'expandSmiliesInFragment expands catalog shortcodes in text nodes while leaving code and attributes untouched',
    () {
      const raw =
          '<p title="[g=经典/aini.gif]">你好 [g=经典/aini.gif] <code>[g=经典/aini.gif]</code></p>';
      final fragment = html.parseFragment(raw);
      expandSmiliesInFragment(fragment);
      final expanded = fragment.outerHtml;
      expect(expanded, contains('title="[g=经典/aini.gif]"'));
      expect(expanded, contains('<code>[g=经典/aini.gif]</code>'));
      expect(
        expanded,
        contains('data-eypa-smiley="assets/smilies/classic/aini.gif"'),
      );
    },
  );

  test(
    'comment child cursor avoids duplicating inline replies and nested reply targets rootParentId',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect('${body['parentId']}', '10');
          expect('${body['replyToUserId']}', '22');
          return {'id': '15', 'content': '<p>ok</p>'};
        }
        if (request.url.path.endsWith('/comments/10/replies')) {
          expect(request.url.queryParameters['cursor'], '13');
          return cursorPage([
            {
              'id': '14',
              'userId': '23',
              'author': {'id': '23', 'displayName': '四楼'},
              'contentHtml': '<p>续页回复</p>',
            },
          ]);
        }
        return cursorPage([
          {
            'id': '10',
            'userId': '20',
            'author': {'id': '20', 'displayName': '楼主'},
            'contentHtml': '<p>主楼</p>',
            'replyCount': 4,
            'children': [
              {
                'id': '11',
                'userId': '21',
                'author': {'id': '21', 'displayName': '二楼'},
                'contentHtml': '<p>子1</p>',
              },
              {
                'id': '12',
                'userId': '22',
                'author': {'id': '22', 'displayName': '三楼'},
                'contentHtml': '<p>子2</p>',
              },
              {
                'id': '13',
                'userId': '22',
                'author': {'id': '22', 'displayName': '三楼'},
                'contentHtml': '<p>子3</p>',
              },
            ],
          },
        ]);
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final repo = NextCommentRepository(fixture.client);
      final roots = (await repo.page(42, 1)).items;
      expect(roots.single.remainingReplies, 1);

      final more = await repo.childReplies(42, 10, 1);
      expect(more.items.single.id, 14);

      await repo.submit(42, '回复子楼层', parentId: 12);
    },
  );

  test(
    'forum topic edit version, polls, accepted reply and board follow match NEXT v1',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/forum/topics/55' &&
            request.method == 'PUT') {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body['version'], 3);
          return {
            'id': '55',
            'version': 4,
            'title': body['title'],
            'contentHtml': body['content'],
            'board': {'id': '1', 'slug': 'qa', 'name': '问答互助'},
          };
        }
        if (request.url.path == '/api/v1/forum/topics/55/poll/votes') {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body['optionIds'], [2]);
          return {
            'id': '80',
            'kind': 'SINGLE',
            'voterCount': 5,
            'votedOptionIds': ['2'],
            'options': [
              {'id': '1', 'label': 'A', 'voteCount': 2},
              {'id': '2', 'label': 'B', 'voteCount': 3},
            ],
          };
        }
        if (request.url.path == '/api/v1/forum/topics/55/accept/99') {
          expect(request.method, 'POST');
          return null;
        }
        if (request.url.path == '/api/v1/forum/boards/qa/follow') {
          return {'followed': request.method == 'PUT', 'count': 18};
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final repo = NextCommunityRepository(fixture.client);

      final edited = await repo.updateTopic(
        55,
        UpdateForumTopic(title: '更新标题', content: '新正文', version: 3),
      );
      expect(edited.version, 4);

      final poll = await repo.votePoll(55, const [2]);
      expect(poll.hasVoted, isTrue);
      expect(poll.totalOptionVotes, 5);

      await repo.acceptReply(55, 99);
      final followState = await repo.setBoardFollowing('qa', true);
      expect(followState.followed, isTrue);
      expect(followState.count, 18);
    },
  );

  test(
    'taxonomy terms, lowercase category key feed, search suggest/overview, collection visibility and episode danmaku match NEXT v1',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/content/taxonomy') {
          return {
            'terms': [
              {
                'id': '101',
                'articleType': 'VIDEO',
                'key': 'fan-animation',
                'nameZh': '同人动画',
              },
              {
                'id': '102',
                'articleType': 'VIDEO',
                'parentId': '101',
                'key': 'pmv',
                'nameZh': 'PMV',
              },
            ],
          };
        }
        if (request.url.path == '/api/v1/content/feed') {
          expect(request.url.queryParameters['type'], 'VIDEO');
          expect(request.url.queryParameters['category'], 'pmv');
          return cursorPage([
            {
              'id': '300',
              'type': 'VIDEO',
              'title': 'PMV 精选',
              'author': {'id': '1', 'displayName': 'UP'},
            },
          ]);
        }
        if (request.url.path == '/api/v1/search/suggest') {
          return ['暮光闪闪', '暮光城堡'];
        }
        if (request.url.path == '/api/v1/search/overview') {
          return {'videoCount': 12, 'topicCount': 4, 'userCount': 2};
        }
        if (request.url.path == '/api/v1/collections/default/settings') {
          if (request.method == 'PUT') {
            expect(jsonDecode(request.body), {'visibility': 'PRIVATE'});
            return {'visibility': 'PRIVATE'};
          }
          return {'visibility': 'PUBLIC'};
        }
        if (request.url.path == '/api/v1/content/videos/episodes/88/danmaku') {
          return {
            'items': [
              {'time': 2.5, 'mode': 1, 'color': '#FFD700', 'text': '前方高能'},
            ],
            'hasMore': false,
          };
        }
        if (request.url.path == '/api/v1/content/videos/episodes/88/watching') {
          return {'watching': 7};
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final repo = NextResourceRepository(fixture.client);

      final terms = await repo.taxonomyTerms(kind: ResourceKind.video);
      expect(terms, hasLength(2));
      expect(terms.last.parentId, 101);
      expect(terms.last.key, 'pmv');

      final feed = await repo.categoryFeed(
        1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
      );
      expect(feed.items.single.title, 'PMV 精选');

      expect(await repo.searchSuggestions('暮光'), ['暮光闪闪', '暮光城堡']);
      final overview = await repo.searchOverview('小马');
      expect(overview, isNotNull);
      expect(overview!.videoCount, 12);
      expect(overview.topicCount, 4);

      expect(
        await repo.setDefaultCollectionVisibility(
          CollectionVisibility.privateCollection,
        ),
        CollectionVisibility.privateCollection,
      );
      final danmaku = await repo.fetchEpisodeDanmaku(88);
      expect(danmaku.single.mode, 1);
      expect(danmaku.single.timeSeconds, 2.5);
      expect(await repo.fetchEpisodeWatching(88), 7);
    },
  );

  test(
    'access pass acceptShorterPass, decorations shop/equip and storefront mall checkouts match NEXT v1',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/me/pass') {
          return {
            'pass': {
              'rating': 'TEEN',
              'name': '月度通行证',
              'expiresAt': '2027-01-20T00:00:00Z',
              'active': true,
            },
            'plans': [
              {
                'id': '1',
                'name': '成人月度通行证',
                'rating': 'ADULT',
                'durationDays': 30,
                'priceAmount': '18.00',
                'change': 'UPGRADE',
                'shortensCurrent': true,
              },
            ],
          };
        }
        if (request.url.path == '/api/v1/me/pass/purchases') {
          expect(request.headers['Idempotency-Key'], matches(uuidV4Pattern));
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body['acceptShorterPass'], isTrue);
          return {
            'purchaseNo': 'PASS-001',
            'planId': '1',
            'paymentMethod': 'BALANCE',
            'paidAmount': '18.00',
          };
        }
        if (request.url.path == '/api/v1/decorations/shop') {
          return numbered([
            {
              'id': '301',
              'kind': 'AVATAR_FRAME',
              'name': '星光头像框',
              'pricePoints': 120,
            },
          ]);
        }
        if (request.url.path == '/api/v1/me/decorations/equipped') {
          expect(jsonDecode(request.body), {'itemId': '301'});
          return {
            'avatarFrame': {'imageUrl': '/api/v1/media/90/content'},
          };
        }
        if (request.url.path == '/api/v1/commerce/storefront/products') {
          return numbered([
            {'id': '901', 'title': '暮光闪闪亚克力立牌', 'minPriceAmount': '39.00'},
          ]);
        }
        if (request.url.path == '/api/v1/checkouts' &&
            request.method == 'POST') {
          expect(request.headers['Idempotency-Key'], matches(uuidV4Pattern));
          return [
            {
              'id': '6001',
              'orderNo': 'ORD-6001',
              'merchantId': '1',
              'status': 'PENDING_PAYMENT',
              'totalAmount': '39.00',
              'cashPayable': true,
            },
          ];
        }
        if (request.url.path == '/api/v1/commerce/orders/6001/pay') {
          return {
            'id': '6001',
            'orderNo': 'ORD-6001',
            'merchantId': '1',
            'status': 'PAID',
            'totalAmount': '39.00',
            'lines': [],
          };
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');

      final center = NextUserCenterRepository(fixture.client);
      final overview = await center.passOverview();
      expect(overview.pass?.active, isTrue);
      expect(overview.plans.single.shortensCurrent, isTrue);
      final receipt = await center.purchasePass(
        planId: 1,
        method: WalletPaymentMethod.balance,
        confirmedPrice: '18.00',
        acceptShorterPass: true,
        ageAttested: true,
      );
      expect(receipt.purchaseNo, 'PASS-001');

      final shop = await center.decorationShop(1);
      expect(shop.items.single.kind, DecorationKind.avatarFrame);
      final equipped = await center.equipDecoration(301);
      expect(equipped.avatarFrameUrl, '/api/v1/media/90/content');

      final commerce = NextCommerceRepository(fixture.client);
      final products = await commerce.products(1);
      expect(products.items.single.title, '暮光闪闪亚克力立牌');
      final created = await commerce.checkout(
        addressId: 1,
        items: const [(skuId: 1001, quantity: 1)],
        quotes: const [
          OrderQuote(
            merchantId: 1,
            cashPayable: true,
            pointsPayable: false,
            totalAmount: '39.00',
          ),
        ],
      );
      expect(created.single.status, OrderStatus.pendingPayment);
      final paid = await commerce.payOrderWithWallet(6001, usePoints: false);
      expect(paid.status, OrderStatus.paid);
    },
  );

  test(
    'commerce product detail decodes videoUrl, regularPricePoints/Amount, shop profile and paged evaluations',
    () async {
      final evaluationQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/commerce/storefront/products/902') {
          return {
            'id': '902',
            'title': 'FoE系列挂件',
            'videoUrl': '/api/v1/media/888/content',
            'coverUrl': '/api/v1/media/801/content',
            'imageUrls': ['/api/v1/media/801/content'],
            'merchantId': 7,
            'merchantName': '夜流的小铺',
            'minPricePoints': 2000,
            'originalPoints': 4000,
            'productDiscount': {'name': '马聚特惠', 'rate': '0.5'},
            'skus': [
              {
                'id': 11,
                'displayName': 'PP小型挂饰',
                'pricePoints': 2000,
                'regularPricePoints': 4000,
                'stockQuantity': 6,
                'acceptsPoints': true,
                'active': true,
              },
            ],
          };
        }
        if (request.url.path == '/api/v1/commerce/storefront/shops/7') {
          return {
            'id': '7',
            'displayName': '夜流的小铺',
            'summary': '专注小马同人亚克力与金属周边制作',
            'avatarUrl': '/api/v1/media/77/content',
          };
        }
        if (request.url.path ==
            '/api/v1/commerce/storefront/products/902/evaluations/summary') {
          return {
            'total': 18,
            'averageScore': 4.4,
            'positive': 13,
            'neutral': 3,
            'negative': 2,
            'withImages': 6,
          };
        }
        if (request.url.path ==
            '/api/v1/commerce/storefront/products/902/evaluations') {
          evaluationQueries.add(
            Map<String, String>.from(request.url.queryParameters),
          );
          return numbered([
            {
              'id': '501',
              'score': 5,
              'author': {'displayName': '紫悦'},
              'content': '挂件双面印刷很清晰',
              'skuName': 'PP小型挂饰',
              'reply': {'content': '谢谢返图支持！'},
            },
          ]);
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      });
      addTearDown(fixture.dispose);

      final commerce = NextCommerceRepository(fixture.client);
      final detail = await commerce.productDetail(902);
      expect(detail.videoUrl, '/api/v1/media/888/content');
      expect(detail.originalPoints, 4000);
      expect(detail.skus.single.effectiveOriginalPoints, 4000);
      expect(detail.skus.single.savedPoints, 2000);

      final shop = await commerce.shopProfile(7);
      expect(shop?.summary, '专注小马同人亚克力与金属周边制作');

      final summary = await commerce.evaluationSummary(902);
      expect(summary.total, 18);
      expect(summary.averageScore, 4.4);
      expect(summary.positive, 13);
      expect(summary.neutral, 3);
      expect(summary.negative, 2);
      expect(summary.withImages, 6);
      expect(summary.countFor(ProductEvaluationFilter.all), 18);
      expect(summary.countFor(ProductEvaluationFilter.withImages), 6);
      expect(summary.countFor(ProductEvaluationFilter.positive), 13);
      expect(summary.countFor(ProductEvaluationFilter.neutral), 3);
      expect(summary.countFor(ProductEvaluationFilter.negative), 2);

      final evalPage = await commerce.evaluations(902, 1);
      expect(evalPage.items.single.replyContent, '谢谢返图支持！');

      await commerce.evaluations(
        902,
        2,
        filter: ProductEvaluationFilter.withImages,
      );
      await commerce.evaluations(
        902,
        1,
        filter: ProductEvaluationFilter.neutral,
      );
      await commerce.evaluations(
        902,
        1,
        filter: ProductEvaluationFilter.negative,
      );

      expect(evaluationQueries, [
        {'page': '1', 'size': '15', 'filter': 'all'},
        {'page': '2', 'size': '15', 'filter': 'with_images'},
        {'page': '1', 'size': '15', 'filter': 'neutral'},
        {'page': '1', 'size': '15', 'filter': 'negative'},
      ]);
    },
  );

  test(
    'categoryFeed forwards sort query parameter and isolates cursor cache keys per sort mode',
    () async {
      final calls = <Map<String, Object?>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/content/feed') {
          final q = Map<String, String>.from(request.url.queryParameters);
          calls.add({'path': request.url.path, 'query': q});
          final sort = q['sort'] ?? 'latest';
          final cursor = q['cursor'];
          if (cursor == null) {
            return {
              'items': [
                {
                  'id': sort == 'trending' ? 201 : 101,
                  'type': 'VIDEO',
                  'title': '$sort-page-1',
                  'author': {'id': 1, 'displayName': 'Author'},
                },
              ],
              'nextCursor': 'cursor-$sort-2',
              'hasMore': true,
            };
          }
          return {
            'items': [
              {
                'id': sort == 'trending' ? 202 : 102,
                'type': 'VIDEO',
                'title': '$sort-page-2-$cursor',
                'author': {'id': 1, 'displayName': 'Author'},
              },
            ],
            'nextCursor': null,
            'hasMore': false,
          };
        }
        if (request.url.path == '/api/v1/recommendations') {
          final q = Map<String, String>.from(request.url.queryParameters);
          calls.add({'path': request.url.path, 'query': q});
          final cursor = q['cursor'];
          if (cursor == null) {
            return {
              'items': [
                {
                  'id': 301,
                  'type': 'VIDEO',
                  'title': 'recommended-page-1',
                  'author': {'id': 1, 'displayName': 'Author'},
                },
              ],
              'nextCursor': 'cursor-recommended-2',
              'hasMore': true,
            };
          }
          return {
            'items': [
              {
                'id': 302,
                'type': 'VIDEO',
                'title': 'recommended-page-2-$cursor',
                'author': {'id': 1, 'displayName': 'Author'},
              },
            ],
            'nextCursor': null,
            'hasMore': false,
          };
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      final repo = NextResourceRepository(fixture.client);

      // Default sort is 'latest'.
      final latestPage1 = await repo.categoryFeed(
        1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
      );
      expect(latestPage1.items.single.title, 'latest-page-1');

      // Switch to 'trending' page 1: must NOT reuse 'latest' cursor.
      final trendingPage1 = await repo.categoryFeed(
        1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'trending',
      );
      expect(trendingPage1.items.single.title, 'trending-page-1');

      // Load 'latest' page 2: must still use 'cursor-latest-2' (cache isolated from trending).
      final latestPage2 = await repo.categoryFeed(
        2,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'latest',
      );
      expect(latestPage2.items.single.title, 'latest-page-2-cursor-latest-2');

      // Load 'trending' page 2: must use 'cursor-trending-2'.
      final trendingPage2 = await repo.categoryFeed(
        2,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'trending',
      );
      expect(
        trendingPage2.items.single.title,
        'trending-page-2-cursor-trending-2',
      );

      // Load 'recommended' page 1 and page 2: routed to /api/v1/recommendations.
      final recPage1 = await repo.categoryFeed(
        1,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'recommended',
      );
      expect(recPage1.items.single.title, 'recommended-page-1');
      final recPage2 = await repo.categoryFeed(
        2,
        category: ResourceKind.video.index,
        taxonomyKey: 'pmv',
        sort: 'recommended',
      );
      expect(
        recPage2.items.single.title,
        'recommended-page-2-cursor-recommended-2',
      );

      // Unknown sort falls back to 'latest'.
      await repo.categoryFeed(
        1,
        category: ResourceKind.video.index,
        sort: 'unknown',
      );

      expect(calls, [
        {
          'path': '/api/v1/content/feed',
          'query': {
            'type': 'VIDEO',
            'sort': 'latest',
            'size': '20',
            'category': 'pmv',
          },
        },
        {
          'path': '/api/v1/content/feed',
          'query': {
            'type': 'VIDEO',
            'sort': 'trending',
            'size': '20',
            'category': 'pmv',
          },
        },
        {
          'path': '/api/v1/content/feed',
          'query': {
            'type': 'VIDEO',
            'sort': 'latest',
            'size': '20',
            'category': 'pmv',
            'cursor': 'cursor-latest-2',
          },
        },
        {
          'path': '/api/v1/content/feed',
          'query': {
            'type': 'VIDEO',
            'sort': 'trending',
            'size': '20',
            'category': 'pmv',
            'cursor': 'cursor-trending-2',
          },
        },
        {
          'path': '/api/v1/recommendations',
          'query': {'type': 'VIDEO', 'size': '20', 'category': 'pmv'},
        },
        {
          'path': '/api/v1/recommendations',
          'query': {
            'type': 'VIDEO',
            'size': '20',
            'category': 'pmv',
            'cursor': 'cursor-recommended-2',
          },
        },
        {
          'path': '/api/v1/content/feed',
          'query': {'type': 'VIDEO', 'sort': 'latest', 'size': '20'},
        },
      ]);
    },
  );

  test(
    'categoryFeed routes recommended sort to /api/v1/recommendations with and without taxonomyKey',
    () async {
      final calls = <Map<String, Object?>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/recommendations') {
          final q = Map<String, String>.from(request.url.queryParameters);
          calls.add({'path': request.url.path, 'query': q});
          final cat = q['category'] ?? 'all';
          final cursor = q['cursor'];
          return {
            'items': [
              {
                'id': cursor == null ? 401 : 402,
                'type': 'MUSIC',
                'title': cursor == null ? 'rec-$cat-1' : 'rec-$cat-2-$cursor',
                'author': {'id': 1, 'displayName': 'Author'},
              },
            ],
            'nextCursor': cursor == null ? 'cur-$cat-2' : null,
            'hasMore': cursor == null,
          };
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      final repo = NextResourceRepository(fixture.client);

      final allPage1 = await repo.categoryFeed(
        1,
        category: ResourceKind.music.index,
        sort: 'recommended',
      );
      expect(allPage1.items.single.title, 'rec-all-1');

      final subPage1 = await repo.categoryFeed(
        1,
        category: ResourceKind.music.index,
        taxonomyKey: ' OST ',
        sort: 'RECOMMENDED',
      );
      expect(subPage1.items.single.title, 'rec-ost-1');

      // Cursor cache keys stay isolated between no-key and taxonomyKey.
      final allPage2 = await repo.categoryFeed(
        2,
        category: ResourceKind.music.index,
        sort: 'recommended',
      );
      expect(allPage2.items.single.title, 'rec-all-2-cur-all-2');

      final subPage2 = await repo.categoryFeed(
        2,
        category: ResourceKind.music.index,
        taxonomyKey: 'ost',
        sort: 'recommended',
      );
      expect(subPage2.items.single.title, 'rec-ost-2-cur-ost-2');

      expect(calls, [
        {
          'path': '/api/v1/recommendations',
          'query': {'type': 'MUSIC', 'size': '20'},
        },
        {
          'path': '/api/v1/recommendations',
          'query': {'type': 'MUSIC', 'size': '20', 'category': 'ost'},
        },
        {
          'path': '/api/v1/recommendations',
          'query': {'type': 'MUSIC', 'size': '20', 'cursor': 'cur-all-2'},
        },
        {
          'path': '/api/v1/recommendations',
          'query': {
            'type': 'MUSIC',
            'size': '20',
            'category': 'ost',
            'cursor': 'cur-ost-2',
          },
        },
      ]);
    },
  );

  test(
    'decodeProfile parses per-type works counts and authorPosts forwards optional type query param',
    () async {
      final profile = decodeProfile({
        'id': 42,
        'nickname': '创作者',
        'contentCount': 15,
        'videoCount': 5,
        'musicCount': 4,
        'galleryCount': 3,
        'gameCount': 2,
        'literatureCount': 1,
      });
      expect(profile.posts, 15);
      expect(profile.videoCount, 5);
      expect(profile.musicCount, 4);
      expect(profile.galleryCount, 3);
      expect(profile.gameCount, 2);
      expect(profile.literatureCount, 1);
      expect(profile.worksCountForKind(ResourceKind.video), 5);
      expect(profile.worksCountForKind(ResourceKind.music), 4);
      expect(profile.worksCountForKind(ResourceKind.gallery), 3);
      expect(profile.worksCountForKind(ResourceKind.game), 2);
      expect(profile.worksCountForKind(ResourceKind.article), 1);

      final queries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/content/authors/42/articles') {
          queries.add(Map<String, String>.from(request.url.queryParameters));
          return {
            'content': [
              {
                'id': 500 + queries.length,
                'type': request.url.queryParameters['type'] ?? 'VIDEO',
                'title': 'Work ${queries.length}',
                'author': {'id': 42, 'displayName': '创作者'},
              },
            ],
            'last': true,
          };
        }
        throw StateError('Unexpected ${request.url.path}');
      });
      addTearDown(fixture.dispose);
      final repo = NextResourceRepository(fixture.client);

      await repo.authorPosts(42, 1);
      await repo.authorPosts(42, 1, type: ResourceKind.video);
      await repo.authorPosts(42, 1, type: ResourceKind.music);
      await repo.authorPosts(42, 1, type: ResourceKind.gallery);
      await repo.authorPosts(42, 1, type: ResourceKind.game);
      await repo.authorPosts(42, 2, type: ResourceKind.article);

      expect(queries, [
        {'page': '1', 'size': '20'},
        {'page': '1', 'size': '20', 'type': 'VIDEO'},
        {'page': '1', 'size': '20', 'type': 'MUSIC'},
        {'page': '1', 'size': '20', 'type': 'GALLERY'},
        {'page': '1', 'size': '20', 'type': 'GAME'},
        {'page': '2', 'size': '20', 'type': 'LITERATURE'},
      ]);
    },
  );
}
