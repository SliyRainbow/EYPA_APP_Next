import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_profile_repository.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/next_user_center_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _PublicFixture {
  _PublicFixture() {
    session = Session(NextAccountRepository(api), MemoryTokenStore());
    client = NextClient(api, session);
    media = MediaAccessCoordinator(NextMediaGateway(client), session);
  }
  final api = ApiClient();
  late final Session session;
  late final NextClient client;
  late final MediaAccessCoordinator media;
  void dispose() {
    media.dispose();
    session.dispose();
    api.close();
  }
}

void main() {
  const live = bool.fromEnvironment('EYPA_LIVE_SMOKE');
  test(
    'NEXT public contract: recommendations, five feeds, search, author and forum',
    () async {
      final fixture = _PublicFixture();
      addTearDown(fixture.dispose);
      final resources = NextResourceRepository(fixture.client);
      final posts = await resources.recommendations(1, seed: 20261105);
      expect(posts.items, isNotEmpty);
      for (var category = 0; category < 5; category++) {
        final typed = await resources.page(1, category: category);
        expect(
          typed.items.every((item) => item.kind.index == category),
          isTrue,
        );
      }
      final search = await resources.page(1, category: 0, query: 'a');
      expect(search.items.every((item) => item.kind.index == 0), isTrue);
      final profileRepo = NextProfileRepository(fixture.client);
      final profile = await profileRepo.get(posts.items.first.authorId);
      expect(profile.name, isNotEmpty);
      await profileRepo.searchUsers(1, 'a');

      await resources.latestFeed(1);

      final community = NextCommunityRepository(fixture.client);
      final boards = await community.boards();
      expect(boards, isNotEmpty);
      await community.page(1, boardSlug: boards.first.slug);
      await community.searchTopics(1, 'a');

      final userCenter = NextUserCenterRepository(fixture.client);
      final docCategories = await userCenter.documentCategories();
      expect(docCategories, isNotEmpty);
      final docs = await userCenter.documents(1);
      if (docs.items.isNotEmpty) {
        final docDetail = await userCenter.documentDetail(
          docs.items.first.slug,
        );
        expect(docDetail.title, isNotEmpty);
      }
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'NEXT public media: session-bound cover and avatar delivery',
    () async {
      final fixture = _PublicFixture();
      addTearDown(fixture.dispose);
      final posts = await NextResourceRepository(
        fixture.client,
      ).recommendations(1, seed: 20261105);
      final first = posts.items.first;
      expect(
        (await fixture.media.imageBytes(first.cover)).length,
        greaterThan(0),
      );
      if (first.avatar.isNotEmpty) {
        expect(
          (await fixture.media.imageBytes(first.avatar)).length,
          greaterThan(0),
        );
      }
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
