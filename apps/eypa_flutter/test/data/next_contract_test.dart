import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/next/next_comment_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_credentials.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_pkce.dart';
import 'package:eypa/data/next/next_profile_repository.dart';
import 'package:eypa/data/next/next_response.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/repositories/profile_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/media_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  test('PKCE S256 challenge matches RFC 7636 Appendix B test vector', () {
    expect(
      NextPkce.challengeOf('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
    final generated = NextPkce.generate();
    expect(generated.verifier.length, greaterThanOrEqualTo(43));
    expect(generated.challenge, NextPkce.challengeOf(generated.verifier));
    expect(generated.state, isNotEmpty);
  });

  test('delivered messages are not mistaken for read receipts', () async {
    final fixture = NextFixture(
      (request) => {
        'hasMore': false,
        'list': [
          {'id': '1', 'senderId': '1', 'content': 'delivered', 'status': 1},
          {'id': '2', 'senderId': '1', 'content': 'read', 'status': 2},
        ],
      },
    );
    addTearDown(fixture.dispose);
    await fixture.session.login('first', 'password');
    final repository = NextMessageRepository(fixture.client);
    addTearDown(repository.dispose);
    final history = await repository.conversation(2, 1);
    expect(history.items.map((message) => message.isRead), [false, true]);
  });

  test(
    'OAuth 2.0 PKCE authorization exchanges code, hydrates /api/v1/me/profile, rotates refresh token and revokes',
    () async {
      String? expectedChallenge;
      final forms = <Map<String, String>>[];
      final api = ApiClient(
        baseUri: Uri.parse('https://next.eqmemory.cn/'),
        client: MockClient((request) async {
          expect(request.followRedirects, isFalse);
          if (request.url.path == '/api/oauth/token') {
            final form = Uri.splitQueryString(request.body);
            forms.add(form);
            if (form['grant_type'] == 'authorization_code') {
              expect(form['client_id'], defaultNextOAuthClientId);
              expect(form['code'], 'efc_auth_code');
              expect(form['redirect_uri'], 'eypa-dev://oauth/callback');
              expect(
                NextPkce.challengeOf(form['code_verifier']!),
                expectedChallenge,
              );
              return jsonResponse({
                'access_token': 'oauth-access-1',
                'refresh_token': 'sel1.ver1',
                'token_type': 'Bearer',
                'expires_in': 900,
                'scope': 'site:user',
              });
            }
            expect(form['grant_type'], 'refresh_token');
            expect(form['refresh_token'], 'sel1.ver1');
            return jsonResponse({
              'access_token': 'oauth-access-2',
              'refresh_token': 'sel2.ver2',
              'token_type': 'Bearer',
              'expires_in': 900,
              'scope': 'site:user',
            });
          }
          if (request.url.path == '/api/v1/me/profile') {
            expect(request.headers['Authorization'], 'Bearer oauth-access-1');
            expect(request.headers.containsKey('Cookie'), isFalse);
            return jsonResponse({
              'data': {'id': '3', 'username': 'twilight', 'nickname': '暮光闪闪'},
            });
          }
          if (request.url.path == '/api/oauth/revoke') {
            forms.add(Uri.splitQueryString(request.body));
            return http.Response('', 200);
          }
          throw StateError('Unexpected path: ${request.url.path}');
        }),
      );
      addTearDown(api.close);

      final launcher = FakeOAuthLauncher(
        redirectUri: Uri.parse('eypa-dev://oauth/callback'),
        onAuthorizeOpened: (url, self) {
          expect(url.queryParameters['response_type'], 'code');
          expect(url.queryParameters['client_id'], defaultNextOAuthClientId);
          expect(url.queryParameters['code_challenge_method'], 'S256');
          expectedChallenge = url.queryParameters['code_challenge'];
          self.emitCallback(
            Uri.parse(
              'eypa-dev://oauth/callback?code=efc_auth_code&state=${url.queryParameters['state']}',
            ),
          );
        },
      );
      addTearDown(launcher.dispose);

      final account = NextAccountRepository(api, oauth: launcher);
      final user = await account.authorize();
      expect(user.profile.id, 3);
      expect(user.profile.name, '暮光闪闪');
      expect(NextCredentials.decode(user.credential).access, 'oauth-access-1');

      final rotated = await account.renew(user.credential);
      expect(NextCredentials.decode(rotated).access, 'oauth-access-2');
      expect(NextCredentials.decode(rotated).refresh, 'sel2.ver2');

      await account.revoke(rotated);
      expect(forms.last['token'], 'sel2.ver2');

      await account.openWebPage(AccountWebPage.registration);
      await account.openWebPage(AccountWebPage.passwordReset);
      await account.openWebPage(AccountWebPage.accountSecurity);
      expect(
        launcher.openedUrls
            .skip(1)
            .map((u) => u.hasQuery ? '${u.path}?${u.query}' : u.path),
        ['/?auth=register', '/?auth=forgot-password', '/account/security'],
      );
    },
  );

  test(
    'OAuth authorize appends auth_mode only for register and forgot-password while preserving PKCE and state',
    () async {
      final api = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/api/oauth/token') {
            return jsonResponse({
              'access_token': 'oauth-access-mode',
              'refresh_token': 'sel.ver',
              'token_type': 'Bearer',
              'expires_in': 900,
              'scope': 'site:user',
            });
          }
          if (request.url.path == '/api/v1/me/profile') {
            return jsonResponse({
              'data': {'id': '3', 'username': 'twilight', 'nickname': '暮光闪闪'},
            });
          }
          throw StateError('Unexpected path: ${request.url.path}');
        }),
      );
      addTearDown(api.close);

      final launcher = FakeOAuthLauncher(
        redirectUri: Uri.parse('eypa://oauth/callback'),
        onAuthorizeOpened: (url, self) {
          self.emitCallback(
            Uri.parse(
              'eypa://oauth/callback?code=efc_mode_code&state=${url.queryParameters['state']}',
            ),
          );
        },
      );
      addTearDown(launcher.dispose);

      final account = NextAccountRepository(api, oauth: launcher);

      await account.authorize();
      await account.authorize(authMode: AuthMode.register);
      await account.authorize(authMode: AuthMode.forgotPassword);

      expect(launcher.openedUrls, hasLength(3));

      for (final uri in launcher.openedUrls) {
        expect(uri.path, '/oauth/authorize');
        expect(uri.queryParameters['response_type'], 'code');
        expect(uri.queryParameters['client_id'], defaultNextOAuthClientId);
        expect(uri.queryParameters['redirect_uri'], 'eypa://oauth/callback');
        expect(uri.queryParameters['code_challenge'], isNotEmpty);
        expect(uri.queryParameters['code_challenge_method'], 'S256');
        expect(uri.queryParameters['state'], isNotEmpty);
      }

      expect(
        launcher.openedUrls[0].queryParameters.containsKey('auth_mode'),
        isFalse,
      );
      expect(launcher.openedUrls[1].queryParameters['auth_mode'], 'register');
      expect(
        launcher.openedUrls[2].queryParameters['auth_mode'],
        'forgot-password',
      );
    },
  );

  test(
    'cancelAuthorization aborts pending register and forgot-password PKCE callbacks cleanly',
    () async {
      final api = ApiClient(
        client: MockClient((_) async => throw StateError('must not exchange')),
      );
      addTearDown(api.close);

      final launcher = FakeOAuthLauncher();
      addTearDown(launcher.dispose);

      final account = NextAccountRepository(api, oauth: launcher);

      for (final mode in [AuthMode.register, AuthMode.forgotPassword]) {
        final pending = account.authorize(authMode: mode);
        await pumpEventQueue();
        account.cancelAuthorization();
        await expectLater(
          pending,
          throwsA(
            isA<ApiException>()
                .having((e) => e.errorCode, 'errorCode', 'access_denied')
                .having((e) => e.message, 'message', '已取消授权登录'),
          ),
        );
      }

      expect(launcher.openedUrls.map((u) => u.queryParameters['auth_mode']), [
        'register',
        'forgot-password',
      ]);
    },
  );

  test(
    'mismatched OAuth state and obsolete v1 Cookie credentials fail closed',
    () async {
      final api = ApiClient(
        client: MockClient((_) async => throw StateError('must not exchange')),
      );
      addTearDown(api.close);
      final launcher = FakeOAuthLauncher(
        onAuthorizeOpened: (_, self) => self.emitCallback(
          Uri.parse('eypa://oauth/callback?code=efc_1&state=forged-state'),
        ),
      );
      addTearDown(launcher.dispose);
      await expectLater(
        NextAccountRepository(api, oauth: launcher).authorize(),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      expect(
        () => NextCredentials.decode(
          jsonEncode({
            'version': 1,
            'access': 'old-cookie',
            'refresh': 'old-refresh',
            'expiresAt': DateTime.now().toUtc().toIso8601String(),
          }),
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
      expect(
        () => nextData({'status': 401, 'code': 'auth.access_expired'}),
        throwsA(
          isA<ApiException>().having(
            (error) => error.statusCode,
            'status',
            401,
          ),
        ),
      );
    },
  );

  test(
    'content and forum replies use /api/v1 endpoints with separate namespaces',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'POST' || request.method == 'PATCH') {
          return {
            'id': '7',
            'author': '测试',
            'content': '<p>已提交</p>',
            if (request.method == 'PATCH') 'editedAt': '2023-10-19T14:05:00Z',
          };
        }
        return cursorPage([
          {
            'id': '7',
            'author': '测试',
            'userId': '1',
            'content': '<p>正文</p>',
            'createdAt': '2023-10-19T14:02:49Z',
            'children': [],
          },
        ]);
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final comments = NextCommentRepository(fixture.client),
          replies = NextCommentRepository(fixture.client, forum: true);
      final firstComment = (await comments.page(42, 1)).items.single;
      expect(firstComment.text, '正文');
      expect(firstComment.date, '2023-10-19 22:02');
      await replies.page(42, 1, sort: CommentSort.popular, authorOnly: true);
      expect(fixture.requests.last.url.path, '/api/v1/forum/topics/42/replies');
      expect(
        fixture.requests.last.headers['Authorization'],
        'Bearer access-first',
      );
      expect(fixture.requests.last.headers.containsKey('Cookie'), isFalse);
      expect(fixture.requests.last.url.queryParameters['authorOnly'], 'true');
      expect(comments.canDelete, isTrue);
      expect(replies.canDelete, isTrue);
      expect(comments.canEdit, isTrue);
      expect(replies.canEdit, isTrue);
      expect(comments.canPin, isTrue);
      expect(replies.canPin, isFalse);
      await comments.submit(42, '<img src=x>\n& hello');
      expect(
        jsonDecode(fixture.requests.last.body)['content'],
        '<p>&lt;img src=x&gt;<br>&amp; hello</p>',
      );
      final edited = await comments.edit(7, '已修改');
      expect(fixture.requests.last.method, 'PATCH');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/interaction/articles/42/comments/7',
      );
      expect(edited.editedAt, '2023-10-19 22:05');
      await comments.delete(7);
      expect(fixture.requests.last.method, 'DELETE');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/interaction/articles/42/comments/7',
      );
    },
  );

  test(
    'NextCommentRepository.edit patches article comments and forum replies with HTML escaping and editedAt',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'GET') {
          return cursorPage([
            {
              'id': '7',
              'author': {'id': '1', 'displayName': '测试'},
              'userId': '1',
              'content': '<p>原文</p>',
              'contentHtml': '<p>原文</p>',
              'pinned': true,
              'editedAt': '2026-12-30T01:10:00Z',
              'children': [
                {
                  'id': '8',
                  'author': {'id': '1', 'displayName': '测试'},
                  'userId': '1',
                  'content': '<p>子回复</p>',
                  'contentHtml': '<p>子回复</p>',
                },
              ],
            },
          ]);
        }
        if (request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final isChild = request.url.path.endsWith('/8');
          return {
            'id': isChild ? '8' : '7',
            'author': {'id': '1', 'displayName': '测试'},
            'userId': '1',
            'content': body['content'],
            'contentHtml': body['content'],
            'pinned': !isChild,
            'editedAt': '2026-12-30T02:20:00Z',
          };
        }
        return {};
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');

      final comments = NextCommentRepository(fixture.client);
      final loaded = (await comments.page(42, 1)).items.single;
      expect(loaded.isSticky, isTrue);
      expect(loaded.editedAt, '2026-12-30 09:10');

      final updatedArticle = await comments.edit(7, '修正 <tag>\n第二行');
      expect(fixture.requests.last.method, 'PATCH');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/interaction/articles/42/comments/7',
      );
      expect(jsonDecode(fixture.requests.last.body), {
        'content': '<p>修正 &lt;tag&gt;<br>第二行</p>',
      });
      expect(updatedArticle.text, '修正 <tag>\n第二行');
      expect(updatedArticle.isSticky, isTrue);
      expect(updatedArticle.editedAt, '2026-12-30 10:20');

      final updatedChild = await comments.edit(8, '修改子回复');
      expect(updatedChild.parentId, 7);
      expect(updatedChild.editedAt, '2026-12-30 10:20');

      final replies = NextCommentRepository(fixture.client, forum: true);
      await replies.page(99, 1);
      final updatedReply = await replies.edit(7, '论坛回复订正');
      expect(fixture.requests.last.method, 'PATCH');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/forum/topics/99/replies/7',
      );
      expect(jsonDecode(fixture.requests.last.body), {
        'content': '<p>论坛回复订正</p>',
      });
      expect(updatedReply.text, '论坛回复订正');
      expect(updatedReply.editedAt, '2026-12-30 10:20');
    },
  );

  test(
    'NextCommentRepository.toggleSticky pins and unpins root article comments, replaces prior pin in cache, and rejects child or forum replies',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'GET') {
          return cursorPage([
            {
              'id': '10',
              'author': '路人甲',
              'userId': '2',
              'content': '<p>旧置顶</p>',
              'pinned': true,
              'children': [
                {
                  'id': '11',
                  'author': '路人乙',
                  'userId': '3',
                  'content': '<p>子评论</p>',
                },
              ],
            },
            {
              'id': '20',
              'author': '路人丙',
              'userId': '4',
              'content': '<p>新置顶</p>',
              'pinned': false,
              'children': [],
            },
          ]);
        }
        if (request.url.path.endsWith('/pin')) {
          final id = request.url.path.contains('/20/') ? '20' : '10';
          return {
            'id': id,
            'author': id == '20' ? '路人丙' : '路人甲',
            'userId': id == '20' ? '4' : '2',
            'content': '<p>评论</p>',
            'pinned': request.method == 'PUT',
          };
        }
        return {};
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');

      final comments = NextCommentRepository(fixture.client);
      final items = (await comments.page(42, 1)).items;
      expect(items[0].isSticky, isTrue);
      expect(items[1].isSticky, isFalse);

      // Pin comment 20 -> PUT .../20/pin, and unpin comment 10 in local cache
      expect(await comments.toggleSticky(20), isTrue);
      expect(fixture.requests.last.method, 'PUT');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/interaction/articles/42/comments/20/pin',
      );

      // Unpin comment 20 -> DELETE .../20/pin
      expect(await comments.toggleSticky(20), isFalse);
      expect(fixture.requests.last.method, 'DELETE');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/interaction/articles/42/comments/20/pin',
      );

      // Re-pinning comment 10 should now send PUT (because pinning 20 cleared 10's cached sticky flag)
      expect(await comments.toggleSticky(10), isTrue);
      expect(fixture.requests.last.method, 'PUT');
      expect(
        fixture.requests.last.url.path,
        '/api/v1/interaction/articles/42/comments/10/pin',
      );

      // Child reply cannot be pinned
      await expectLater(
        comments.toggleSticky(11),
        throwsA(isA<ApiException>()),
      );

      // Forum replies do not support pinning
      final replies = NextCommentRepository(fixture.client, forum: true);
      await replies.page(42, 1);
      await expectLater(replies.toggleSticky(10), throwsA(isA<ApiException>()));
    },
  );

  test(
    'content comment and forum reply likes use PUT/DELETE .../reactions/like',
    () async {
      final fixture = NextFixture((request) {
        if (request.method == 'GET') {
          return cursorPage([
            {
              'id': '7',
              'author': {'id': '1', 'displayName': '测试'},
              'userId': '1',
              'content': '正文',
              'contentHtml': '<p>正文</p>',
              'likes': 3,
              'likeCount': 3,
              'liked': false,
            },
          ]);
        }
        if (request.url.path.contains('/forum/')) {
          return {
            'active': request.method == 'PUT',
            'count': request.method == 'PUT' ? 4 : 3,
          };
        }
        return true;
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final comments = NextCommentRepository(fixture.client);
      await comments.page(42, 1);
      expect((await comments.toggleLike(7)).count, 4);
      expect((await comments.toggleLike(7)).count, 3);

      final replies = NextCommentRepository(fixture.client, forum: true);
      await replies.page(42, 1);
      expect((await replies.toggleLike(7)).count, 4);
      expect(
        fixture.requests.last.url.path,
        '/api/v1/forum/topics/42/replies/7/reactions/like',
      );
      expect(fixture.requests.last.method, 'PUT');
    },
  );

  test(
    'masked forum topics fail closed and scores use actual cumulative contract',
    () async {
      final fixture = NextFixture(
        (request) => request.method == 'POST'
            ? {'total': 12, 'mine': 3}
            : {'id': '4', 'accessible': false, 'contentHtml': 'private text'},
      );
      addTearDown(fixture.dispose);
      final forum = NextCommunityRepository(fixture.client);
      await expectLater(forum.detail(4), throwsA(isA<ApiException>()));
      await fixture.session.login('first', 'secret');
      final score = await forum.vote(4, positive: true);
      expect(score.score, 12);
      expect(fixture.requests.last.url.path, '/api/v1/forum/topics/4/score');
      expect(jsonDecode(fixture.requests.last.body), {'delta': 1});
    },
  );

  test(
    'profiles, explicit follows, numbered relations and reports match NEXT v1',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path.endsWith('/follow')) {
          return {'followed': request.method == 'PUT'};
        }
        if (request.url.path.endsWith('/followers')) {
          return numbered([
            {'id': '8', 'nickname': '关注者'},
          ]);
        }
        if (request.url.path == '/api/v1/moderation/reports') return null;
        return {
          'id': '8',
          'nickname': '用户',
          'bio': '<p>简介</p>',
          'followerCount': 5,
          'email': 'do-not-propagate@example.org',
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final profiles = NextProfileRepository(fixture.client);
      expect((await profiles.get(8)).description, '简介');
      expect(await profiles.setFollowing(8, true), isTrue);
      expect(await profiles.setFollowing(8, false), isFalse);
      expect(
        (await profiles.relations(
          8,
          1,
          UserRelation.followers,
        )).items.single.id,
        8,
      );
      await profiles.reportTarget(
        ReportTargetKind.user,
        8,
        reason: '垃圾广告',
        description: '详情',
      );
      expect(fixture.requests.last.url.path, '/api/v1/moderation/reports');
      expect(jsonDecode(fixture.requests.last.body), {
        'targetType': 'USER',
        'targetId': '8',
        'reason': 'SPAM',
        'detail': '详情',
      });
    },
  );

  test(
    'notification cursor, read-all endpoint and chat throughId match NEXT v1',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path.endsWith('/history')) {
          return {
            'list': [
              {'id': '2', 'senderId': '1', 'content': '新'},
              {'id': '1', 'senderId': '2', 'content': '旧'},
            ],
            'hasMore': true,
          };
        }
        if (request.url.path.endsWith('/conversations')) {
          return [
            {
              'otherUserId': '2',
              'otherUserName': '用户',
              'lastMessage': '你好',
              'unreadCount': 2,
            },
          ];
        }
        if (request.url.path.endsWith('/read')) {
          return {'updated': 1};
        }
        return {
          'list': [
            {
              'id': '7',
              'read': false,
              'payload': {
                'title': '通知',
                'content': '<p>内容</p>',
                'privateToken': 'must-not-display',
              },
            },
          ],
          'hasMore': true,
          'nextCursor': 'notice-next',
        };
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'secret');
      final messages = NextMessageRepository(fixture.client);
      addTearDown(messages.dispose);
      expect(
        (await messages.page(1, private: true)).items.single.unread,
        isTrue,
      );
      expect(
        (await messages.conversation(2, 1)).items.map((item) => item.text),
        ['新', '旧'],
      );
      expect((await messages.page(1, private: false)).items.single.body, '内容');
      await messages.page(2, private: false);
      expect(
        fixture.requests.last.url.queryParameters['cursor'],
        'notice-next',
      );
      expect(messages.canFilterNotifications, isTrue);

      await messages.markConversationRead(999);
      expect(
        fixture.requests.last.url.path,
        isNot(contains('/conversations/999/read')),
      );

      await messages.markConversationRead(2);
      expect(
        fixture.requests.last.url.path,
        '/api/v1/messages/conversations/2/read',
      );
      expect(fixture.requests.last.url.queryParameters['throughId'], '2');
      expect(fixture.requests.last.method, 'POST');

      await messages.markRead();
      expect(
        fixture.requests.last.url.path,
        '/api/v1/messages/notifications/read',
      );
    },
  );
}
