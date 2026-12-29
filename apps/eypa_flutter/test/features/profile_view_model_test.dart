import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import '../support/account_fixture.dart';

const _ownProfile = UserProfile(1, 'first', '', '', '自己的简介');
const _otherProfile = UserProfile(2, 'second', '', '', '他人简介');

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
}
