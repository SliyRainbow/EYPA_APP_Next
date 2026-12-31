import 'resource.dart';

class UserProfileStorefront {
  const UserProfileStorefront({
    required this.merchantId,
    required this.shopName,
    this.activeProductCount = 0,
  });

  final int merchantId;
  final String shopName;
  final int activeProductCount;
}

class UserProfile {
  const UserProfile(
    this.id,
    this.name,
    this.avatar,
    this.cover,
    this.description, {
    this.posts = 0,
    this.videoCount = 0,
    this.musicCount = 0,
    this.galleryCount = 0,
    this.gameCount = 0,
    this.literatureCount = 0,
    this.forumTopics = 0,
    this.followers = 0,
    this.following = 0,
    this.favorites = 0,
    this.favoriteTopics = 0,
    this.favoriteProducts = 0,
    this.likes = 0,
    this.comments = 0,
    this.level = 0,
    this.experience = 0,
    this.points = '',
    this.balance = '',
    this.role = '',
    this.standing = 'ACTIVE',
    this.titleBadge = '',
    this.titleColor = '',
    this.avatarFrameUrl = '',
    this.createdAt = '',
    this.gender = '',
    this.race = '',
    this.location = '',
    this.birthday = '',
    this.birthdayMonthDay = '',
    this.ipLocation = '',
    this.followerListVisible = true,
    this.followingListVisible = true,
    this.isFollowing = false,
    this.isCurrentUser = false,
    this.storefront,
  });

  final int id;
  final int posts, forumTopics, followers, following;
  final int videoCount, musicCount, galleryCount, gameCount, literatureCount;
  final int favorites, favoriteTopics, favoriteProducts;
  final int likes, comments, level, experience;
  final String name, avatar, cover, description;
  final String points, balance, role, standing;
  final String titleBadge, titleColor, avatarFrameUrl, createdAt;
  final String gender, race, location, birthday, birthdayMonthDay, ipLocation;
  final bool followerListVisible, followingListVisible;
  final bool isFollowing, isCurrentUser;
  final UserProfileStorefront? storefront;

  /// Unified favorite sum matching the website's `totalFavoriteCount` rule.
  int get totalFavorites => favorites + favoriteTopics + favoriteProducts;

  int worksCountForKind(ResourceKind kind) => switch (kind) {
    ResourceKind.video => videoCount,
    ResourceKind.music => musicCount,
    ResourceKind.gallery => galleryCount,
    ResourceKind.game => gameCount,
    ResourceKind.article => literatureCount,
  };
}

class UserProfilePatch {
  const UserProfilePatch({
    this.nickname,
    this.avatar,
    this.banner,
    this.bio,
    this.gender,
    this.race,
    this.location,
    this.birthday,
  });

  final String? nickname;
  final String? avatar;
  final String? banner;
  final String? bio;
  final String? gender;
  final String? race;
  final String? location;
  final String? birthday;
}

/// Opaque credentials never enter URLs, presentation state or general caches.
class AuthenticatedUser {
  const AuthenticatedUser(this.profile, this.credential);
  final UserProfile profile;
  final String credential;
}

enum AccountWebPage { registration, passwordReset, accountSecurity }

enum AuthMode { login, register, forgotPassword }

enum ReportTargetKind {
  user('举报用户'),
  article('举报作品'),
  topic('举报帖子'),
  reply('举报回复'),
  comment('举报评论');

  const ReportTargetKind(this.title);
  final String title;
}

enum DirectMessagePolicy {
  all('所有人'),
  followingOnly('我关注的人或已有会话'),
  mutualFollow('仅互相关注好友'),
  none('仅接收站务通知');

  const DirectMessagePolicy(this.label);
  final String label;
}

enum ProfileVisibilityLevel {
  publicProfile('所有人可见'),
  friends('仅互相关注好友可见'),
  privateProfile('仅自己可见');

  const ProfileVisibilityLevel(this.label);
  final String label;
}

class UserPrivacySettings {
  const UserPrivacySettings({
    this.followingListPublic = true,
    this.followerListPublic = true,
    this.birthdayPublic = true,
    this.profileVisibility = ProfileVisibilityLevel.publicProfile,
    this.directMessagePolicy = DirectMessagePolicy.all,
  });

  final bool followingListPublic;
  final bool followerListPublic;
  final bool birthdayPublic;
  final ProfileVisibilityLevel profileVisibility;
  final DirectMessagePolicy directMessagePolicy;

  UserPrivacySettings copyWith({
    bool? followingListPublic,
    bool? followerListPublic,
    bool? birthdayPublic,
    ProfileVisibilityLevel? profileVisibility,
    DirectMessagePolicy? directMessagePolicy,
  }) => UserPrivacySettings(
    followingListPublic: followingListPublic ?? this.followingListPublic,
    followerListPublic: followerListPublic ?? this.followerListPublic,
    birthdayPublic: birthdayPublic ?? this.birthdayPublic,
    profileVisibility: profileVisibility ?? this.profileVisibility,
    directMessagePolicy: directMessagePolicy ?? this.directMessagePolicy,
  );
}

class BlockedUser {
  const BlockedUser({
    required this.userId,
    required this.username,
    required this.nickname,
    this.avatar = '',
    this.blockedAt = '',
  });

  final int userId;
  final String username;
  final String nickname;
  final String avatar;
  final String blockedAt;
}
