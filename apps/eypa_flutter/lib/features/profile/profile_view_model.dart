import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/collection_folder.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/comment_repository.dart';
import '../../domain/repositories/community_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/resource_repository.dart';
import '../../domain/repositories/user_center_repository.dart';
import '../../platform/images/image_picker_service.dart';

enum PublicProfileTab { works, posts, collections, comments }

enum ProfileShellMode {
  guest,
  loading,
  error,
  publicTabbed,
  restrictedPublic,
  account,
}

@immutable
class ProfileShellState {
  const ProfileShellState({
    required this.mode,
    required this.sessionGeneration,
    this.profileId,
    this.authorName = '',
    this.authorAvatar = '',
    this.error,
  });

  final ProfileShellMode mode;
  final int sessionGeneration;
  final int? profileId;
  final String authorName;
  final String authorAvatar;
  final String? error;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileShellState &&
          mode == other.mode &&
          sessionGeneration == other.sessionGeneration &&
          profileId == other.profileId &&
          authorName == other.authorName &&
          authorAvatar == other.authorAvatar &&
          error == other.error;

  @override
  int get hashCode => Object.hash(
    mode,
    sessionGeneration,
    profileId,
    authorName,
    authorAvatar,
    error,
  );
}

@immutable
class ProfileBlockState {
  const ProfileBlockState({
    required this.isOwnProfile,
    required this.blocked,
    required this.blockBusy,
  });

  final bool isOwnProfile;
  final bool blocked;
  final bool blockBusy;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileBlockState &&
          isOwnProfile == other.isOwnProfile &&
          blocked == other.blocked &&
          blockBusy == other.blockBusy;

  @override
  int get hashCode => Object.hash(isOwnProfile, blocked, blockBusy);
}

@immutable
class ProfileHeaderState {
  const ProfileHeaderState({
    required this.profile,
    required this.followers,
    required this.following,
    required this.busy,
    required this.isLoggedIn,
    required this.isOwnProfile,
    required this.showPublicTabs,
    required this.isRestrictedProfile,
    required this.uploadingAvatar,
    required this.uploadingBanner,
  });

  final UserProfile? profile;
  final int followers;
  final bool following;
  final bool busy;
  final bool isLoggedIn;
  final bool isOwnProfile;
  final bool showPublicTabs;
  final bool isRestrictedProfile;
  final bool uploadingAvatar;
  final bool uploadingBanner;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileHeaderState &&
          profile == other.profile &&
          followers == other.followers &&
          following == other.following &&
          busy == other.busy &&
          isLoggedIn == other.isLoggedIn &&
          isOwnProfile == other.isOwnProfile &&
          showPublicTabs == other.showPublicTabs &&
          isRestrictedProfile == other.isRestrictedProfile &&
          uploadingAvatar == other.uploadingAvatar &&
          uploadingBanner == other.uploadingBanner;

  @override
  int get hashCode => Object.hash(
    profile,
    followers,
    following,
    busy,
    isLoggedIn,
    isOwnProfile,
    showPublicTabs,
    isRestrictedProfile,
    uploadingAvatar,
    uploadingBanner,
  );
}

@immutable
class ProfileGrowthState {
  const ProfileGrowthState({
    required this.isLoggedIn,
    required this.growth,
    required this.signingIn,
  });

  final bool isLoggedIn;
  final UserGrowthSummary? growth;
  final bool signingIn;

  bool get hasGrowthCard => isLoggedIn && growth != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileGrowthState &&
          isLoggedIn == other.isLoggedIn &&
          growth == other.growth &&
          signingIn == other.signingIn;

  @override
  int get hashCode => Object.hash(isLoggedIn, growth, signingIn);
}

@immutable
class ProfileWorksFilterState {
  const ProfileWorksFilterState({
    required this.selectedWorksType,
    required this.selectedWorksSort,
    required this.worksKeyword,
  });

  final ResourceKind? selectedWorksType;
  final AuthorWorkSort selectedWorksSort;
  final String worksKeyword;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileWorksFilterState &&
          selectedWorksType == other.selectedWorksType &&
          selectedWorksSort == other.selectedWorksSort &&
          worksKeyword == other.worksKeyword;

  @override
  int get hashCode =>
      Object.hash(selectedWorksType, selectedWorksSort, worksKeyword);
}

@immutable
class ProfileCollectionFoldersState {
  const ProfileCollectionFoldersState({
    required this.collectionFolders,
    required this.selectedFolderId,
    required this.foldersLoading,
    required this.foldersError,
  });

  final List<CollectionFolder> collectionFolders;
  final int? selectedFolderId;
  final bool foldersLoading;
  final String? foldersError;

  CollectionFolder? get selectedCollectionFolder {
    final targetId = selectedFolderId;
    if (targetId == null) return null;
    for (final folder in collectionFolders) {
      if (folder.id == targetId) return folder;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileCollectionFoldersState &&
          listEquals(collectionFolders, other.collectionFolders) &&
          selectedFolderId == other.selectedFolderId &&
          foldersLoading == other.foldersLoading &&
          foldersError == other.foldersError;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(collectionFolders),
    selectedFolderId,
    foldersLoading,
    foldersError,
  );
}

class ProfileViewModel extends SessionViewModel {
  ProfileViewModel(
    this.repository,
    super.session, {
    this.userId,
    this.userCenter,
    this.imagePicker,
    this.resources,
    this.community,
    this.comments,
  }) {
    works = PagedListViewModel(_loadWorksPage, (item) => item.id);
    forumTopics = PagedListViewModel(_loadForumTopicsPage, (item) => item.id);
    publicFavorites = PagedListViewModel(
      _loadPublicFavoritesPage,
      (item) => item.id,
    );
    userComments = PagedListViewModel(_loadUserCommentsPage, (item) => item.id);
    _shellState = ValueNotifier<ProfileShellState>(_computeShellState());
    _blockState = ValueNotifier<ProfileBlockState>(_computeBlockState());
    _headerState = ValueNotifier<ProfileHeaderState>(_computeHeaderState());
    _actionError = ValueNotifier<String?>(actionError);
    _growthState = ValueNotifier<ProfileGrowthState>(_computeGrowthState());
    _worksFilterState = ValueNotifier<ProfileWorksFilterState>(
      _computeWorksFilterState(),
    );
    _collectionFoldersState = ValueNotifier<ProfileCollectionFoldersState>(
      _computeCollectionFoldersState(),
    );
  }

  final ProfileRepository repository;
  final UserCenterRepository? userCenter;
  final ImagePickerService? imagePicker;
  final ResourceRepository? resources;
  final CommunityRepository? community;
  final CommentRepository? comments;
  final int? userId;

  late final PagedListViewModel<Resource> works;
  late final PagedListViewModel<CommunityPost> forumTopics;
  late final PagedListViewModel<Resource> publicFavorites;
  late final PagedListViewModel<UserProfileComment> userComments;

  late final ValueNotifier<ProfileShellState> _shellState;
  late final ValueNotifier<ProfileBlockState> _blockState;
  late final ValueNotifier<ProfileHeaderState> _headerState;
  late final ValueNotifier<String?> _actionError;
  late final ValueNotifier<ProfileGrowthState> _growthState;
  late final ValueNotifier<ProfileWorksFilterState> _worksFilterState;
  late final ValueNotifier<ProfileCollectionFoldersState>
  _collectionFoldersState;

  ValueListenable<ProfileShellState> get shellListenable => _shellState;
  ValueListenable<ProfileBlockState> get blockStateListenable => _blockState;
  ValueListenable<ProfileHeaderState> get headerStateListenable => _headerState;
  ValueListenable<String?> get actionErrorListenable => _actionError;
  ValueListenable<ProfileGrowthState> get growthStateListenable => _growthState;
  ValueListenable<ProfileWorksFilterState> get worksFilterListenable =>
      _worksFilterState;
  ValueListenable<ProfileCollectionFoldersState>
  get collectionFoldersListenable => _collectionFoldersState;

  UserProfile? profile;
  UserGrowthSummary? growth;
  ProfileImageSlot? uploadingSlot;
  PublicProfileTab activeTab = PublicProfileTab.works;
  ResourceKind? selectedWorksType;
  AuthorWorkSort selectedWorksSort = AuthorWorkSort.latest;
  String worksKeyword = '';
  List<CollectionFolder> collectionFolders = const [];
  int? selectedFolderId;
  bool foldersLoading = false;
  bool _foldersLoaded = false;
  int _foldersRevision = 0;
  String? foldersError;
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
  bool get isPublicProfile => userId != null;
  bool get isOwnProfile => id != null && id == session.profile?.id;
  bool get isRestrictedProfile =>
      profile != null && profile!.standing.trim().toUpperCase() != 'ACTIVE';
  bool get showPublicTabs =>
      isPublicProfile && profile != null && !isRestrictedProfile;
  CollectionFolder? get selectedCollectionFolder {
    final targetId = selectedFolderId;
    if (targetId == null) return null;
    for (final folder in collectionFolders) {
      if (folder.id == targetId) return folder;
    }
    return null;
  }

  int get followers =>
      (profile?.followers ?? 0) +
      (following == (profile?.isFollowing ?? false)
          ? 0
          : following
          ? 1
          : -1);

  Future<PageSlice<Resource>> _loadWorksPage(int page) {
    final target = userId;
    final repo = resources;
    if (target == null || repo == null) {
      return Future.value(PageSlice<Resource>(const [], false));
    }
    return repo.authorPosts(
      target,
      page,
      type: selectedWorksType,
      sort: selectedWorksSort,
      keyword: worksKeyword.isEmpty ? null : worksKeyword,
    );
  }

  Future<PageSlice<CommunityPost>> _loadForumTopicsPage(int page) {
    final target = userId;
    final repo = community;
    if (target == null || repo == null) {
      return Future.value(PageSlice<CommunityPost>(const [], false));
    }
    return repo.userTopics(target, page);
  }

  Future<PageSlice<Resource>> _loadPublicFavoritesPage(int page) {
    final target = userId;
    final repo = resources;
    if (target == null || repo == null) {
      return Future.value(PageSlice<Resource>(const [], false));
    }
    return repo.userFavorites(target, page, collectionId: selectedFolderId);
  }

  Future<PageSlice<UserProfileComment>> _loadUserCommentsPage(int page) {
    final target = userId;
    final repo = comments;
    if (target == null || repo == null) {
      return Future.value(PageSlice<UserProfileComment>(const [], false));
    }
    return repo.userComments(target, page);
  }

  void selectTab(PublicProfileTab tab) {
    if (disposed) return;
    activeTab = tab;
    if (showPublicTabs) {
      unawaited(ensureTabLoaded(tab));
    }
  }

  Future<void> _prefetchTab(PublicProfileTab tab) async {
    if (disposed || !isPublicProfile) return;
    await _ensureTabLoadedInternal(tab, allowSpeculative: true);
  }

  Future<void> ensureTabLoaded(PublicProfileTab tab) async {
    if (disposed || !showPublicTabs) return;
    await _ensureTabLoadedInternal(tab, allowSpeculative: false);
  }

  Future<void> _ensureTabLoadedInternal(
    PublicProfileTab tab, {
    required bool allowSpeculative,
  }) async {
    switch (tab) {
      case PublicProfileTab.works:
        if (!works.started) await works.loadNext();
      case PublicProfileTab.posts:
        if (!forumTopics.started) await forumTopics.loadNext();
      case PublicProfileTab.collections:
        if (!_foldersLoaded && !foldersLoading) {
          unawaited(_loadCollectionFolders(allowSpeculative: allowSpeculative));
        }
        if (!publicFavorites.started) await publicFavorites.loadNext();
      case PublicProfileTab.comments:
        if (!userComments.started) await userComments.loadNext();
    }
  }

  Future<void> refreshTab(PublicProfileTab tab) async {
    if (disposed || !showPublicTabs) return;
    switch (tab) {
      case PublicProfileTab.works:
        await works.refresh();
      case PublicProfileTab.posts:
        await forumTopics.refresh();
      case PublicProfileTab.collections:
        await Future.wait([loadCollectionFolders(), publicFavorites.refresh()]);
      case PublicProfileTab.comments:
        await userComments.refresh();
    }
  }

  Future<void> loadCollectionFolders() =>
      _loadCollectionFolders(allowSpeculative: false);

  Future<void> _loadCollectionFolders({required bool allowSpeculative}) async {
    final target = userId;
    final repo = resources;
    if (disposed ||
        !(allowSpeculative ? isPublicProfile : showPublicTabs) ||
        target == null ||
        repo == null) {
      return;
    }
    final request = revision;
    final foldersRequest = _foldersRevision;
    foldersLoading = true;
    foldersError = null;
    notifyListeners();
    try {
      final loaded = await repo.userCollectionFolders(target);
      if (disposed ||
          request != revision ||
          foldersRequest != _foldersRevision) {
        return;
      }
      _foldersLoaded = true;
      collectionFolders = List.unmodifiable(loaded);
      if (selectedFolderId != null &&
          !collectionFolders.any((folder) => folder.id == selectedFolderId)) {
        selectedFolderId = null;
      }
    } catch (exception) {
      if (!disposed &&
          request == revision &&
          foldersRequest == _foldersRevision) {
        foldersError = formatUserError(exception, fallback: '加载收藏夹失败，请稍后重试');
      }
    } finally {
      if (!disposed &&
          request == revision &&
          foldersRequest == _foldersRevision) {
        foldersLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectWorksType(ResourceKind? type) async {
    if (disposed || selectedWorksType == type) return;
    selectedWorksType = type;
    notifyListeners();
    if (showPublicTabs) {
      await works.refresh(discard: true);
    }
  }

  Future<void> selectWorksSort(AuthorWorkSort sort) async {
    if (disposed || selectedWorksSort == sort) return;
    selectedWorksSort = sort;
    notifyListeners();
    if (showPublicTabs) {
      await works.refresh(discard: true);
    }
  }

  Future<void> applyWorksKeyword(String raw) async {
    if (disposed) return;
    var next = raw.trim();
    if (next.length > 100) next = next.substring(0, 100);
    if (worksKeyword == next) return;
    worksKeyword = next;
    notifyListeners();
    if (showPublicTabs) {
      await works.refresh(discard: true);
    }
  }

  Future<void> clearWorksKeyword() => applyWorksKeyword('');

  Future<void> selectCollectionFolder(int? folderId) async {
    if (disposed || selectedFolderId == folderId) return;
    selectedFolderId = folderId;
    notifyListeners();
    if (showPublicTabs) {
      await publicFavorites.refresh(discard: true);
    }
  }

  void _resetPublicTabs() {
    _foldersRevision++;
    works.reset();
    forumTopics.reset();
    publicFavorites.reset();
    userComments.reset();
    selectedWorksType = null;
    selectedWorksSort = AuthorWorkSort.latest;
    worksKeyword = '';
    collectionFolders = const [];
    selectedFolderId = null;
    foldersLoading = false;
    _foldersLoaded = false;
    foldersError = null;
  }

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
      } else {
        if (isPublicProfile) {
          unawaited(_prefetchTab(activeTab));
        }
        if (isLoggedIn && !isOwnProfile) {
          unawaited(_loadBlockStatus(request, target));
        }
      }
      final result = await profileFuture;
      if (disposed || request != revision) return;
      profile = result;
      following = result.isFollowing;
      if (ownAccount) {
        session.syncProfile(result);
      } else if (showPublicTabs) {
        unawaited(ensureTabLoaded(activeTab));
      } else if (isPublicProfile) {
        _resetPublicTabs();
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        if (!ownAccount && isPublicProfile) {
          _resetPublicTabs();
        }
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

  Future<void> _refreshOwnProfile(int request, int targetId) async {
    try {
      final refreshed = await _loadOwnProfileFallback(targetId);
      if (!disposed && request == revision) {
        profile = refreshed;
        session.syncProfile(refreshed);
      }
    } catch (_) {}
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
      final targetId = id;
      await Future.wait([
        _loadGrowth(request),
        if (targetId != null) _refreshOwnProfile(request, targetId),
      ]);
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

  ProfileShellState _computeShellState() {
    final currentProfile = profile;
    final ProfileShellMode mode;
    if (id == null) {
      mode = ProfileShellMode.guest;
    } else if (loading && currentProfile == null) {
      mode = ProfileShellMode.loading;
    } else if (currentProfile == null) {
      mode = ProfileShellMode.error;
    } else if (showPublicTabs) {
      mode = ProfileShellMode.publicTabbed;
    } else if (isPublicProfile && isRestrictedProfile) {
      mode = ProfileShellMode.restrictedPublic;
    } else {
      mode = ProfileShellMode.account;
    }
    return ProfileShellState(
      mode: mode,
      sessionGeneration: session.generation,
      profileId: currentProfile?.id,
      authorName: mode == ProfileShellMode.publicTabbed
          ? currentProfile!.name
          : '',
      authorAvatar: mode == ProfileShellMode.publicTabbed
          ? currentProfile!.avatar
          : '',
      error: mode == ProfileShellMode.error ? error : null,
    );
  }

  ProfileBlockState _computeBlockState() => ProfileBlockState(
    isOwnProfile: isOwnProfile,
    blocked: blocked,
    blockBusy: blockBusy,
  );

  ProfileHeaderState _computeHeaderState() => ProfileHeaderState(
    profile: profile,
    followers: followers,
    following: following,
    busy: busy,
    isLoggedIn: isLoggedIn,
    isOwnProfile: isOwnProfile,
    showPublicTabs: showPublicTabs,
    isRestrictedProfile: isRestrictedProfile,
    uploadingAvatar: uploadingAvatar,
    uploadingBanner: uploadingBanner,
  );

  ProfileGrowthState _computeGrowthState() => ProfileGrowthState(
    isLoggedIn: isLoggedIn,
    growth: growth,
    signingIn: signingIn,
  );

  ProfileWorksFilterState _computeWorksFilterState() => ProfileWorksFilterState(
    selectedWorksType: selectedWorksType,
    selectedWorksSort: selectedWorksSort,
    worksKeyword: worksKeyword,
  );

  ProfileCollectionFoldersState _computeCollectionFoldersState() =>
      ProfileCollectionFoldersState(
        collectionFolders: collectionFolders,
        selectedFolderId: selectedFolderId,
        foldersLoading: foldersLoading,
        foldersError: foldersError,
      );

  void _syncStateSlices() {
    if (disposed) return;
    _shellState.value = _computeShellState();
    _blockState.value = _computeBlockState();
    _headerState.value = _computeHeaderState();
    _actionError.value = actionError;
    _growthState.value = _computeGrowthState();
    _worksFilterState.value = _computeWorksFilterState();
    _collectionFoldersState.value = _computeCollectionFoldersState();
  }

  @override
  void notifyListeners() {
    _syncStateSlices();
    super.notifyListeners();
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
    _resetPublicTabs();
    _syncStateSlices();
    if (id != null) load();
  }

  @override
  void dispose() {
    works.dispose();
    forumTopics.dispose();
    publicFavorites.dispose();
    userComments.dispose();
    _shellState.dispose();
    _blockState.dispose();
    _headerState.dispose();
    _actionError.dispose();
    _growthState.dispose();
    _worksFilterState.dispose();
    _collectionFoldersState.dispose();
    super.dispose();
  }
}
