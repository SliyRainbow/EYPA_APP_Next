import 'dart:async';
import '../../core/network/api_client.dart';
import '../../domain/models/active_session.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/account_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';
import 'next_client.dart';
import 'next_credentials.dart';
import 'next_enum_codec.dart';
import 'next_error.dart';
import 'next_pkce.dart';
import 'next_response.dart';

const defaultNextOAuthClientId = String.fromEnvironment(
  'EYPA_OAUTH_CLIENT_ID',
  defaultValue: '01980000-e9ba-7000-8000-e9ba0ff1c1a1',
);

class NextAccountRepository
    implements AccountRepository, RenewableAccountRepository {
  NextAccountRepository(
    this.api, {
    OAuthLauncher? oauth,
    this.client,
    this.clientId = defaultNextOAuthClientId,
    this.authorizationTimeout = const Duration(minutes: 5),
  }) : oauth = oauth ?? const UnsupportedOAuthLauncher();

  final ApiClient api;
  final OAuthLauncher oauth;
  final String clientId;
  final Duration authorizationTimeout;

  NextClient? client;
  _PendingAuthorization? _pending;

  void attachClient(NextClient nextClient) {
    client = nextClient;
  }

  NextClient _requireClient() {
    final activeClient = client;
    if (activeClient == null) {
      throw const ApiException('请先登录', statusCode: 401);
    }
    return activeClient;
  }

  @override
  Future<AuthenticatedUser> authorize({
    AuthMode authMode = AuthMode.login,
  }) async {
    if (clientId.trim().isEmpty) {
      throw const ApiException('客户端未配置 OAuth Client ID');
    }
    cancelAuthorization();
    final redirectUri = await oauth.callbackUri();
    final pkce = NextPkce.generate();
    final pending = _PendingAuthorization();
    _pending = pending;

    final subscription = oauth.callbacks.listen((uri) {
      if (uri.scheme == redirectUri.scheme &&
          uri.host == redirectUri.host &&
          uri.path == redirectUri.path &&
          !pending.callback.isCompleted) {
        pending.callback.complete(uri);
      }
    });

    try {
      final queryParameters = <String, String>{
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri.toString(),
        'code_challenge': pkce.challenge,
        'code_challenge_method': 'S256',
        'state': pkce.state,
      };
      final modeParam = switch (authMode) {
        AuthMode.login => null,
        AuthMode.register => 'register',
        AuthMode.forgotPassword => 'forgot-password',
      };
      if (modeParam != null) {
        queryParameters['auth_mode'] = modeParam;
      }
      final authorizeUri = api.baseUri
          .resolve('/oauth/authorize')
          .replace(queryParameters: queryParameters);
      await oauth.openBrowser(authorizeUri);
      final callback = await pending.callback.future.timeout(
        authorizationTimeout,
        onTimeout: () => throw const ApiException('授权等待超时，请返回后重新发起登录'),
      );
      final returnedState = callback.queryParameters['state'];
      if (returnedState == null || returnedState != pkce.state) {
        throw const ApiException('授权状态校验未通过，请重新发起登录', statusCode: 400);
      }
      final oauthError = callback.queryParameters['error'];
      if (oauthError != null && oauthError.isNotEmpty) {
        throw nextApiError(400, {'error': oauthError});
      }
      final code = callback.queryParameters['code'];
      if (code == null || code.trim().isEmpty || code.length > 256) {
        throw const ApiException('未收到有效的授权码，请重试', statusCode: 400);
      }
      final tokenResponse = await api.exchange(
        'POST',
        '/api/oauth/token',
        form: {
          'grant_type': 'authorization_code',
          'client_id': clientId,
          'code': code.trim(),
          'redirect_uri': redirectUri.toString(),
          'code_verifier': pkce.verifier,
        },
        decodeError: nextApiError,
      );
      final credentials = NextCredentials.fromOAuthToken(tokenResponse.data);
      final encoded = credentials.encode();
      final profile = await restore(encoded);
      return AuthenticatedUser(profile, encoded);
    } finally {
      await subscription.cancel();
      if (identical(_pending, pending)) _pending = null;
    }
  }

  @override
  void cancelAuthorization() {
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.callback.isCompleted) {
      pending.callback.completeError(
        const ApiException('已取消授权登录', errorCode: 'access_denied'),
      );
    }
  }

  @override
  Future<void> openWebPage(AccountWebPage page) {
    final uri = switch (page) {
      AccountWebPage.registration =>
        api.baseUri.resolve('/').replace(queryParameters: {'auth': 'register'}),
      AccountWebPage.passwordReset =>
        api.baseUri
            .resolve('/')
            .replace(queryParameters: {'auth': 'forgot-password'}),
      AccountWebPage.accountSecurity => api.baseUri.resolve(
        '/account/security',
      ),
    };
    return oauth.openBrowser(uri);
  }

  @override
  Future<UserProfile> restore(String credential) async {
    final response = await api.exchange(
      'GET',
      '/api/v1/me/profile',
      headers: {
        'Authorization': NextCredentials.decode(credential).authorization,
      },
      decodeError: nextApiError,
    );
    return decodeProfile(jsonObject(nextData(response.data)), current: true);
  }

  @override
  bool needsRenewal(String credential) =>
      NextCredentials.decode(
        credential,
      ).expiresAt.difference(DateTime.now().toUtc()) <
      const Duration(seconds: 45);

  @override
  Future<String> renew(String credential) async {
    final current = NextCredentials.decode(credential);
    final response = await api.exchange(
      'POST',
      '/api/oauth/token',
      form: {
        'grant_type': 'refresh_token',
        'client_id': clientId,
        'refresh_token': current.refresh,
      },
      decodeError: nextApiError,
    );
    return NextCredentials.fromOAuthToken(response.data).encode();
  }

  @override
  Future<void> revoke(String credential) async {
    final current = NextCredentials.decode(credential);
    try {
      await api.exchange(
        'POST',
        '/api/oauth/revoke',
        form: {
          'client_id': clientId,
          'token': current.refresh,
          'token_type_hint': 'refresh_token',
        },
        decodeError: nextApiError,
      );
    } on ApiException {
      /* Local secure storage is already wiped; transient offline errors must not block logout. */
    }
  }

  @override
  Future<List<ActiveSession>> listActiveSessions() async {
    final data = await _requireClient().request(
      'GET',
      '/api/v1/auth/sessions',
      requireLogin: true,
    );
    return objects(data).map(decodeActiveSession).toList(growable: false);
  }

  @override
  Future<void> revokeSession(String sessionId) async {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty) {
      throw const ApiException('无效的会话标识', statusCode: 400);
    }
    await _requireClient().request(
      'DELETE',
      '/api/v1/auth/sessions/${Uri.encodeComponent(trimmed)}',
      requireLogin: true,
    );
  }

  @override
  Future<void> revokeOtherSessions() async {
    await _requireClient().request(
      'DELETE',
      '/api/v1/auth/sessions/others',
      requireLogin: true,
    );
  }
}

ActiveSession decodeActiveSession(JsonMap data) {
  final id = '${data['id'] ?? ''}'.trim();
  if (id.isEmpty) {
    throw const ApiException('登录会话信息无效，请刷新重试');
  }
  return ActiveSession(
    id: id,
    familyId: '${data['familyId'] ?? ''}'.trim(),
    channel: decodeSessionChannel('${data['clientChannel'] ?? ''}'),
    issuedAt: nextTimestamp(data['issuedAt']),
    expiresAt: nextTimestamp(data['expiresAt']),
    current: data['current'] == true,
  );
}

class _PendingAuthorization {
  _PendingAuthorization() {
    unawaited(callback.future.then<void>((_) {}, onError: (Object _) {}));
  }
  final callback = Completer<Uri>();
}

UserProfileStorefront? _decodeStorefront(dynamic raw) {
  if (raw is! Map) return null;
  final map = jsonObject(raw);
  final merchantId = int.tryParse('${map['merchantId'] ?? ''}'.trim());
  if (merchantId == null || merchantId <= 0) return null;
  final shopName = plainText(map['shopName']).trim();
  final activeCount = number(map['activeProductCount']);
  return UserProfileStorefront(
    merchantId: merchantId,
    shopName: shopName,
    activeProductCount: activeCount < 0 ? 0 : activeCount,
  );
}

UserProfile decodeProfile(JsonMap data, {bool current = false}) {
  final decorations = objectOrEmpty(data['decorations']);
  final titleObj = objectOrEmpty(decorations['title']);
  final frameObj = objectOrEmpty(decorations['avatarFrame']);
  final rawBirthday = '${data['birthday'] ?? ''}'.trim();
  final fullBirthday = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawBirthday)
      ? rawBirthday
      : (rawBirthday.length >= 10 &&
                RegExp(
                  r'^\d{4}-\d{2}-\d{2}',
                ).hasMatch(rawBirthday.substring(0, 10))
            ? rawBirthday.substring(0, 10)
            : '');
  final rawMonthDay = '${data['birthdayMonthDay'] ?? ''}'.trim();
  final monthDay = rawMonthDay.isNotEmpty
      ? rawMonthDay
      : (RegExp(r'^\d{2}-\d{2}$').hasMatch(rawBirthday)
            ? rawBirthday
            : (fullBirthday.length == 10 ? fullBirthday.substring(5) : ''));
  final rawTitleColor = '${titleObj['color'] ?? ''}'.trim().toLowerCase();
  final safeTitleColor = RegExp(r'^#[0-9a-f]{6}$').hasMatch(rawTitleColor)
      ? rawTitleColor
      : '';
  return UserProfile(
    identifier(data['id']),
    plainText(data['nickname'] ?? data['username'] ?? '用户'),
    '${data['avatar'] ?? ''}',
    '${data['banner'] ?? ''}',
    plainText(data['bio']),
    posts: number(data['contentCount']),
    videoCount: number(data['videoCount']),
    musicCount: number(data['musicCount']),
    galleryCount: number(data['galleryCount']),
    gameCount: number(data['gameCount']),
    literatureCount: number(data['literatureCount']),
    forumTopics: number(data['postCount']),
    favorites: number(data['favoriteCount']),
    favoriteTopics: number(data['favoriteTopicCount']),
    favoriteProducts: number(data['favoriteProductCount']),
    followers: number(data['followerCount']),
    following: number(data['followingCount']),
    likes: number(data['likeCount']),
    comments: number(data['commentCount']),
    level: number(data['level']),
    experience: number(data['experience']),
    points: '${data['points'] ?? ''}',
    balance: '${data['balance'] ?? ''}',
    role: '${data['role'] ?? ''}',
    standing: '${data['standing'] ?? 'ACTIVE'}',
    titleBadge: plainText(titleObj['text'] ?? titleObj['name']).trim(),
    titleColor: safeTitleColor,
    avatarFrameUrl: '${frameObj['imageUrl'] ?? ''}'.trim(),
    createdAt: nextTimestamp(data['createdAt'], includeTime: false),
    gender: '${data['gender'] ?? ''}',
    race: plainText(data['race']).trim(),
    location: plainText(data['location']).trim(),
    birthday: fullBirthday,
    birthdayMonthDay: monthDay,
    ipLocation: plainText(data['ipLocation']).trim(),
    followerListVisible: data['followerListVisible'] != false,
    followingListVisible: data['followingListVisible'] != false,
    isFollowing: data['followed'] == true,
    isCurrentUser: current,
    storefront: _decodeStorefront(data['storefront']),
  );
}
