import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/content_section.dart';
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
  }) : resources = PagedListViewModel(
         resourceRepository.favorites,
         (item) => item.id,
       ),
       topics = PagedListViewModel(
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
    if (isLoggedIn) {
      unawaited(loadVisibility());
    }
  }

  final ResourceRepository resourceRepository;
  final CommunityRepository? community;
  final CommerceRepository? commerce;
  final PagedListViewModel<Resource> resources;
  final PagedListViewModel<CommunityPost> topics;
  final PagedListViewModel<StorefrontProduct> products;

  CollectionVisibility visibility = CollectionVisibility.publicCollection;
  bool togglingVisibility = false;
  String? actionError;

  bool get hasTopicsTab => community != null;
  bool get hasProductsTab => commerce != null;

  Future<void> loadVisibility() async {
    if (disposed || !isLoggedIn) return;
    final request = revision;
    try {
      final loaded = await resourceRepository.defaultCollectionVisibility();
      if (disposed || request != revision) return;
      visibility = loaded;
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
      visibility = updated;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = exception.toString();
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
    togglingVisibility = false;
    actionError = null;
    visibility = CollectionVisibility.publicCollection;
    if (isLoggedIn) {
      resources.loadNext();
      unawaited(loadVisibility());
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
