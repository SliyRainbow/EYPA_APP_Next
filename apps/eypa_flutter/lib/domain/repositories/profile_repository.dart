import '../models/page_slice.dart';
import '../models/user_center.dart';
import '../models/user_profile.dart';

enum UserRelation { followers, following }

abstract interface class ProfileRepository {
  Future<UserProfile> get(int id);
  Future<UserProfile> getMyProfile();
  Future<UserProfile> updateMyProfile(UserProfilePatch patch);
  Future<String> uploadProfileImage(UploadableImage image);
  Future<PageSlice<UserProfile>> searchUsers(int page, String query);
  Future<bool> setFollowing(int id, bool active);
  Future<PageSlice<UserProfile>> relations(
    int id,
    int page,
    UserRelation relation,
  );
  Future<void> report(
    int id, {
    required String reason,
    required String description,
  });
  Future<void> reportTarget(
    ReportTargetKind kind,
    int targetId, {
    required String reason,
    required String description,
  });
  Future<UserPrivacySettings> getPrivacySettings();
  Future<UserPrivacySettings> updatePrivacySettings(
    UserPrivacySettings settings,
  );
  Future<List<BlockedUser>> blockedUsers();
  Future<bool> isBlocked(int targetUserId);
  Future<void> setBlocked(int targetUserId, bool blocked);
}
