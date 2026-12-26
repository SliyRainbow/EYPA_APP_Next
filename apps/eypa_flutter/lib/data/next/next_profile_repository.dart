import '../../core/network/api_client.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import 'next_account_repository.dart';
import 'next_client.dart';
import 'next_enum_codec.dart';
import 'next_media_uploader.dart';
import 'next_response.dart';

class NextProfileRepository implements ProfileRepository {
  NextProfileRepository(this.client) : _uploader = NextMediaUploader(client);
  final NextClient client;
  final NextMediaUploader _uploader;

  @override
  Future<UserProfile> get(int id) async {
    if (client.session.isLoggedIn && id == client.session.profile?.id) {
      return getMyProfile();
    }
    return decodeProfile(
      jsonObject(await client.request('GET', '/api/v1/users/$id')),
      current: id == client.session.profile?.id,
    );
  }

  @override
  Future<UserProfile> getMyProfile() async {
    final profile = decodeProfile(
      jsonObject(
        await client.request('GET', '/api/v1/me/profile', requireLogin: true),
      ),
      current: true,
    );
    client.session.syncProfile(profile);
    return profile;
  }

  @override
  Future<UserProfile> updateMyProfile(UserProfilePatch patch) async {
    String? normalizedGender;
    if (patch.gender != null) {
      final raw = patch.gender!.trim().toUpperCase();
      normalizedGender = switch (raw) {
        'SECRET' || 'UNKNOWN' => 'UNKNOWN',
        'MALE' || 'FEMALE' || 'OTHER' || '' => raw,
        _ => throw const ApiException('性别取值非法', statusCode: 400),
      };
    }
    String? normalizedBirthday;
    if (patch.birthday != null && patch.birthday!.trim().isNotEmpty) {
      final rawDate = patch.birthday!.trim();
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawDate)) {
        throw const ApiException('生日格式须为 YYYY-MM-DD', statusCode: 400);
      }
      normalizedBirthday = rawDate;
    }
    final body = <String, dynamic>{
      if (patch.nickname != null) 'nickname': patch.nickname!.trim(),
      if (patch.avatar != null) 'avatar': patch.avatar!.trim(),
      if (patch.banner != null) 'banner': patch.banner!.trim(),
      if (patch.bio != null) 'bio': patch.bio!.trim(),
      'gender': ?normalizedGender,
      if (patch.race != null) 'race': patch.race!.trim(),
      if (patch.location != null) 'location': patch.location!.trim(),
      'birthday': ?normalizedBirthday,
    };
    final updated = decodeProfile(
      jsonObject(
        await client.request(
          'PATCH',
          '/api/v1/me/profile',
          requireLogin: true,
          body: body,
        ),
      ),
      current: true,
    );
    client.session.syncProfile(updated);
    return updated;
  }

  @override
  Future<String> uploadProfileImage(UploadableImage image) =>
      _uploader.uploadPublicImage(image);

  @override
  Future<PageSlice<UserProfile>> searchUsers(int page, String query) async =>
      numberedPage(
        await client.request(
          'GET',
          '/api/v1/search/result',
          query: {
            'keyword': query.trim(),
            'type': 'USER',
            'page': '$page',
            'size': '20',
          },
        ),
        (item) => decodeProfile(
          item,
          current: identifier(item['id']) == client.session.profile?.id,
        ),
      );

  @override
  Future<bool> setFollowing(int id, bool active) async {
    final result = jsonObject(
      await client.request(
        active ? 'PUT' : 'DELETE',
        '/api/v1/users/$id/follow',
        requireLogin: true,
      ),
    );
    return result['followed'] == true;
  }

  @override
  Future<PageSlice<UserProfile>> relations(
    int id,
    int page,
    UserRelation relation,
  ) async => numberedPage(
    await client.request(
      'GET',
      '/api/v1/users/$id/${relation.name}',
      query: {'page': '$page', 'size': '20'},
    ),
    decodeProfile,
  );

  @override
  Future<void> report(
    int id, {
    required String reason,
    required String description,
  }) => reportTarget(
    ReportTargetKind.user,
    id,
    reason: reason,
    description: description,
  );

  @override
  Future<void> reportTarget(
    ReportTargetKind kind,
    int targetId, {
    required String reason,
    required String description,
  }) async {
    reason =
        const {
          '垃圾广告': 'SPAM',
          '骚扰辱骂': 'ABUSE',
          '违规内容': 'ILLEGAL',
          '色情内容': 'PORN',
          '其他': 'OTHER',
        }[reason] ??
        reason;
    if (!const {'SPAM', 'ABUSE', 'ILLEGAL', 'PORN', 'OTHER'}.contains(reason)) {
      throw const ApiException('请选择有效的举报原因');
    }
    await client.request(
      'POST',
      '/api/v1/moderation/reports',
      requireLogin: true,
      body: {
        'targetType': kind.wireValue,
        'targetId': '$targetId',
        'reason': reason,
        'detail': description.trim(),
      },
    );
  }

  UserPrivacySettings _decodePrivacy(JsonMap data) => UserPrivacySettings(
    followingListPublic: data['followingListPublic'] != false,
    followerListPublic: data['followerListPublic'] != false,
    birthdayPublic: data['birthdayPublic'] != false,
    profileVisibility: decodeProfileVisibilityLevel(
      '${data['profileVisibility'] ?? 'PUBLIC'}',
    ),
    directMessagePolicy: decodeDirectMessagePolicy(
      '${data['directMessagePolicy'] ?? 'ALL'}',
    ),
  );

  @override
  Future<UserPrivacySettings> getPrivacySettings() async => _decodePrivacy(
    jsonObject(
      await client.request('GET', '/api/v1/me/privacy', requireLogin: true),
    ),
  );

  @override
  Future<UserPrivacySettings> updatePrivacySettings(
    UserPrivacySettings settings,
  ) async => _decodePrivacy(
    jsonObject(
      await client.request(
        'PATCH',
        '/api/v1/me/privacy',
        requireLogin: true,
        body: {
          'followingListPublic': settings.followingListPublic,
          'followerListPublic': settings.followerListPublic,
          'birthdayPublic': settings.birthdayPublic,
          'profileVisibility': settings.profileVisibility.wireValue,
          'directMessagePolicy': settings.directMessagePolicy.wireValue,
        },
      ),
    ),
  );

  @override
  Future<List<BlockedUser>> blockedUsers() async {
    final rows = objects(
      await client.request('GET', '/api/v1/me/blocks', requireLogin: true),
    );
    return List.unmodifiable([
      for (final row in rows)
        BlockedUser(
          userId: identifier(row['userId']),
          username: plainText(row['username']),
          nickname: plainText(
            row['nickname'] ?? row['username'] ?? '用户',
          ).trim(),
          avatar: '${row['avatar'] ?? ''}',
          blockedAt: nextTimestamp(row['blockedAt']),
        ),
    ]);
  }

  @override
  Future<bool> isBlocked(int targetUserId) async {
    final res = jsonObject(
      await client.request(
        'GET',
        '/api/v1/me/blocks/$targetUserId',
        requireLogin: true,
      ),
    );
    return res['blocked'] == true;
  }

  @override
  Future<void> setBlocked(int targetUserId, bool blocked) async {
    await client.request(
      blocked ? 'PUT' : 'DELETE',
      '/api/v1/me/blocks/$targetUserId',
      requireLogin: true,
    );
  }
}
