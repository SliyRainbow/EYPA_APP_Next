import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import '../support/account_fixture.dart';

class GatedProfiles extends DemoProfileRepository {
  final gets = <Completer<UserProfile>>[];
  final follow = Completer<bool>();
  int followCalls = 0;
  @override
  Future<UserProfile> get(int id) {
    final operation = Completer<UserProfile>();
    gets.add(operation);
    return operation.future;
  }

  @override
  Future<bool> setFollowing(int id, bool active) {
    followCalls++;
    return follow.future;
  }
}

class RelatedResources extends DemoResourceRepository {
  int authorReads = 0;
  int relatedReads = 0;
  @override
  Future<PageSlice<Resource>> authorPosts(int id, int page) async {
    authorReads++;
    return PageSlice([], false);
  }

  @override
  Future<List<Resource>> related(Resource resource) async {
    relatedReads++;
    return [
      DemoResourceRepository.resources.first,
      for (var i = 0; i < 12; i++)
        Resource(
          id: i + 2,
          title: '作品$i',
          cover: '',
          author: '作者',
          authorId: i + 10,
          avatar: '',
          kind: ResourceKind.article,
        ),
    ];
  }
}

void main() {
  test(
    'old author state and follow completion cannot cross an identity change',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('second', 'password');
      final profiles = GatedProfiles();
      final model = ResourceDetailViewModel(
        DemoResourceRepository(),
        DemoResourceRepository.resources.first,
        session,
        profiles: profiles,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      await model.load();
      profiles.gets.first.complete(const UserProfile(1, 'author', '', '', ''));
      await Future<void>.delayed(Duration.zero);
      final following = model.toggleFollow();
      expect(await model.toggleFollow(), isFalse);
      expect(profiles.followCalls, 1);
      await session.logout();
      await Future<void>.delayed(Duration.zero);
      profiles.follow.complete(true);
      expect(await following, isFalse);
      expect(model.following, isFalse);
      expect(model.followBusy, isFalse);
      expect(model.author, isNull);
      profiles.gets.last.complete(const UserProfile(1, 'author', '', '', ''));
      await Future<void>.delayed(Duration.zero);
      expect(model.following, isFalse);
    },
  );

  test(
    'related works are cross-author, exclude the current resource and remain bounded',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final resources = RelatedResources();
      final model = ResourceDetailViewModel(
        resources,
        DemoResourceRepository.resources.first,
        session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      await model.load();
      await Future<void>.delayed(Duration.zero);
      expect(model.related, hasLength(6));
      expect(
        model.related.any((item) => item.id == model.resource.id),
        isFalse,
      );
      expect(resources.relatedReads, 1);
      expect(resources.authorReads, 0);
      model.selectEpisode(1);
      expect(resources.relatedReads, 1);
    },
  );
}
