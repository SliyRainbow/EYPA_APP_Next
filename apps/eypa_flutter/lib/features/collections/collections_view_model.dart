import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/collection_folder.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/resource.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/community_repository.dart';
import '../../domain/repositories/resource_repository.dart';
import '../resources/resource_filter_bar.dart';

typedef CollectionsAppBarActionState = ({
  bool canManageFolders,
  bool mutatingFolder,
});

typedef CollectionsFilterState = ({
  ResourceKind? selectedType,
  String? keyword,
});

typedef CollectionsFeedQuery = ({
  int? selectedFolderId,
  bool hasSelectedFolder,
  ResourceKind? selectedType,
  String? keyword,
  bool canManageFolders,
});

class CollectionsViewModel extends SessionViewModel {
  CollectionsViewModel(
    this.resourceRepository,
    super.session, {
    this.community,
    this.commerce,
    this.ownerId,
    this.ownerName,
    this.demo = false,
  }) : topics = PagedListViewModel(
         (page) => community == null
             ? Future.value(PageSlice<CommunityPost>(const [], false))
             : community.favoriteTopics(page),
         (item) => item.id,
       ),
       products = PagedListViewModel(
         (page) => commerce == null
             ? Future.value(PageSlice<StorefrontProduct>(const [], false))
             : commerce.favoriteProducts(page),
         (item) => item.id,
       ) {
    _canViewCollectionsNotifier = ValueNotifier<bool>(canViewCollections);
    _appBarActionNotifier = ValueNotifier<CollectionsAppBarActionState>(
      _currentAppBarActionState(),
    );
    _filtersNotifier = ValueNotifier<CollectionsFilterState>(
      _currentFilterState(),
    );
    _feedQueryNotifier = ValueNotifier<CollectionsFeedQuery>(
      _currentFeedQuery(),
    );
    resources = PagedListViewModel(_loadFavoritesPage, (item) => item.id);
    if (canViewCollections) {
      unawaited(loadFolders());
    }
  }

  final ResourceRepository resourceRepository;
  final CommunityRepository? community;
  final CommerceRepository? commerce;
  final int? ownerId;
  final String? ownerName;
  final bool demo;
  late final PagedListViewModel<Resource> resources;
  final PagedListViewModel<CommunityPost> topics;
  final PagedListViewModel<StorefrontProduct> products;

  List<CollectionFolder> folders = const [];
  int? selectedFolderId;
  ResourceKind? selectedType;
  String? keyword;
  bool foldersLoading = false;
  bool mutatingFolder = false;
  bool mutatingItem = false;
  String? foldersError;
  String? actionError;

  late final ValueNotifier<bool> _canViewCollectionsNotifier;
  late final ValueNotifier<CollectionsAppBarActionState> _appBarActionNotifier;
  final ValueNotifier<int> _foldersNotifier = ValueNotifier<int>(0);
  late final ValueNotifier<CollectionsFilterState> _filtersNotifier;
  late final ValueNotifier<CollectionsFeedQuery> _feedQueryNotifier;

  ValueListenable<bool> get canViewCollectionsListenable =>
      _canViewCollectionsNotifier;
  ValueListenable<CollectionsAppBarActionState> get appBarActionListenable =>
      _appBarActionNotifier;
  Listenable get foldersListenable => _foldersNotifier;
  ValueListenable<CollectionsFilterState> get filtersListenable =>
      _filtersNotifier;
  ValueListenable<CollectionsFeedQuery> get feedQueryListenable =>
      _feedQueryNotifier;

  CollectionsAppBarActionState _currentAppBarActionState() =>
      (canManageFolders: canManageFolders, mutatingFolder: mutatingFolder);

  CollectionsFilterState _currentFilterState() =>
      (selectedType: selectedType, keyword: keyword);

  CollectionsFeedQuery _currentFeedQuery() => (
    selectedFolderId: selectedFolderId,
    hasSelectedFolder: selectedFolder != null,
    selectedType: selectedType,
    keyword: keyword,
    canManageFolders: canManageFolders,
  );

  void _syncCanViewCollections() {
    if (!disposed) {
      _canViewCollectionsNotifier.value = canViewCollections;
    }
  }

  void _syncAppBarAction() {
    if (!disposed) {
      _appBarActionNotifier.value = _currentAppBarActionState();
    }
  }

  void _notifyFolders() {
    if (!disposed) {
      _foldersNotifier.value++;
    }
  }

  void _syncFilters() {
    if (!disposed) {
      _filtersNotifier.value = _currentFilterState();
    }
  }

  void _syncFeedQuery() {
    if (!disposed) {
      _feedQueryNotifier.value = _currentFeedQuery();
    }
  }

  bool get isPublicProfileView => ownerId != null;
  bool get isOwner => ownerId == null
      ? (isLoggedIn || demo)
      : (isLoggedIn && session.profile?.id == ownerId);
  bool get canViewCollections => isPublicProfileView || isLoggedIn || demo;
  bool get canManageFolders => isOwner;
  bool get hasActiveFilter => selectedType != null || keyword != null;

  static const int _maxConcurrentRemovals = 5;

  bool get hasTopicsTab => !isPublicProfileView && community != null;
  bool get hasProductsTab => !isPublicProfileView && commerce != null;

  CollectionFolder? get selectedFolder {
    final targetId = selectedFolderId;
    if (targetId == null) return null;
    for (final folder in folders) {
      if (folder.id == targetId) return folder;
    }
    return null;
  }

  Future<PageSlice<Resource>> _loadFavoritesPage(int page) {
    final targetOwner = ownerId;
    if (targetOwner != null) {
      return resourceRepository.userFavorites(
        targetOwner,
        page,
        collectionId: selectedFolderId,
        type: selectedType,
        keyword: keyword,
      );
    }
    return resourceRepository.favorites(
      page,
      collectionId: selectedFolderId,
      type: selectedType,
      keyword: keyword,
    );
  }

  Future<void> loadFolders() async {
    if (disposed || !canViewCollections) return;
    final request = revision;
    foldersLoading = true;
    foldersError = null;
    _notifyFolders();
    notifyListeners();
    try {
      final targetOwner = ownerId;
      final loaded = targetOwner != null
          ? await resourceRepository.userCollectionFolders(targetOwner)
          : await resourceRepository.collectionFolders();
      if (disposed || request != revision) return;
      folders = List.unmodifiable(loaded);
      if (selectedFolderId != null &&
          !folders.any((folder) => folder.id == selectedFolderId)) {
        selectedFolderId = null;
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        foldersError = formatUserError(exception, fallback: '加载收藏夹失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        foldersLoading = false;
        _syncFeedQuery();
        _notifyFolders();
        notifyListeners();
      }
    }
  }

  Future<void> refreshAll() async {
    if (disposed || !canViewCollections) return;
    await Future.wait([loadFolders(), resources.refresh()]);
  }

  Future<void> selectFolder(int? folderId) async {
    if (disposed || selectedFolderId == folderId) return;
    selectedFolderId = folderId;
    actionError = null;
    _syncFeedQuery();
    _notifyFolders();
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> selectType(ResourceKind? type) async {
    if (disposed || selectedType == type) return;
    selectedType = type;
    actionError = null;
    _syncFilters();
    _syncFeedQuery();
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> setKeyword(String? raw) async {
    final next = normalizeResourceFilterKeyword(raw);
    if (disposed || keyword == next) return;
    keyword = next;
    actionError = null;
    _syncFilters();
    _syncFeedQuery();
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> applyFilters({ResourceKind? type, String? keyword}) async {
    final nextKeyword = normalizeResourceFilterKeyword(keyword);
    if (disposed || (selectedType == type && this.keyword == nextKeyword)) {
      return;
    }
    selectedType = type;
    this.keyword = nextKeyword;
    actionError = null;
    _syncFilters();
    _syncFeedQuery();
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> resetFilters() async {
    if (disposed || !hasActiveFilter) return;
    selectedType = null;
    keyword = null;
    actionError = null;
    _syncFilters();
    _syncFeedQuery();
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<bool> _removeFromFoldersInParallel(
    Iterable<int> folderIds,
    int resourceId,
    int request,
  ) async {
    final uniqueIds = folderIds.toSet().toList(growable: false);
    if (uniqueIds.isEmpty) return !disposed && request == revision;
    for (var i = 0; i < uniqueIds.length; i += _maxConcurrentRemovals) {
      if (disposed || request != revision) return false;
      final end = math.min(i + _maxConcurrentRemovals, uniqueIds.length);
      final batch = uniqueIds.sublist(i, end);
      await Future.wait(
        batch.map(
          (id) =>
              resourceRepository.removeArticleFromCollection(id, resourceId),
        ),
        eagerError: false,
      );
      if (disposed || request != revision) return false;
    }
    return true;
  }

  Future<bool> removeResourceFromFolder(Resource resource) async {
    if (disposed || mutatingItem || !canManageFolders) return false;
    final request = revision;
    final folderId = selectedFolderId;
    mutatingItem = true;
    actionError = null;
    notifyListeners();
    try {
      if (folderId != null) {
        await resourceRepository.removeArticleFromCollection(
          folderId,
          resource.id,
        );
      } else {
        final membership = await resourceRepository.articleCollectionMembership(
          resource.id,
        );
        if (disposed || request != revision) return false;
        final completed = await _removeFromFoldersInParallel(
          membership.collectionIds,
          resource.id,
          request,
        );
        if (!completed) return false;
      }
      if (disposed || request != revision) return false;
      resources.remove(resource.id);
      await loadFolders();
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '移出收藏夹失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        mutatingItem = false;
        notifyListeners();
      }
    }
  }

  Future<bool> moveResourceToFolder(
    Resource resource,
    CollectionFolder targetFolder,
  ) async {
    if (disposed || mutatingItem || !canManageFolders) return false;
    final sourceFolderId = selectedFolderId;
    if (sourceFolderId == targetFolder.id) return true;
    final request = revision;
    mutatingItem = true;
    actionError = null;
    notifyListeners();
    try {
      if (sourceFolderId != null) {
        await resourceRepository.addArticleToCollection(
          targetFolder.id,
          resource.id,
        );
        if (disposed || request != revision) return false;
        await resourceRepository.removeArticleFromCollection(
          sourceFolderId,
          resource.id,
        );
        if (disposed || request != revision) return false;
        resources.remove(resource.id);
      } else {
        final membership = await resourceRepository.articleCollectionMembership(
          resource.id,
        );
        if (disposed || request != revision) return false;
        if (!membership.collectionIds.contains(targetFolder.id)) {
          await resourceRepository.addArticleToCollection(
            targetFolder.id,
            resource.id,
          );
          if (disposed || request != revision) return false;
        }
        final otherFolderIds = membership.collectionIds.where(
          (id) => id != targetFolder.id,
        );
        final completed = await _removeFromFoldersInParallel(
          otherFolderIds,
          resource.id,
          request,
        );
        if (!completed) return false;
      }
      if (disposed || request != revision) return false;
      await loadFolders();
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '移动到收藏夹失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        mutatingItem = false;
        notifyListeners();
      }
    }
  }

  Future<CollectionFolder?> createFolder({
    required String name,
    String? description,
    CollectionVisibility visibility = CollectionVisibility.publicCollection,
  }) async {
    if (disposed || mutatingFolder || !canManageFolders) return null;
    final request = revision;
    mutatingFolder = true;
    actionError = null;
    _syncAppBarAction();
    _notifyFolders();
    notifyListeners();
    try {
      final created = await resourceRepository.createCollectionFolder(
        name: name,
        description: description,
        visibility: visibility,
      );
      if (disposed || request != revision) return null;
      folders = List.unmodifiable([...folders, created]);
      return created;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '创建收藏夹失败，请稍后重试');
      }
      return null;
    } finally {
      if (!disposed && request == revision) {
        mutatingFolder = false;
        _syncAppBarAction();
        _notifyFolders();
        notifyListeners();
      }
    }
  }

  Future<CollectionFolder?> updateFolder(
    int collectionId, {
    String? name,
    String? description,
    CollectionVisibility? visibility,
  }) async {
    if (disposed || mutatingFolder || !canManageFolders) return null;
    final request = revision;
    mutatingFolder = true;
    actionError = null;
    _syncAppBarAction();
    _notifyFolders();
    notifyListeners();
    try {
      final updated = await resourceRepository.updateCollectionFolder(
        collectionId,
        name: name,
        description: description,
        visibility: visibility,
      );
      if (disposed || request != revision) return null;
      folders = List.unmodifiable([
        for (final folder in folders)
          if (folder.id == collectionId) updated else folder,
      ]);
      return updated;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '更新收藏夹失败，请稍后重试');
      }
      return null;
    } finally {
      if (!disposed && request == revision) {
        mutatingFolder = false;
        _syncAppBarAction();
        _notifyFolders();
        notifyListeners();
      }
    }
  }

  Future<bool> toggleFolderVisibility(CollectionFolder folder) async {
    final target = folder.isPublic
        ? CollectionVisibility.privateCollection
        : CollectionVisibility.publicCollection;
    final updated = await updateFolder(folder.id, visibility: target);
    return updated != null;
  }

  Future<bool> deleteFolder(CollectionFolder folder) async {
    if (disposed || mutatingFolder || !canManageFolders) return false;
    if (folder.isDefault) {
      actionError = '默认收藏夹不可删除';
      notifyListeners();
      return false;
    }
    final request = revision;
    mutatingFolder = true;
    actionError = null;
    _syncAppBarAction();
    _notifyFolders();
    notifyListeners();
    try {
      final ok = await resourceRepository.deleteCollectionFolder(folder.id);
      if (disposed || request != revision) return false;
      if (ok) {
        folders = List.unmodifiable(
          folders.where((item) => item.id != folder.id),
        );
        if (selectedFolderId == folder.id) {
          selectedFolderId = null;
        }
        unawaited(resources.refresh(discard: true));
      }
      return ok;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '删除收藏夹失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        mutatingFolder = false;
        _syncAppBarAction();
        _syncFeedQuery();
        _notifyFolders();
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    resources.reset();
    topics.reset();
    products.reset();
    folders = const [];
    selectedFolderId = null;
    selectedType = null;
    keyword = null;
    foldersLoading = false;
    mutatingFolder = false;
    mutatingItem = false;
    foldersError = null;
    actionError = null;
    _syncCanViewCollections();
    _syncAppBarAction();
    _syncFilters();
    _syncFeedQuery();
    _notifyFolders();
    if (canViewCollections) {
      resources.loadNext();
      unawaited(loadFolders());
    }
  }

  @override
  void dispose() {
    _canViewCollectionsNotifier.dispose();
    _appBarActionNotifier.dispose();
    _foldersNotifier.dispose();
    _filtersNotifier.dispose();
    _feedQueryNotifier.dispose();
    resources.dispose();
    topics.dispose();
    products.dispose();
    super.dispose();
  }
}
