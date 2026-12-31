import 'dart:async';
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
  bool togglingVisibility = false;
  String? foldersError;
  String? actionError;

  CollectionVisibility _fallbackVisibility =
      CollectionVisibility.publicCollection;

  bool get isPublicProfileView => ownerId != null;
  bool get isOwner => ownerId == null
      ? (isLoggedIn || demo)
      : (isLoggedIn && session.profile?.id == ownerId);
  bool get canViewCollections => isPublicProfileView || isLoggedIn || demo;
  bool get canManageFolders => isOwner;
  bool get hasActiveFilter => selectedType != null || keyword != null;

  static String? _normalizeKeyword(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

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

  CollectionVisibility get visibility {
    for (final folder in folders) {
      if (folder.isDefault) return folder.visibility;
    }
    return _fallbackVisibility;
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
      for (final folder in folders) {
        if (folder.isDefault) {
          _fallbackVisibility = folder.visibility;
          break;
        }
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        foldersError = formatUserError(exception, fallback: '加载收藏夹失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        foldersLoading = false;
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
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> selectType(ResourceKind? type) async {
    if (disposed || selectedType == type) return;
    selectedType = type;
    actionError = null;
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> setKeyword(String? raw) async {
    final next = _normalizeKeyword(raw);
    if (disposed || keyword == next) return;
    keyword = next;
    actionError = null;
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> applyFilters({ResourceKind? type, String? keyword}) async {
    final nextKeyword = _normalizeKeyword(keyword);
    if (disposed || (selectedType == type && this.keyword == nextKeyword)) {
      return;
    }
    selectedType = type;
    this.keyword = nextKeyword;
    actionError = null;
    notifyListeners();
    await resources.refresh(discard: true);
  }

  Future<void> resetFilters() async {
    if (disposed || !hasActiveFilter) return;
    selectedType = null;
    keyword = null;
    actionError = null;
    notifyListeners();
    await resources.refresh(discard: true);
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
        for (final id in membership.collectionIds) {
          await resourceRepository.removeArticleFromCollection(id, resource.id);
          if (disposed || request != revision) return false;
        }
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
        for (final id in membership.collectionIds) {
          if (id == targetFolder.id) continue;
          await resourceRepository.removeArticleFromCollection(id, resource.id);
          if (disposed || request != revision) return false;
        }
      }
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
      if (updated.isDefault) {
        _fallbackVisibility = updated.visibility;
      }
      return updated;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '更新收藏夹失败，请稍后重试');
      }
      return null;
    } finally {
      if (!disposed && request == revision) {
        mutatingFolder = false;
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
        notifyListeners();
      }
    }
  }

  Future<void> loadVisibility() async {
    if (disposed || !isLoggedIn) return;
    final request = revision;
    try {
      final loaded = await resourceRepository.defaultCollectionVisibility();
      if (disposed || request != revision) return;
      _fallbackVisibility = loaded;
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> toggleVisibility() async {
    if (disposed || togglingVisibility || !isLoggedIn) return false;
    final request = revision;
    final target = visibility == CollectionVisibility.publicCollection
        ? CollectionVisibility.privateCollection
        : CollectionVisibility.publicCollection;
    togglingVisibility = true;
    actionError = null;
    notifyListeners();
    try {
      final updated = await resourceRepository.setDefaultCollectionVisibility(
        target,
      );
      if (disposed || request != revision) return false;
      _fallbackVisibility = updated;
      folders = List.unmodifiable([
        for (final folder in folders)
          if (folder.isDefault)
            folder.copyWith(visibility: updated)
          else
            folder,
      ]);
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '更新收藏夹可见性失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        togglingVisibility = false;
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
    togglingVisibility = false;
    foldersError = null;
    actionError = null;
    _fallbackVisibility = CollectionVisibility.publicCollection;
    if (canViewCollections) {
      resources.loadNext();
      unawaited(loadFolders());
    }
  }

  @override
  void dispose() {
    resources.dispose();
    topics.dispose();
    products.dispose();
    super.dispose();
  }
}
