import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _TrackingProfileRepository extends DemoProfileRepository {
  _TrackingProfileRepository({this.initialBlocked = false, this.errorOnSet});

  bool initialBlocked;
  Object? errorOnSet;
  final List<int> isBlockedCalls = [];
  final List<(int, bool)> setBlockedCalls = [];

  @override
  Future<bool> isBlocked(int targetUserId) async {
    isBlockedCalls.add(targetUserId);
    return initialBlocked;
  }

  @override
  Future<void> setBlocked(int targetUserId, bool blocked) async {
    setBlockedCalls.add((targetUserId, blocked));
    if (errorOnSet != null) throw errorOnSet!;
    initialBlocked = blocked;
  }
}

Future<void> _pumpChat(
  WidgetTester tester, {
  required _TrackingProfileRepository profiles,
  int peerId = 2,
  bool loggedIn = true,
  bool demo = false,
  bool passProfilesToScreen = true,
}) async {
  final deps = testDependencies(
    messages: PreviewMessages(),
    profiles: profiles,
  );
  if (loggedIn) {
    await deps.session.login('first', 'fixture');
  }
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    deps.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: ChatScreen(
        model: ChatViewModel(
          deps.messages,
          peerId,
          deps.session,
          profiles: profiles,
        ),
        title: '星野',
        images: deps.images,
        profiles: passProfilesToScreen ? profiles : null,
        demo: demo,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('loads initial blocked state and displays blocked banner', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(initialBlocked: true);
    await _pumpChat(tester, profiles: profiles);

    expect(profiles.isBlockedCalls, [2]);
    expect(find.byKey(const ValueKey('chat-more-actions')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsOneWidget);
    expect(find.text('已拉黑该用户，无法互相发送私信'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    expect(find.text('解除拉黑'), findsNWidgets(2));
  });

  testWidgets('confirming block updates state and canceling leaves unblocked', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(initialBlocked: false);
    await _pumpChat(tester, profiles: profiles);

    expect(profiles.isBlockedCalls, [2]);
    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拉黑用户'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('私信、关注、评论或提及'), findsOneWidget);
    expect(find.textContaining('自动解除互相关注关系'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(profiles.setBlockedCalls, isEmpty);
    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拉黑用户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认拉黑'));
    await tester.pumpAndSettle();

    expect(profiles.setBlockedCalls, [(2, true)]);
    expect(find.text('已拉黑该用户'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsOneWidget);
  });

  testWidgets('unblocking from banner and menu clears blocked state', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(initialBlocked: true);
    await _pumpChat(tester, profiles: profiles, passProfilesToScreen: false);

    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('chat-blocked-banner')),
        matching: find.text('解除拉黑'),
      ),
    );
    await tester.pumpAndSettle();

    expect(profiles.setBlockedCalls, [(2, false)]);
    expect(find.text('已解除拉黑该用户'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    expect(find.text('拉黑用户'), findsOneWidget);
  });

  testWidgets('failed setBlocked keeps previous state and shows error', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(
      initialBlocked: false,
      errorOnSet: const ApiException('服务器繁忙'),
    );
    await _pumpChat(tester, profiles: profiles);

    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拉黑用户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认拉黑'));
    await tester.pumpAndSettle();

    expect(profiles.setBlockedCalls, [(2, true)]);
    expect(find.text('服务器繁忙'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-blocked-banner')), findsNothing);
  });

  testWidgets('demo mode guards block action without calling repository', (
    tester,
  ) async {
    final profiles = _TrackingProfileRepository(initialBlocked: false);
    await _pumpChat(tester, profiles: profiles, demo: true);

    expect(profiles.isBlockedCalls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拉黑用户'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(profiles.setBlockedCalls, isEmpty);
    expect(find.text('离线演示不执行账号操作'), findsOneWidget);
  });

  testWidgets('hides block menu for self-chat and logged-out states', (
    tester,
  ) async {
    final selfProfiles = _TrackingProfileRepository(initialBlocked: false);
    await _pumpChat(tester, profiles: selfProfiles, peerId: 1, loggedIn: true);

    expect(selfProfiles.isBlockedCalls, isEmpty);
    expect(find.byKey(const ValueKey('chat-more-actions')), findsNothing);

    final loggedOutProfiles = _TrackingProfileRepository(initialBlocked: false);
    await _pumpChat(
      tester,
      profiles: loggedOutProfiles,
      peerId: 2,
      loggedIn: false,
    );

    expect(loggedOutProfiles.isBlockedCalls, isEmpty);
    expect(find.byKey(const ValueKey('chat-more-actions')), findsNothing);
  });
}
