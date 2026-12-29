import 'dart:convert';
import 'dart:typed_data';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_profile_repository.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/next_user_center_repository.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'user center maps growth stats, check-in calendar, signIn, history and site documents',
    () async {
      final fixture = NextFixture((request) {
        switch (request.url.path) {
          case '/api/v1/growth/stats':
            return {
              'currentLevel': 4,
              'currentExp': 480,
              'nextLevelExp': 800,
              'expToNextLevel': 320,
              'dailyTasks': [
                {
                  'name': '每日签到',
                  'description': '签到一次',
                  'rewardExp': 15,
                  'rewardPoints': 10,
                  'doneCount': 1,
                  'totalCount': 1,
                  'finished': true,
                },
              ],
              'onceTasks': [
                {
                  'name': '完善资料',
                  'description': '设置头像与简介',
                  'rewardExp': 50,
                  'rewardPoints': 20,
                  'doneCount': 0,
                  'totalCount': 1,
                  'finished': false,
                },
              ],
            };
          case '/api/v1/growth/signin/calendar':
            return {
              'year': 2026,
              'month': 12,
              'daysInMonth': 31,
              'todayDay': 13,
              'firstDayOfWeekMonday': 2,
              'signedToday': false,
              'continueDays': 5,
              'nextRewardPoints': 12,
              'nextRewardExp': 18,
              'signedDays': [9, 10, 11, 12],
            };
          case '/api/v1/growth/signin':
            expect(request.method, 'POST');
            return {
              'signInDate': '2026-12-13',
              'cycleDay': 6,
              'rewardPoints': 12,
              'rewardExp': 18,
              'continueDays': 6,
            };
          case '/api/v1/me/history/42':
            expect(['PUT', 'DELETE'], contains(request.method));
            return {};
          case '/api/v1/me/history':
            if (request.method == 'DELETE') return {};
            return {
              'entries': [
                {
                  'viewedAt': '2026-12-13T10:30:00Z',
                  'content': nextCard(42, type: 'MUSIC'),
                },
              ],
              'hasMore': false,
              'nextCursor': null,
            };
          case '/api/v1/content/documents/categories':
            return [
              {
                'id': '1',
                'slug': 'open-api',
                'title': '开放接口',
                'description': 'OAuth 2.0 与 v1 API 手册',
              },
            ];
          case '/api/v1/content/documents':
            expect(request.url.queryParameters['categoryId'], '1');
            expect(request.url.queryParameters['keyword'], 'OAuth');
            return numbered([
              {
                'id': '11',
                'categoryId': 1,
                'categoryTitle': '开放接口',
                'slug': 'oauth-pkce',
                'title': 'OAuth 2.0 PKCE 授权接入',
                'summary': '公开客户端授权流程',
                'updatedAt': '2026-12-12T08:00:00Z',
              },
            ]);
          case '/api/v1/content/documents/oauth-pkce':
            return {
              'id': '11',
              'categoryTitle': '开放接口',
              'slug': 'oauth-pkce',
              'title': 'OAuth 2.0 PKCE 授权接入',
              'summary': '公开客户端授权流程',
              'bodyHtml': '<h2>PKCE</h2><p>使用 S256 挑战码换取令牌。</p>',
              'updatedAt': '2026-12-12T08:00:00Z',
            };
          default:
            throw StateError('unexpected path ${request.url.path}');
        }
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final repo = NextUserCenterRepository(fixture.client);

      final growth = await repo.growthSummary();
      expect(growth.currentLevel, 4);
      expect(growth.calendar.continueDays, 5);
      expect(growth.calendar.signedDays, [9, 10, 11, 12]);
      expect(growth.dailyTasks.single.finished, isTrue);
      expect(growth.onceTasks.single.name, '完善资料');

      final reward = await repo.signIn();
      expect(reward.rewardPoints, 12);
      expect(reward.continueDays, 6);

      await repo.recordHistory(42);
      final historySlice = await repo.history(1);
      expect(historySlice.items.single.resource.id, 42);
      expect(historySlice.items.single.viewedAt, contains('2026-12-13'));
      await repo.removeHistoryItem(42);
      await repo.clearHistory();

      final categories = await repo.documentCategories();
      expect(categories.single.slug, 'open-api');
      final docs = await repo.documents(1, categoryId: 1, keyword: 'OAuth');
      expect(docs.items.single.slug, 'oauth-pkce');
      final detail = await repo.documentDetail('oauth-pkce');
      expect(detail.bodyHtml, contains('S256'));
    },
  );

  test(
    'forum boards, topic creation, topic favorites and strict profile patch follow /api/v1 schema',
    () async {
      Map<String, Object?>? createdPayload;
      Map<String, Object?>? patchedProfile;
      final fixture = NextFixture((request) {
        switch (request.url.path) {
          case '/api/v1/forum/boards':
            return [
              {
                'id': '3',
                'slug': 'creative',
                'name': '同人创作',
                'description': '同人绘画与音乐交流',
                'topicCount': 18,
                'replyCount': 64,
                'canPost': true,
              },
            ];
          case '/api/v1/forum/topics':
            if (request.method == 'POST') {
              createdPayload =
                  jsonDecode(request.body) as Map<String, Object?>?;
              return {
                'id': '99',
                'title': createdPayload!['title'],
                'boardSlug': createdPayload!['board'],
                'boardName': '同人创作',
                'type': createdPayload!['type'],
                'content': createdPayload!['content'],
                'tags': createdPayload!['tags'],
                'author': {'id': '1', 'displayName': 'first', 'level': 4},
                'createdAt': '2026-12-13T11:00:00Z',
              };
            }
            expect(request.url.queryParameters['board'], 'creative');
            return cursorPage([
              {
                'id': '99',
                'title': '同人编曲心得',
                'boardSlug': 'creative',
                'boardName': '同人创作',
                'type': 'QUESTION',
                'solved': true,
                'tags': ['编曲', 'MLP'],
                'author': {'id': '1', 'displayName': 'first', 'level': 4},
                'createdAt': '2026-12-13T11:00:00Z',
              },
            ]);
          case '/api/v1/me/favorites/topics/99':
            expect(request.method, 'PUT');
            return {'active': true, 'count': 7};
          case '/api/v1/me/profile':
            if (request.method == 'PATCH') {
              patchedProfile =
                  jsonDecode(request.body) as Map<String, Object?>?;
            }
            return {
              'id': '1',
              'displayName': '星光熠熠',
              'bio': '友谊魔法研究者',
              'gender': 'FEMALE',
              'race': '独角兽',
              'location': '小马谷',
              'birthday': '2008-03-22',
              'points': '380',
              'level': 5,
            };
          default:
            throw StateError('unexpected path ${request.url.path}');
        }
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      final community = NextCommunityRepository(fixture.client);
      final boards = await community.boards();
      expect(boards.single.slug, 'creative');

      final filtered = await community.page(1, boardSlug: 'creative');
      expect(filtered.items.single.isQuestion, isTrue);
      expect(filtered.items.single.solved, isTrue);
      expect(filtered.items.single.authorLevel, 4);
      expect(filtered.items.single.tags, ['编曲', 'MLP']);

      final created = await community.createTopic(
        CreateForumTopic(
          boardSlug: 'creative',
          title: '如何制作复古黑胶质感同人曲？',
          content: '求教混音思路[g=小马表情/twilight.png]',
          isQuestion: true,
          tags: const ['编曲'],
        ),
      );
      expect(created.id, 99);
      expect(createdPayload!['board'], 'creative');
      expect(createdPayload!['type'], 'QUESTION');
      expect(createdPayload!['content'], '<p>求教混音思路[g=小马表情/twilight.png]</p>');
      expect(createdPayload!['draft'], isFalse);

      final fav = await community.setTopicFavorite(99, true);
      expect(fav.isFavorited, isTrue);
      expect(fav.count, 7);

      final profiles = NextProfileRepository(fixture.client);
      final updated = await profiles.updateMyProfile(
        const UserProfilePatch(
          nickname: '星光熠熠',
          bio: '友谊魔法研究者',
          gender: 'FEMALE',
          race: '独角兽',
          location: '小马谷',
          birthday: '2008-03-22',
        ),
      );
      expect(patchedProfile!.keys.toSet(), {
        'nickname',
        'bio',
        'gender',
        'race',
        'location',
        'birthday',
      });
      expect(updated.points, '380');
      expect(updated.race, '独角兽');
    },
  );

  test(
    'recommendations map parallel reasons and game links reveal URL and extractionCode',
    () async {
      final fixture = NextFixture((request) {
        switch (request.url.path) {
          case '/api/v1/recommendations':
            return {
              'items': [
                nextCard(101, type: 'GAME'),
                nextCard(102, type: 'MUSIC'),
              ],
              'reasons': [
                {
                  'articleId': '101',
                  'channel': 'COLLABORATIVE',
                  'subject': '北京马聚终宣',
                },
                {
                  'articleId': '102',
                  'channel': 'INTEREST_TAG',
                  'subject': 'PrinceWhateverer',
                },
              ],
              'hasMore': false,
              'nextCursor': null,
            };
          case '/api/v1/content/games/links/55':
            return {
              'url': 'https://pan.example.com/s/mlp-game',
              'extractionCode': 'eqm8',
            };
          default:
            throw StateError('unexpected path ${request.url.path}');
        }
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final resources = NextResourceRepository(fixture.client);

      final slice = await resources.recommendations(1, seed: 77);
      expect(slice.items[0].recommendReason, '看过《北京马聚终宣》的人也在看');
      expect(slice.items[1].recommendReason, '因为你喜欢「PrinceWhateverer」');

      final revealed = await resources.revealGameLink(55);
      expect(revealed.url, 'https://pan.example.com/s/mlp-game');
      expect(revealed.extractionCode, 'eqm8');
    },
  );

  test(
    'wallet records and public profile image upload follow /api/v1 contracts',
    () async {
      Uint8List? uploadedPartBytes;
      Map<String, Object?>? patchedMediaProfile;
      final fixture = NextFixture((request) {
        switch (request.url.path) {
          case '/api/v1/me/wallet/records':
            final type = request.url.queryParameters['type'];
            if (type == 'POINTS') {
              return numbered([
                {
                  'id': 'ENTRY:701',
                  'userId': 1,
                  'type': 'POINTS',
                  'amount': '15.00',
                  'balanceAfter': '395.00',
                  'description': '连续签到奖励',
                  'createTime': '2026-12-13T08:00:00Z',
                },
                {
                  'id': 'ENTRY:702',
                  'userId': 1,
                  'type': 'POINTS',
                  'amount': '-5.00',
                  'balanceAfter': '380.00',
                  'description': '兑换限定贴纸',
                  'createTime': '2026-12-12T18:20:00Z',
                },
              ]);
            }
            expect(type, 'BALANCE');
            return numbered([
              {
                'id': 'RECHARGE:801',
                'userId': 1,
                'type': 'BALANCE',
                'amount': null,
                'recharge': {
                  'payNo': 'PAY20261213001',
                  'status': 'CREATED',
                  'channel': 'ALIPAY',
                  'amount': '20.00',
                },
                'description': null,
                'createTime': '2026-12-13T09:15:00Z',
              },
              {
                'id': 'ENTRY:802',
                'userId': 1,
                'type': 'BALANCE',
                'amount': '12.50',
                'balanceAfter': '32.50',
                'description': '周边订单退款',
                'createTime': '2026-12-11T14:00:00Z',
              },
            ]);
          case '/api/v1/media/uploads':
            expect(request.method, 'POST');
            expect(
              request.headers['Idempotency-Key'] ??
                  request.headers['idempotency-key'],
              isNotEmpty,
            );
            final body = jsonDecode(request.body) as Map<String, Object?>;
            expect(body['mediaKind'], 'IMAGE');
            expect(body['purpose'], 'PUBLIC_IMAGE');
            return {
              'sessionId': 'sess_avatar_1',
              'strategy': 'PROXY_MULTIPART',
              'uploadMethod': 'PUT',
              'partSize': 65536,
              'totalParts': 1,
              'maxConcurrency': 1,
              'expectedSize': 4,
              'status': 'CREATED',
              'replayed': false,
            };
          case '/api/v1/media/uploads/sess_avatar_1/parts/1':
            expect(request.method, 'PUT');
            uploadedPartBytes = request.bodyBytes;
            return {'partNumber': 1, 'byteSize': request.bodyBytes.length};
          case '/api/v1/media/uploads/sess_avatar_1/complete':
            expect(request.method, 'POST');
            return {
              'sessionId': 'sess_avatar_1',
              'status': 'COMPLETED',
              'assetId': '8801',
              'mimeType': 'image/jpeg',
              'byteSize': 4,
            };
          case '/api/v1/me/profile':
            patchedMediaProfile =
                jsonDecode(request.body) as Map<String, Object?>?;
            return {
              'id': '1',
              'nickname': '星光熠熠',
              'avatar': '/api/v1/media/8801/content',
              'banner': '/api/v1/media/8802/content',
              'favoriteCount': 3,
              'favoriteTopicCount': 2,
              'favoriteProductCount': 1,
              'createdAt': '2025-06-01T10:00:00Z',
              'decorations': {
                'avatarFrame': {'imageUrl': '/api/v1/media/9001/content'},
                'title': {'text': '小马谷居民'},
              },
            };
          default:
            throw StateError('unexpected path ${request.url.path}');
        }
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      final center = NextUserCenterRepository(fixture.client);
      final pointsSlice = await center.walletRecords(
        1,
        type: WalletRecordType.points,
      );
      expect(pointsSlice.items, hasLength(2));
      expect(pointsSlice.items[0].id, 'ENTRY:701');
      expect(pointsSlice.items[0].amountText, '+15');
      expect(pointsSlice.items[0].isPositive, isTrue);
      expect(pointsSlice.items[0].subtitle, '结余 395 积分');
      expect(pointsSlice.items[1].amountText, '-5');
      expect(pointsSlice.items[1].isPositive, isFalse);

      final balanceSlice = await center.walletRecords(
        1,
        type: WalletRecordType.balance,
      );
      expect(balanceSlice.items, hasLength(2));
      expect(balanceSlice.items[0].id, 'RECHARGE:801');
      expect(balanceSlice.items[0].isPending, isTrue);
      expect(balanceSlice.items[0].amountText, '¥20.00');
      expect(balanceSlice.items[0].subtitle, contains('待支付确认'));
      expect(balanceSlice.items[1].amountText, '+¥12.50');
      expect(balanceSlice.items[1].isPositive, isTrue);

      final profiles = NextProfileRepository(fixture.client);
      final assetUrl = await profiles.uploadProfileImage(
        UploadableImage(
          bytes: Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xD9]),
          fileName: 'avatar.jpg',
          mimeType: 'image/jpeg',
        ),
      );
      expect(assetUrl, '/api/v1/media/8801/content');
      expect(uploadedPartBytes, const [0xFF, 0xD8, 0xFF, 0xD9]);

      final updated = await profiles.updateMyProfile(
        UserProfilePatch(
          avatar: assetUrl,
          banner: '/api/v1/media/8802/content',
        ),
      );
      expect(patchedMediaProfile, {
        'avatar': '/api/v1/media/8801/content',
        'banner': '/api/v1/media/8802/content',
      });
      expect(updated.avatarFrameUrl, '/api/v1/media/9001/content');
      expect(updated.createdAt, '2025-06-01');
      expect(updated.totalFavorites, 6);
    },
  );

  test(
    'history serializes optional type and keyword filters and isolates cursor keys per filter',
    () async {
      final capturedQueries = <Map<String, String>>[];
      final fixture = NextFixture((request) {
        if (request.url.path != '/api/v1/me/history') {
          throw StateError('unexpected path ${request.url.path}');
        }
        final q = Map<String, String>.from(request.url.queryParameters);
        capturedQueries.add(q);
        final type = q['type'];
        final keyword = q['keyword'];
        final cursor = q['cursor'];
        if (type == null && keyword == null) {
          return {
            'entries': [
              {
                'viewedAt': '2026-12-13T10:30:00Z',
                'content': nextCard(101, type: 'VIDEO'),
              },
            ],
            'hasMore': true,
            'nextCursor': 'cur-all-2',
          };
        }
        if (type == 'VIDEO' && keyword == null && cursor == null) {
          return {
            'entries': [
              {
                'viewedAt': '2026-12-13T10:20:00Z',
                'content': nextCard(201, type: 'VIDEO'),
              },
            ],
            'hasMore': true,
            'nextCursor': 'cur-video-2',
          };
        }
        if (type == 'VIDEO' && keyword == null && cursor == 'cur-video-2') {
          return {
            'entries': [
              {
                'viewedAt': '2026-12-13T10:10:00Z',
                'content': nextCard(202, type: 'VIDEO'),
              },
            ],
            'hasMore': false,
            'nextCursor': null,
          };
        }
        if (type == 'LITERATURE' && keyword == '星光') {
          return {
            'entries': [
              {
                'viewedAt': '2026-12-13T09:00:00Z',
                'content': nextCard(301, type: 'LITERATURE'),
              },
            ],
            'hasMore': false,
            'nextCursor': null,
          };
        }
        return {'entries': const [], 'hasMore': false, 'nextCursor': null};
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final repo = NextUserCenterRepository(fixture.client);

      // Unfiltered omits type and keyword (including blank keyword).
      final allPage1 = await repo.history(1, keyword: '   ');
      expect(allPage1.items.single.resource.id, 101);
      expect(allPage1.hasMore, isTrue);
      expect(capturedQueries.last, {'size': '20'});
      expect(capturedQueries.last.containsKey('type'), isFalse);
      expect(capturedQueries.last.containsKey('keyword'), isFalse);

      // Filtered by VIDEO uses its own cursor key and forwards type=VIDEO.
      final videoPage1 = await repo.history(1, type: ResourceKind.video);
      expect(videoPage1.items.single.resource.id, 201);
      expect(videoPage1.hasMore, isTrue);
      expect(capturedQueries.last, {'size': '20', 'type': 'VIDEO'});

      // Page 2 of VIDEO uses cur-video-2, not cur-all-2.
      final videoPage2 = await repo.history(2, type: ResourceKind.video);
      expect(videoPage2.items.single.resource.id, 202);
      expect(videoPage2.hasMore, isFalse);
      expect(capturedQueries.last, {
        'size': '20',
        'cursor': 'cur-video-2',
        'type': 'VIDEO',
      });

      // Combined type + trimmed keyword starts at page 1 with no cursor.
      final litSearch = await repo.history(
        1,
        type: ResourceKind.article,
        keyword: '  星光  ',
      );
      expect(litSearch.items.single.resource.id, 301);
      expect(capturedQueries.last, {
        'size': '20',
        'type': 'LITERATURE',
        'keyword': '星光',
      });

      // Keyword-only omits type.
      await repo.history(1, keyword: '小马');
      expect(capturedQueries.last, {'size': '20', 'keyword': '小马'});
      expect(capturedQueries.last.containsKey('type'), isFalse);

      // Remaining ResourceKind wire names serialize cleanly.
      await repo.history(1, type: ResourceKind.music);
      expect(capturedQueries.last, {'size': '20', 'type': 'MUSIC'});
      await repo.history(1, type: ResourceKind.gallery);
      expect(capturedQueries.last, {'size': '20', 'type': 'GALLERY'});
      await repo.history(1, type: ResourceKind.game);
      expect(capturedQueries.last, {'size': '20', 'type': 'GAME'});
    },
  );
}
