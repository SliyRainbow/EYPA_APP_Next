import 'dart:async';

import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/profile/profile_screen.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _TrackingProfileRepository extends DemoProfileRepository {
  _TrackingProfileRepository({
    this.initialBlocked = false,
    this.initialFollowing = false,
    this.profileCompleter,
    this.isBlockedCompleter,
  });

  bool initialBlocked;
  final bool initialFollowing;
  final Completer<UserProfile>? profileCompleter;
  final Completer<bool>? isBlockedCompleter;
  final List<int> isBlockedCalls = [];
  final List<(int, bool)> setBlockedCalls = [];

  @override
  Future<UserProfile> get(int id) async {
    if (profileCompleter != null) {
      return profileCompleter!.future;
    }
    return UserProfile(id, '星野', '', '', '简介', isFollowing: initialFollowing);
  }

  @override
  Future<bool> isBlocked(int targetUserId) async {
    isBlockedCalls.add(targetUserId);
    if (isBlockedCompleter != null) {
      return isBlockedCompleter!.future;
    }
    return initialBlocked;
  }

  @override
  Future<void> setBlocked(int targetUserId, bool blocked) async {
    setBlockedCalls.add((targetUserId, blocked));
    initialBlocked = blocked;
  }
}

Future<AppDependencies> _pumpProfile(
  WidgetTester tester, {
  required _TrackingProfileRepository profiles,
  int userId = 3,
  bool loggedIn = true,
  bool settle = true,
}) async {
  final deps = testDependencies(profiles: profiles);
  if (loggedIn) {
    await deps.session.login('first', 'fixture');
  }
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    deps.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: ProfileScreen(
        model: ProfileViewModel(profiles, deps.session, userId: userId),
        images: deps.images,
        onLogin: () {},
        onPosts: (_, _) {},
        onRelation: (_, _) {},
        onChat: (_, _, _) {},
        onSettings: () {},
        onCollections: () {},
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return deps;
}

void main() {
  testWidgets('confirming block updates state and canceling leaves unblocked', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(
      initialBlocked: false,
      initialFollowing: true,
    );
    await _pumpProfile(tester, profiles: profiles);

    expect(profiles.isBlockedCalls, [3]);
    expect(find.byTooltip('拉黑用户'), findsOneWidget);
    expect(find.text('已关注'), findsOneWidget);

    await tester.tap(find.byTooltip('拉黑用户'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('拉黑 星野 后'), findsOneWidget);
    expect(find.textContaining('私信、关注、评论或提及'), findsOneWidget);
    expect(find.textContaining('自动解除互相关注关系'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(profiles.setBlockedCalls, isEmpty);
    expect(find.byTooltip('拉黑用户'), findsOneWidget);
    expect(find.text('已关注'), findsOneWidget);

    await tester.tap(find.byTooltip('拉黑用户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认拉黑'));
    await tester.pumpAndSettle();

    expect(profiles.setBlockedCalls, [(3, true)]);
    expect(find.text('已拉黑该用户'), findsOneWidget);
    expect(find.byTooltip('解除拉黑'), findsOneWidget);
    expect(find.text('关注'), findsOneWidget);
  });

  testWidgets('unblocking executes directly without confirmation dialog', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(initialBlocked: true);
    await _pumpProfile(tester, profiles: profiles);

    expect(find.byTooltip('解除拉黑'), findsOneWidget);

    await tester.tap(find.byTooltip('解除拉黑'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(profiles.setBlockedCalls, [(3, false)]);
    expect(find.text('已解除拉黑该用户'), findsOneWidget);
    expect(find.byTooltip('拉黑用户'), findsOneWidget);
  });

  testWidgets('session change while confirmation dialog is open aborts block', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(initialBlocked: false);
    final deps = await _pumpProfile(tester, profiles: profiles);

    await tester.tap(find.byTooltip('拉黑用户'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await deps.session.login('second', 'fixture');
    await tester.pumpAndSettle();

    await tester.tap(find.text('确认拉黑'));
    await tester.pumpAndSettle();

    expect(profiles.setBlockedCalls, isEmpty);
    expect(find.text('已拉黑该用户'), findsNothing);
  });

  testWidgets(
    'block status changing while dialog is open aborts instead of unblocking',
    (tester) async {
      final isBlockedCompleter = Completer<bool>();
      final profiles = _TrackingProfileRepository(
        initialBlocked: false,
        isBlockedCompleter: isBlockedCompleter,
      );
      await _pumpProfile(tester, profiles: profiles, settle: false);
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byTooltip('拉黑用户'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      isBlockedCompleter.complete(true);
      await tester.pumpAndSettle();

      await tester.tap(find.text('确认拉黑'));
      await tester.pumpAndSettle();

      expect(profiles.setBlockedCalls, isEmpty);
      expect(find.byTooltip('解除拉黑'), findsOneWidget);
    },
  );

  testWidgets('falls back to 该用户 when profile has not loaded yet', (
    tester,
  ) async {
    final profileCompleter = Completer<UserProfile>();
    final profiles = _TrackingProfileRepository(
      initialBlocked: false,
      profileCompleter: profileCompleter,
    );
    await _pumpProfile(tester, profiles: profiles, settle: false);

    await tester.tap(find.byTooltip('拉黑用户'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('拉黑 该用户 后'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    profileCompleter.complete(const UserProfile(3, '星野', '', '', '简介'));
    await tester.pumpAndSettle();
  });
}
