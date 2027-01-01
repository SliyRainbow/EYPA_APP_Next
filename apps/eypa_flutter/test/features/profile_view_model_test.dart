import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import '../support/account_fixture.dart';

const _ownProfile = UserProfile(1, 'first', '', '', '自己的简介');
const _otherProfile = UserProfile(2, 'second', '', '', '他人简介');
const _restrictedProfile = UserProfile(
  2,
  'restricted',
  '',
  '',
  '',
  standing: 'BANNED',
);

final _sampleWork = Resource(
  id: 101,
  title: '公开作品',
  cover: '',
  author: 'second',
  authorId: 2,
  avatar: '',
  kind: ResourceKind.video,
);

const _sampleTopic = CommunityPost(
  id: 201,
  title: '公开帖子',
  author: 'second',
  authorId: 2,
  avatar: '',
  body: '帖子正文',
  plate: '交流讨论',
  date: '2026-12-28 12:00',
  replies: 2,
  views: 15,
);

final _growth = UserGrowthSummary(
  currentLevel: 4,
  currentExp: 120,
  nextLevelExp: 200,
  expToNextLevel: 80,
  calendar: SignInCalendar(
    year: 2026,
    month: 12,
    daysInMonth: 31,
    todayDay: 28,
    signedToday: true,
    continueDays: 5,
    nextRewardPoints: 10,
    nextRewardExp: 20,
  ),
);

class GatedProfileRepo extends DemoProfileRepository {
  final myProfileGates = <Completer<UserProfile>>[];
  final getGates = <Completer<UserProfile>>[];
  final isBlockedGates = <Completer<bool>>[];

  @override
  Future<UserProfile> getMyProfile() {
    final gate = Completer<UserProfile>();
    myProfileGates.add(gate);
    return gate.future;
  }

  @override
  Future<UserProfile> get(int id) {
    final gate = Completer<UserProfile>();
    getGates.add(gate);
    return gate.future;
  }

  @override
  Future<bool> isBlocked(int targetUserId) {
    final gate = Completer<bool>();
    isBlockedGates.add(gate);
    return gate.future;
  }
}

class GatedUserCenterRepo extends DemoUserCenterRepository {
  final growthGates = <Completer<UserGrowthSummary>>[];

  @override
  Future<UserGrowthSummary> growthSummary() {
    final gate = Completer<UserGrowthSummary>();
    growthGates.add(gate);
    return gate.future;
  }

  @override
  Future<SignInReward> signIn() async => const SignInReward(
    signInDate: '2026-12-28',
    cycleDay: 5,
    rewardPoints: 30,
    rewardExp: 15,
    continueDays: 5,
  );
}

class DelayedProfileRepo extends DemoProfileRepository {
  DelayedProfileRepo(this.delay);

  final Duration delay;

  @override
  Future<UserProfile> getMyProfile() async {
    await Future<void>.delayed(delay);
    return _ownProfile;
  }

  @override
  Future<UserProfile> get(int id) async {
    await Future<void>.delayed(delay);
    return _otherProfile;
  }

  @override
  Future<bool> isBlocked(int targetUserId) async {
    await Future<void>.delayed(delay);
    return true;
  }
}

class DelayedUserCenterRepo extends DemoUserCenterRepository {
  DelayedUserCenterRepo(this.delay);

  final Duration delay;

  @override
  Future<UserGrowthSummary> growthSummary() async {
    await Future<void>.delayed(delay);
    return _growth;
  }
}

class GatedResourceRepo extends DemoResourceRepository {
  final authorPostsGates = <Completer<PageSlice<Resource>>>[];
  final authorPostsPages = <int>[];

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) {
    authorPostsPages.add(page);
    final gate = Completer<PageSlice<Resource>>();
    authorPostsGates.add(gate);
    return gate.future;
  }
}

class DelayedResourceRepo extends DemoResourceRepository {
  DelayedResourceRepo(this.delay);

  final Duration delay;
  int authorPostsCalls = 0;

  @override
  Future<PageSlice<Resource>> authorPosts(
    int authorId,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    authorPostsCalls++;
    await Future<void>.delayed(delay);
    return PageSlice<Resource>([_sampleWork], false);
  }
}

class GatedCommunityRepo extends DemoCommunityRepository {
  final userTopicsGates = <Completer<PageSlice<CommunityPost>>>[];

  @override
  Future<PageSlice<CommunityPost>> userTopics(int userId, int page) {
    final gate = Completer<PageSlice<CommunityPost>>();
    userTopicsGates.add(gate);
    return gate.future;
  }
}

void main() {
  test(
    'own profile starts growthSummary before getMyProfile completes',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final profiles = GatedProfileRepo();
      final userCenter = GatedUserCenterRepo();
      final model = ProfileViewModel(profiles, session, userCenter: userCenter);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      expect(profiles.myProfileGates, hasLength(1));
      expect(userCenter.growthGates, hasLength(1));

      userCenter.growthGates.single.complete(_growth);
      await Future<void>.delayed(Duration.zero);
      expect(model.growth?.currentLevel, 4);

      profiles.myProfileGates.single.complete(_ownProfile);
      await loadFuture;

      expect(model.loading, isFalse);
      expect(model.error, isNull);
      expect(model.profile?.name, 'first');
      expect(model.growth?.currentLevel, 4);
    },
  );

  test(
    'logged-in other user profile starts isBlocked before get completes',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final profiles = GatedProfileRepo();
      final model = ProfileViewModel(profiles, session, userId: 2);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      expect(profiles.getGates, hasLength(1));
      expect(profiles.isBlockedGates, hasLength(1));

      profiles.isBlockedGates.single.complete(true);
      await Future<void>.delayed(Duration.zero);
      expect(model.blocked, isTrue);

      profiles.getGates.single.complete(_otherProfile);
      await loadFuture;

      expect(model.loading, isFalse);
      expect(model.error, isNull);
      expect(model.profile?.id, 2);
      expect(model.blocked, isTrue);
    },
  );

  test(
    'secondary errors stay isolated and identity change discards stale responses',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final profiles = GatedProfileRepo();
      final userCenter = GatedUserCenterRepo();
      final model = ProfileViewModel(profiles, session, userCenter: userCenter);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();
      userCenter.growthGates.single.completeError(Exception('growth down'));
      profiles.myProfileGates.single.complete(_ownProfile);
      await loadFuture;
      await Future<void>.delayed(Duration.zero);

      expect(model.error, isNull);
      expect(model.profile?.id, 1);
      expect(model.growth, isNull);

      // Start another load, then switch identity before responses return.
      final superseded = model.load();
      final staleProfile = profiles.myProfileGates.last;
      final staleGrowth = userCenter.growthGates.last;

      await session.login('second', 'password');
      staleGrowth.complete(_growth);
      staleProfile.complete(_ownProfile);
      await superseded;
      await Future<void>.delayed(Duration.zero);

      expect(model.profile, isNull);
      expect(model.growth, isNull);
    },
  );

  test(
    'parallelized own profile and growthSummary complete in roughly one RTT',
    () async {
      const rtt = Duration(milliseconds: 120);
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final model = ProfileViewModel(
        DelayedProfileRepo(rtt),
        session,
        userCenter: DelayedUserCenterRepo(rtt),
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final ready = Completer<void>();
      void checkReady() {
        if (!ready.isCompleted && !model.loading && model.growth != null) {
          ready.complete();
        }
      }

      model.addListener(checkReady);
      final watch = Stopwatch()..start();
      await model.load();
      checkReady();
      await ready.future;
      watch.stop();
      model.removeListener(checkReady);

      expect(model.profile?.id, 1);
      expect(model.growth?.currentLevel, 4);
      expect(watch.elapsedMilliseconds, lessThan(210));
    },
  );

  test(
    'parallelized other profile and isBlocked complete in roughly one RTT',
    () async {
      const rtt = Duration(milliseconds: 120);
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final model = ProfileViewModel(
        DelayedProfileRepo(rtt),
        session,
        userId: 2,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final ready = Completer<void>();
      void checkReady() {
        if (!ready.isCompleted && !model.loading && model.blocked) {
          ready.complete();
        }
      }

      model.addListener(checkReady);
      final watch = Stopwatch()..start();
      await model.load();
      checkReady();
      await ready.future;
      watch.stop();
      model.removeListener(checkReady);

      expect(model.profile?.id, 2);
      expect(model.blocked, isTrue);
      expect(watch.elapsedMilliseconds, lessThan(210));
    },
  );

  test(
    'signIn starts growthSummary and getMyProfile concurrently and keeps signingIn until both complete',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final profiles = GatedProfileRepo();
      final userCenter = GatedUserCenterRepo();
      final model = ProfileViewModel(profiles, session, userCenter: userCenter);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();
      profiles.myProfileGates.single.complete(_ownProfile);
      userCenter.growthGates.single.complete(_growth);
      await loadFuture;

      final signInFuture = model.signIn();
      await Future<void>.delayed(Duration.zero);

      expect(userCenter.growthGates, hasLength(2));
      expect(profiles.myProfileGates, hasLength(2));
      expect(model.signingIn, isTrue);

      const updatedProfile = UserProfile(
        1,
        'first',
        '',
        '',
        '自己的简介',
        points: '150',
      );
      profiles.myProfileGates.last.complete(updatedProfile);
      await Future<void>.delayed(Duration.zero);
      expect(model.signingIn, isTrue);
      expect(model.profile?.points, '150');
      expect(session.profile?.points, '150');

      userCenter.growthGates.last.complete(_growth);
      final reward = await signInFuture;

      expect(reward?.rewardPoints, 30);
      expect(model.signingIn, isFalse);
      expect(model.actionError, isNull);
    },
  );

  test(
    'signIn isolates profile refresh failure and discards stale responses on identity change',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final profiles = GatedProfileRepo();
      final userCenter = GatedUserCenterRepo();
      final model = ProfileViewModel(profiles, session, userCenter: userCenter);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();
      profiles.myProfileGates.single.complete(_ownProfile);
      userCenter.growthGates.single.complete(_growth);
      await loadFuture;

      // Profile failure (primary + fallback) must not mask growth refresh or reward.
      final failedProfileSignIn = model.signIn();
      await Future<void>.delayed(Duration.zero);

      expect(userCenter.growthGates, hasLength(2));
      expect(profiles.myProfileGates, hasLength(2));
      profiles.myProfileGates.last.completeError(Exception('profile down'));
      await Future<void>.delayed(Duration.zero);
      profiles.getGates.single.completeError(Exception('fallback down'));
      userCenter.growthGates.last.complete(
        UserGrowthSummary(
          currentLevel: 5,
          currentExp: 135,
          nextLevelExp: 200,
          expToNextLevel: 65,
          calendar: _growth.calendar,
        ),
      );
      final reward = await failedProfileSignIn;

      expect(reward?.rewardPoints, 30);
      expect(model.actionError, isNull);
      expect(model.growth?.currentLevel, 5);
      expect(model.signingIn, isFalse);

      // Identity change while both refreshes are in flight discards stale responses.
      final staleSignIn = model.signIn();
      await Future<void>.delayed(Duration.zero);
      final staleGrowth = userCenter.growthGates.last;
      final staleProfile = profiles.myProfileGates.last;

      await session.login('second', 'password');
      staleGrowth.complete(_growth);
      staleProfile.complete(
        const UserProfile(1, 'stale', '', '', '', points: '999'),
      );
      await staleSignIn;
      await Future<void>.delayed(Duration.zero);

      expect(model.profile, isNull);
      expect(model.growth, isNull);
    },
  );

  test(
    'public profile starts authorPosts before repository.get completes without duplicate page-1 requests',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final profiles = GatedProfileRepo();
      final resources = GatedResourceRepo();
      final model = ProfileViewModel(
        profiles,
        session,
        userId: 2,
        resources: resources,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      expect(profiles.getGates, hasLength(1));
      expect(resources.authorPostsGates, hasLength(1));
      expect(resources.authorPostsPages, [1]);
      expect(model.showPublicTabs, isFalse);

      // Prefetched tab finishes before profile metadata returns.
      resources.authorPostsGates.single.complete(
        PageSlice<Resource>([_sampleWork], false),
      );
      await Future<void>.delayed(Duration.zero);
      expect(model.works.items.map((e) => e.id).toList(), [101]);

      // Completing repository.get enables public tabs without firing a second page-1 request.
      profiles.getGates.single.complete(_otherProfile);
      await loadFuture;
      await Future<void>.delayed(Duration.zero);

      expect(model.showPublicTabs, isTrue);
      expect(resources.authorPostsGates, hasLength(1));
      expect(model.works.items.map((e) => e.id).toList(), [101]);
    },
  );

  test(
    'restricted public profile clears already-resolved and in-flight prefetched tab state',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final profiles = GatedProfileRepo();
      final resources = GatedResourceRepo();
      final model = ProfileViewModel(
        profiles,
        session,
        userId: 2,
        resources: resources,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      // Case 1: prefetched works resolve before restricted profile returns.
      final firstLoad = model.load();
      expect(resources.authorPostsGates, hasLength(1));
      resources.authorPostsGates.single.complete(
        PageSlice<Resource>([_sampleWork], false),
      );
      await Future<void>.delayed(Duration.zero);
      expect(model.works.items, hasLength(1));

      profiles.getGates.single.complete(_restrictedProfile);
      await firstLoad;

      expect(model.isRestrictedProfile, isTrue);
      expect(model.showPublicTabs, isFalse);
      expect(model.works.items, isEmpty);
      expect(model.works.started, isFalse);

      // Case 2: restricted profile returns while prefetched works are still in flight.
      final secondLoad = model.load();
      expect(resources.authorPostsGates, hasLength(2));
      profiles.getGates.last.complete(_restrictedProfile);
      await secondLoad;

      resources.authorPostsGates.last.complete(
        PageSlice<Resource>([_sampleWork], false),
      );
      await Future<void>.delayed(Duration.zero);

      expect(model.works.items, isEmpty);
      expect(model.works.started, isFalse);
    },
  );

  test(
    'failed public profile load clears already-resolved and in-flight prefetched tab state',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final profiles = GatedProfileRepo();
      final resources = GatedResourceRepo();
      final model = ProfileViewModel(
        profiles,
        session,
        userId: 2,
        resources: resources,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      // Case 1: prefetched works resolve before profile load throws.
      final firstLoad = model.load();
      resources.authorPostsGates.single.complete(
        PageSlice<Resource>([_sampleWork], false),
      );
      await Future<void>.delayed(Duration.zero);
      expect(model.works.items, hasLength(1));

      profiles.getGates.single.completeError(Exception('profile unavailable'));
      await firstLoad;

      expect(model.error, isNotNull);
      expect(model.works.items, isEmpty);
      expect(model.works.started, isFalse);

      // Case 2: profile load throws while prefetched works are still in flight.
      final secondLoad = model.load();
      expect(resources.authorPostsGates, hasLength(2));
      profiles.getGates.last.completeError(Exception('still down'));
      await secondLoad;

      resources.authorPostsGates.last.complete(
        PageSlice<Resource>([_sampleWork], false),
      );
      await Future<void>.delayed(Duration.zero);

      expect(model.error, isNotNull);
      expect(model.works.items, isEmpty);
      expect(model.works.started, isFalse);
    },
  );

  test(
    'reloading or switching tabs while prefetch is in flight respects revision guards and avoids duplicate page-1 requests',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final profiles = GatedProfileRepo();
      final resources = GatedResourceRepo();
      final community = GatedCommunityRepo();
      final model = ProfileViewModel(
        profiles,
        session,
        userId: 2,
        resources: resources,
        community: community,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final firstLoad = model.load();
      expect(profiles.getGates, hasLength(1));
      expect(resources.authorPostsGates, hasLength(1));

      // Trigger a second load (refresh) while initial prefetch is still in flight.
      final secondLoad = model.load();
      expect(profiles.getGates, hasLength(2));
      expect(resources.authorPostsGates, hasLength(1));

      // Switch active tab before repository.get finishes.
      model.selectTab(PublicProfileTab.posts);
      expect(community.userTopicsGates, isEmpty);

      // Stale first load resolving as restricted must be ignored by revision guard.
      profiles.getGates.first.complete(_restrictedProfile);
      await firstLoad;
      expect(model.profile, isNull);
      expect(model.works.started, isTrue);

      // Active second load resolves -> ensures newly selected Posts tab loads.
      profiles.getGates.last.complete(_otherProfile);
      await secondLoad;
      await Future<void>.delayed(Duration.zero);

      expect(model.showPublicTabs, isTrue);
      expect(resources.authorPostsGates, hasLength(1));
      expect(community.userTopicsGates, hasLength(1));

      resources.authorPostsGates.single.complete(
        PageSlice<Resource>([_sampleWork], false),
      );
      community.userTopicsGates.single.complete(
        PageSlice<CommunityPost>(const [_sampleTopic], false),
      );
      await Future<void>.delayed(Duration.zero);

      expect(model.works.items.map((e) => e.id).toList(), [101]);
      expect(model.forumTopics.items.map((e) => e.id).toList(), [201]);
    },
  );

  test(
    'parallelized public profile and active works tab complete in roughly one RTT',
    () async {
      const rtt = Duration(milliseconds: 120);
      final session = Session(AccountFixture(), MemoryTokenStore());
      final resources = DelayedResourceRepo(rtt);
      final model = ProfileViewModel(
        DelayedProfileRepo(rtt),
        session,
        userId: 2,
        resources: resources,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final ready = Completer<void>();
      void checkReady() {
        if (!ready.isCompleted &&
            !model.loading &&
            model.showPublicTabs &&
            model.works.items.isNotEmpty) {
          ready.complete();
        }
      }

      model.addListener(checkReady);
      model.works.addListener(checkReady);
      final watch = Stopwatch()..start();
      await model.load();
      checkReady();
      await ready.future;
      watch.stop();
      model.removeListener(checkReady);
      model.works.removeListener(checkReady);

      expect(model.profile?.id, 2);
      expect(model.works.items.map((e) => e.id).toList(), [101]);
      expect(resources.authorPostsCalls, 1);
      expect(watch.elapsedMilliseconds, lessThan(210));
    },
  );
}
