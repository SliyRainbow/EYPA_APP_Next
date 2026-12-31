import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _AuthorWorksCall {
  const _AuthorWorksCall({
    required this.authorId,
    required this.page,
    required this.type,
    required this.sort,
    required this.keyword,
  });

  final int authorId;
  final int page;
  final ResourceKind? type;
  final AuthorWorkSort sort;
  final String? keyword;
}

class _ControllableResourceRepo extends DemoResourceRepository {
  final List<_AuthorWorksCall> calls = [];
  Future<PageSlice<Resource>> Function(_AuthorWorksCall call)? onAuthorPosts;

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) {
    final call = _AuthorWorksCall(
      authorId: authorId,
      page: page,
      type: type,
      sort: sort,
      keyword: keyword,
    );
    calls.add(call);
    if (onAuthorPosts != null) {
      return onAuthorPosts!(call);
    }
    return Future.value(
      PageSlice([
        Resource(
          id: page * 100 + calls.length,
          title: 'Work-${sort.name}-${keyword ?? 'all'}-p$page',
          cover: '',
          author: '创作者',
          authorId: authorId,
          avatar: '',
          kind: type ?? ResourceKind.video,
        ),
      ], page == 1),
    );
  }
}

class _StubProfileRepo extends DemoProfileRepository {
  @override
  Future<UserProfile> get(int id) async =>
      UserProfile(id, '创作者$id', '', '', '简介', posts: 5);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ProfileViewModel resets to page 1 on sort/keyword change, guards stale responses, preserves filters on refresh, and resets on identity switch',
    () async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final resources = _ControllableResourceRepo();
      final model = ProfileViewModel(
        _StubProfileRepo(),
        deps.session,
        userId: 77,
        resources: resources,
      );
      addTearDown(model.dispose);

      await model.load();
      await model.ensureTabLoaded(PublicProfileTab.works);
      await model.works.loadNext();
      expect(resources.calls.length, 2);
      expect(resources.calls[1].page, 2);

      // Change sort -> resets pagination to page 1
      await model.selectWorksSort(AuthorWorkSort.views);
      expect(resources.calls.last.page, 1);
      expect(resources.calls.last.sort, AuthorWorkSort.views);
      expect(resources.calls.last.keyword, isNull);

      // Stale response guard: slow keyword A resolves AFTER fast keyword B
      final slowA = Completer<PageSlice<Resource>>();
      final fastB = Completer<PageSlice<Resource>>();
      resources.onAuthorPosts = (call) {
        if (call.keyword == 'alpha') return slowA.future;
        if (call.keyword == 'beta') return fastB.future;
        return Future.value(
          PageSlice([
            Resource(
              id: 999,
              title: 'Refreshed-${call.sort.name}-${call.keyword}',
              cover: '',
              author: '创作者',
              authorId: call.authorId,
              avatar: '',
              kind: ResourceKind.video,
            ),
          ], false),
        );
      };

      final futureA = model.applyWorksKeyword('alpha');
      final futureB = model.applyWorksKeyword('  beta  ');
      fastB.complete(
        PageSlice([
          Resource(
            id: 202,
            title: 'Beta Match',
            cover: '',
            author: '创作者',
            authorId: 77,
            avatar: '',
            kind: ResourceKind.video,
          ),
        ], false),
      );
      await futureB;
      slowA.complete(
        PageSlice([
          Resource(
            id: 101,
            title: 'Stale Alpha Match',
            cover: '',
            author: '创作者',
            authorId: 77,
            avatar: '',
            kind: ResourceKind.video,
          ),
        ], false),
      );
      await futureA;

      expect(model.worksKeyword, 'beta');
      expect(model.works.items.map((e) => e.id).toList(), [202]);

      // Pull-to-refresh preserves active type, sort, and keyword
      resources.onAuthorPosts = (call) => Future.value(
        PageSlice([
          Resource(
            id: 999,
            title: 'Refreshed-${call.sort.name}-${call.keyword}',
            cover: '',
            author: '创作者',
            authorId: call.authorId,
            avatar: '',
            kind: ResourceKind.video,
          ),
        ], false),
      );
      await model.refreshTab(PublicProfileTab.works);
      expect(resources.calls.last.page, 1);
      expect(resources.calls.last.sort, AuthorWorkSort.views);
      expect(resources.calls.last.keyword, 'beta');
      expect(model.works.items.single.id, 999);

      // Identity/profile change resets filters back to defaults
      resources.onAuthorPosts = null;
      model.onIdentityChanged();
      expect(model.selectedWorksType, isNull);
      expect(model.selectedWorksSort, AuthorWorkSort.latest);
      expect(model.worksKeyword, '');
    },
  );
}
