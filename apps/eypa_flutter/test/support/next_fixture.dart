import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_credentials.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'media_fixture.dart';
export 'account_fixture.dart';

class NextAccountFixture extends AccountFixture {
  @override
  Future<AuthenticatedUser> authorize({
    AuthMode authMode = AuthMode.login,
  }) async {
    requestedAuthModes.add(authMode);
    final username = nextUsername;
    return AuthenticatedUser(
      UserProfile(username == 'second' ? 2 : 1, username, '', '', ''),
      NextCredentials(
        'access-$username',
        'refresh-$username',
        DateTime.now().toUtc().add(const Duration(hours: 1)),
      ).encode(),
    );
  }
}

class NextFixture {
  NextFixture(FutureOr<Object?> Function(http.Request) handler) {
    api = ApiClient(
      baseUri: Uri.parse('https://next.example/'),
      client: MockClient((request) async {
        requests.add(request);
        expectSafe(request);
        final data = await handler(request);
        return data is http.Response ? data : jsonResponse({'data': data});
      }),
    );
    session = Session(NextAccountFixture(), MemoryTokenStore());
    client = NextClient(api, session);
  }
  late final ApiClient api;
  late final Session session;
  late final NextClient client;
  final requests = <http.Request>[];
  void dispose() {
    session.dispose();
    api.close();
  }
}

void expectSafe(http.Request request) {
  if (request.followRedirects ||
      request.url.hasFragment ||
      request.url.userInfo.isNotEmpty ||
      request.url.query.contains('access-first') ||
      request.url.query.contains('refresh-first')) {
    throw StateError('unsafe request');
  }
}

JsonMap nextCard(int id, {String type = 'VIDEO'}) => {
  'id': '$id',
  'authorId': '9',
  'type': type,
  'title': '作品 $id',
  'summary': '简介',
  'author': {'id': '9', 'displayName': '作者', 'avatarUrl': ''},
  'cover': {'id': '71', 'url': '/api/v1/media/71/content'},
  'stats': {'views': 12, 'likes': 4, 'comments': 1},
};

JsonMap cursorPage(List<Object?> items, {bool more = false, String? cursor}) =>
    {'items': items, 'hasMore': more, 'nextCursor': cursor};
JsonMap numbered(List<Object?> items, {bool last = true}) => {
  'content': items,
  'last': last,
};
