import '../models/moderation.dart';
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
  Future<void> reportTarget(
    ReportTargetKind kind,
    int targetId, {
    required String reason,
    required String description,
  });
  Future<PageSlice<MyModerationReport>> myReports(
    int page, {
    ModerationReportStatus? status,
    int size = 20,
  });
  Future<List<MySanction>> mySanctions({int limit = 50});
  Future<SanctionAppealSummary> submitSanctionAppeal({
    required String sanctionId,
    required String reason,
  });
  Future<UserPrivacySettings> getPrivacySettings();
  Future<UserPrivacySettings> updatePrivacySettings(
    UserPrivacySettings settings,
  );
  Future<List<BlockedUser>> blockedUsers();
  Future<bool> isBlocked(int targetUserId);
  Future<void> setBlocked(int targetUserId, bool blocked);
}
