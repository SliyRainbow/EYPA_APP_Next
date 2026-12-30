import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/user_center_repository.dart';
import '../../platform/images/image_picker_service.dart';

class ProfileViewModel extends SessionViewModel {
  ProfileViewModel(
    this.repository,
    super.session, {
    this.userId,
    this.userCenter,
    this.imagePicker,
  });

  final ProfileRepository repository;
  final UserCenterRepository? userCenter;
  final ImagePickerService? imagePicker;
  final int? userId;

  UserProfile? profile;
  UserGrowthSummary? growth;
  ProfileImageSlot? uploadingSlot;
  bool loading = false,
      busy = false,
      signingIn = false,
      following = false,
      blocked = false,
      blockBusy = false;
  String? error, actionError;

  bool get uploadingAvatar => uploadingSlot == ProfileImageSlot.avatar;
  bool get uploadingBanner => uploadingSlot == ProfileImageSlot.banner;

  int? get id => userId ?? session.profile?.id;
  bool get isOwnProfile => id != null && id == session.profile?.id;
  int get followers =>
      (profile?.followers ?? 0) +
      (following == (profile?.isFollowing ?? false)
          ? 0
          : following
          ? 1
          : -1);

  Future<void> load() async {
    if (disposed || id == null) return;
    final request = ++revision, target = id!;
    final ownAccount = userId == null && isLoggedIn;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final profileFuture = ownAccount
          ? _loadOwnProfileFallback(target)
          : repository.get(target);
      if (ownAccount) {
        unawaited(_loadGrowth(request));
      } else if (isLoggedIn && !isOwnProfile) {
        unawaited(_loadBlockStatus(request, target));
      }
      final result = await profileFuture;
      if (disposed || request != revision) return;
      profile = result;
      following = result.isFollowing;
      if (ownAccount) {
        session.syncProfile(result);
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '加载个人资料失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<UserProfile> _loadOwnProfileFallback(int target) async {
    try {
      return await repository.getMyProfile();
    } catch (_) {
      return repository.get(target);
    }
  }

  Future<void> _loadGrowth(int request) async {
    final center = userCenter;
    if (center == null || !isLoggedIn) return;
    try {
      final summary = await center.growthSummary();
      if (disposed || request != revision) return;
      growth = summary;
      notifyListeners();
    } catch (_) {
      /* Growth summary must never block core profile presentation. */
    }
  }

  Future<void> _loadBlockStatus(int request, int targetId) async {
    if (!isLoggedIn || isOwnProfile) return;
    try {
      final value = await repository.isBlocked(targetId);
      if (disposed || request != revision) return;
      blocked = value;
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> toggleBlock() async {
    final target = id;
    if (blockBusy ||
        disposed ||
        !isLoggedIn ||
        isOwnProfile ||
        target == null) {
      return false;
    }
    final request = revision;
    final nextBlocked = !blocked;
    blockBusy = true;
    actionError = null;
    notifyListeners();
    try {
      await repository.setBlocked(target, nextBlocked);
      if (disposed || request != revision) return false;
      blocked = nextBlocked;
      if (nextBlocked) following = false;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '更新拉黑状态失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        blockBusy = false;
        notifyListeners();
      }
    }
  }

  Future<SignInReward?> signIn() async {
    final center = userCenter;
    if (center == null || signingIn || disposed || !isLoggedIn) return null;
    final request = revision;
    signingIn = true;
    actionError = null;
    notifyListeners();
    try {
      final reward = await center.signIn();
      if (disposed || request != revision) return null;
      await _loadGrowth(request);
      if (!disposed && request == revision && id != null) {
        try {
          final refreshed = await _loadOwnProfileFallback(id!);
          if (!disposed && request == revision) {
            profile = refreshed;
            session.syncProfile(refreshed);
          }
        } catch (_) {}
      }
      return reward;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '签到失败，请稍后重试');
      }
      return null;
    } finally {
      if (!disposed && request == revision) {
        signingIn = false;
        notifyListeners();
      }
    }
  }

  Future<bool> updateProfile(UserProfilePatch patch) async {
    if (busy || disposed || !isLoggedIn) return false;
    final request = revision;
    busy = true;
    actionError = null;
    notifyListeners();
    try {
      final updated = await repository.updateMyProfile(patch);
      if (disposed || request != revision) return false;
      profile = updated;
      session.syncProfile(updated);
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '保存个人资料失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<bool> pickAndUploadImage(ProfileImageSlot slot) async {
    final picker = imagePicker;
    if (picker == null ||
        uploadingSlot != null ||
        busy ||
        disposed ||
        !isLoggedIn) {
      return false;
    }
    final request = revision;
    UploadableImage? selected;
    try {
      selected = await picker.pickProfileImage(slot);
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '选择图片失败，请稍后重试');
        notifyListeners();
      }
      return false;
    }
    if (selected == null || disposed || request != revision) return false;

    uploadingSlot = slot;
    actionError = null;
    notifyListeners();
    try {
      final contentUrl = await repository.uploadProfileImage(selected);
      if (disposed || request != revision) return false;
      final patch = slot == ProfileImageSlot.avatar
          ? UserProfilePatch(avatar: contentUrl)
          : UserProfilePatch(banner: contentUrl);
      final updated = await repository.updateMyProfile(patch);
      if (disposed || request != revision) return false;
      profile = updated;
      session.syncProfile(updated);
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '上传图片失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        uploadingSlot = null;
        notifyListeners();
      }
    }
  }

  Future<bool> toggleFollow() async {
    if (busy || disposed || id == null) return false;
    final request = revision;
    busy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await repository.setFollowing(id!, !following);
      if (disposed || request != revision) return false;
      following = result;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '更新关注状态失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<bool> logout() async {
    try {
      await session.logout();
      return true;
    } catch (_) {
      if (!disposed) {
        actionError = '本机登录凭据清理失败，请重试';
        notifyListeners();
      }
      return false;
    }
  }

  @override
  void onIdentityChanged() {
    profile = null;
    growth = null;
    uploadingSlot = null;
    following = false;
    blocked = false;
    blockBusy = false;
    loading = false;
    busy = false;
    signingIn = false;
    error = null;
    actionError = null;
    if (id != null) load();
  }
}
