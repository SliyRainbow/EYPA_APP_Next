import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/auth/session_generation_listener_mixin.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/account_fixture.dart';

class _ObservableSession extends Session {
  _ObservableSession(super.accounts, super.store);

  bool get hasAnyListeners => hasListeners;

  void notifySameGeneration() => notifyListeners();
}

class _MixinProbe extends StatefulWidget {
  const _MixinProbe({super.key, required this.session, required this.events});

  final Session session;
  final List<String> events;

  @override
  State<_MixinProbe> createState() => _MixinProbeState();
}

class _MixinProbeState extends State<_MixinProbe>
    with SessionGenerationListenerMixin {
  @override
  Session get watchedSession => widget.session;

  @override
  void onSessionGenerationChanged() {
    widget.events.add('generation:$sessionGeneration');
    setState(() {});
  }

  @override
  void onSessionUpdated() {
    widget.events.add('updated:$sessionGeneration');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      'gen:$sessionGeneration|points:${widget.session.profile?.points ?? ''}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _TickerProbe extends StatefulWidget {
  const _TickerProbe({required this.session, required this.events});

  final Session session;
  final List<String> events;

  @override
  State<_TickerProbe> createState() => _TickerProbeState();
}

class _TickerProbeState extends State<_TickerProbe>
    with SingleTickerProviderStateMixin, SessionGenerationListenerMixin {
  late final AnimationController _controller;

  @override
  Session get watchedSession => widget.session;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void onSessionGenerationChanged() {
    widget.events.add('ticker-generation:$sessionGeneration');
  }

  @override
  Widget build(BuildContext context) {
    return Text('value:${_controller.value}', textDirection: TextDirection.ltr);
  }
}

void main() {
  testWidgets('captures initial session generation on mount', (tester) async {
    final session = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(session.dispose);
    await session.login('first');
    expect(session.generation, 1);

    final events = <String>[];
    final key = GlobalKey<_MixinProbeState>();
    await tester.pumpWidget(
      _MixinProbe(key: key, session: session, events: events),
    );

    expect(key.currentState!.sessionGeneration, 1);
    expect(events, isEmpty);
    expect(session.hasAnyListeners, isTrue);
  });

  testWidgets('dispatches onSessionGenerationChanged on generation change', (
    tester,
  ) async {
    final session = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(session.dispose);

    final events = <String>[];
    final key = GlobalKey<_MixinProbeState>();
    await tester.pumpWidget(
      _MixinProbe(key: key, session: session, events: events),
    );
    expect(key.currentState!.sessionGeneration, 0);

    await session.login('first');
    await tester.pump();
    expect(key.currentState!.sessionGeneration, 1);
    expect(events, ['generation:1']);

    await session.login('second');
    await tester.pump();
    expect(key.currentState!.sessionGeneration, 2);
    expect(events, ['generation:1', 'generation:2']);

    await session.logout();
    await tester.pump();
    expect(key.currentState!.sessionGeneration, 3);
    expect(events, ['generation:1', 'generation:2', 'generation:3']);
  });

  testWidgets('dispatches onSessionUpdated on same-generation profile sync', (
    tester,
  ) async {
    final session = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(session.dispose);
    await session.login('first');

    final events = <String>[];
    final key = GlobalKey<_MixinProbeState>();
    await tester.pumpWidget(
      _MixinProbe(key: key, session: session, events: events),
    );

    final current = session.profile!;
    session.syncProfile(
      UserProfile(
        current.id,
        current.name,
        current.avatar,
        '',
        '',
        points: '250',
      ),
    );
    await tester.pump();

    expect(key.currentState!.sessionGeneration, 1);
    expect(events, ['updated:1']);
    expect(find.text('gen:1|points:250'), findsOneWidget);
  });

  testWidgets('removes listener on dispose and ignores subsequent events', (
    tester,
  ) async {
    final session = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(session.dispose);

    final events = <String>[];
    await tester.pumpWidget(_MixinProbe(session: session, events: events));
    expect(session.hasAnyListeners, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(session.hasAnyListeners, isFalse);

    await session.login('first');
    session.notifySameGeneration();
    await tester.pump();
    expect(events, isEmpty);
  });

  testWidgets('guards notifications when state becomes unmounted', (
    tester,
  ) async {
    final session = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(session.dispose);

    final events = <String>[];
    final key = GlobalKey<_MixinProbeState>();
    var showProbe = true;
    late StateSetter setHostState;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          setHostState = setState;
          return showProbe
              ? _MixinProbe(key: key, session: session, events: events)
              : const SizedBox.shrink();
        },
      ),
    );

    // Unmount the probe and trigger notifications immediately after.
    setHostState(() => showProbe = false);
    await tester.pump();
    expect(key.currentState, isNull);

    await session.login('first');
    session.notifySameGeneration();
    await tester.pump();
    expect(events, isEmpty);
  });

  testWidgets('switches listeners when watchedSession changes', (tester) async {
    final first = _ObservableSession(AccountFixture(), MemoryTokenStore());
    final second = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await second.login('second');

    final events = <String>[];
    final key = GlobalKey<_MixinProbeState>();
    await tester.pumpWidget(
      _MixinProbe(key: key, session: first, events: events),
    );
    expect(first.hasAnyListeners, isTrue);
    expect(second.hasAnyListeners, isFalse);
    expect(key.currentState!.sessionGeneration, 0);

    await tester.pumpWidget(
      _MixinProbe(key: key, session: second, events: events),
    );
    expect(first.hasAnyListeners, isFalse);
    expect(second.hasAnyListeners, isTrue);
    expect(key.currentState!.sessionGeneration, 1);

    await first.login('first');
    await tester.pump();
    expect(events, isEmpty);

    await second.logout();
    await tester.pump();
    expect(events, ['generation:2']);
  });

  testWidgets('composes cleanly with SingleTickerProviderStateMixin', (
    tester,
  ) async {
    final session = _ObservableSession(AccountFixture(), MemoryTokenStore());
    addTearDown(session.dispose);

    final events = <String>[];
    await tester.pumpWidget(_TickerProbe(session: session, events: events));

    await session.login('first');
    await tester.pump();
    expect(events, ['ticker-generation:1']);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(session.hasAnyListeners, isFalse);
  });
}
