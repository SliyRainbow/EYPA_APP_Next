import 'dart:async';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/commerce/online_payment_support.dart';
import 'package:eypa/features/commerce/payment_channel_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _StubCommerceRepository extends DemoCommerceRepository {
  _StubCommerceRepository({
    this.channels = const [
      OnlinePaymentChannel.alipay,
      OnlinePaymentChannel.wechat,
    ],
    this.error,
  });

  List<OnlinePaymentChannel> channels;
  Object? error;

  @override
  Future<List<OnlinePaymentChannel>> paymentChannels() async {
    if (error != null) throw error!;
    return channels;
  }
}

class _StubProfileRepository extends DemoProfileRepository {
  _StubProfileRepository({this.profile, this.error, this.completer});

  UserProfile? profile;
  Object? error;
  Completer<UserProfile>? completer;

  @override
  Future<UserProfile> getMyProfile() async {
    if (completer != null) return completer!.future;
    if (error != null) throw error!;
    return profile ??
        const UserProfile(
          1,
          'tester',
          '',
          '',
          '',
          points: '250',
          balance: '88.50',
        );
  }
}

void main() {
  group('OnlinePaymentReturnObserver', () {
    testWidgets(
      'forwards resumed lifecycle events and payment callbacks, then cleans up on dispose',
      (tester) async {
        final oauth = FakeOAuthLauncher();
        addTearDown(oauth.dispose);

        var resumeCount = 0;
        final callbacks = <Uri>[];
        final observer = OnlinePaymentReturnObserver(
          oauth: oauth,
          onResume: () => resumeCount++,
          onCallback: callbacks.add,
        );

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        expect(resumeCount, 0);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        expect(resumeCount, 1);

        final firstUri = Uri.parse('eypa://payment/return?orderId=42');
        oauth.emitPaymentCallback(firstUri);
        await tester.pump();
        expect(callbacks, [firstUri]);

        observer.dispose();
        observer.dispose();

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        oauth.emitPaymentCallback(
          Uri.parse('eypa://payment/return?orderId=99'),
        );
        await tester.pump();

        expect(resumeCount, 1);
        expect(callbacks, [firstUri]);
      },
    );

    testWidgets('works safely when oauth is null', (tester) async {
      var resumeCount = 0;
      final observer = OnlinePaymentReturnObserver(
        oauth: null,
        onResume: () => resumeCount++,
        onCallback: (_) {},
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(resumeCount, 1);

      observer.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(resumeCount, 1);
    });
  });

  group('refreshSessionProfile', () {
    test('syncs session and invokes onSynced when valid', () async {
      const updated = UserProfile(
        1,
        'alice',
        '',
        '',
        '',
        points: '320',
        balance: '99.00',
      );
      final profiles = _StubProfileRepository(profile: updated);
      final deps = testDependencies(profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();

      UserProfile? syncedArg;
      final result = await refreshSessionProfile(
        profiles: profiles,
        session: deps.session,
        isValid: () => true,
        onSynced: (profile) => syncedArg = profile,
      );

      expect(result, updated);
      expect(syncedArg, updated);
      expect(deps.session.profile?.balance, '99.00');
      expect(deps.session.profile?.points, '320');
    });

    test('skips syncing when validity predicate becomes false', () async {
      final completer = Completer<UserProfile>();
      final profiles = _StubProfileRepository(completer: completer);
      final deps = testDependencies(profiles: profiles);
      addTearDown(deps.dispose);
      await deps.session.authorize();
      const initial = UserProfile(
        1,
        'initial',
        '',
        '',
        '',
        points: '10',
        balance: '5.00',
      );
      deps.session.syncProfile(initial);

      var valid = true;
      var syncedCalled = false;
      final future = refreshSessionProfile(
        profiles: profiles,
        session: deps.session,
        isValid: () => valid,
        onSynced: (_) => syncedCalled = true,
      );

      valid = false;
      completer.complete(
        const UserProfile(
          1,
          'stale',
          '',
          '',
          '',
          points: '999',
          balance: '999.00',
        ),
      );
      final result = await future;

      expect(result, isNull);
      expect(syncedCalled, isFalse);
      expect(deps.session.profile?.balance, '5.00');
    });

    test('returns null when profiles is null or throws', () async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.authorize();

      expect(
        await refreshSessionProfile(
          profiles: null,
          session: deps.session,
          isValid: () => true,
        ),
        isNull,
      );

      final failingProfiles = _StubProfileRepository(
        error: StateError('network failed'),
      );
      expect(
        await refreshSessionProfile(
          profiles: failingProfiles,
          session: deps.session,
          isValid: () => true,
        ),
        isNull,
      );
    });
  });

  group('loadOnlinePaymentChannels', () {
    test(
      'selects first channel by default and preserves valid selection',
      () async {
        final repo = _StubCommerceRepository(
          channels: const [
            OnlinePaymentChannel.alipay,
            OnlinePaymentChannel.wechat,
          ],
        );

        final initial = await loadOnlinePaymentChannels(repo);
        expect(initial.channels, [
          OnlinePaymentChannel.alipay,
          OnlinePaymentChannel.wechat,
        ]);
        expect(initial.selectedChannel, OnlinePaymentChannel.alipay);

        final preserved = await loadOnlinePaymentChannels(
          repo,
          currentSelection: OnlinePaymentChannel.wechat,
        );
        expect(preserved.selectedChannel, OnlinePaymentChannel.wechat);

        repo.channels = const [OnlinePaymentChannel.alipay];
        final fallback = await loadOnlinePaymentChannels(
          repo,
          currentSelection: OnlinePaymentChannel.wechat,
        );
        expect(fallback.selectedChannel, OnlinePaymentChannel.alipay);

        repo.channels = const [];
        final empty = await loadOnlinePaymentChannels(
          repo,
          currentSelection: OnlinePaymentChannel.alipay,
        );
        expect(empty.channels, isEmpty);
        expect(empty.selectedChannel, isNull);
      },
    );

    test('propagates repository errors to caller', () async {
      final repo = _StubCommerceRepository(error: StateError('boom'));
      await expectLater(loadOnlinePaymentChannels(repo), throwsStateError);
    });
  });

  group('matchesPaymentCallbackPayNo', () {
    test('returns true when payNo query param is missing', () {
      expect(
        matchesPaymentCallbackPayNo(
          Uri.parse('eypa://payment/return'),
          'RCH-100',
        ),
        isTrue,
      );
      expect(
        matchesPaymentCallbackPayNo(
          Uri.parse('eypa://payment/return?status=ok'),
          'RCH-100',
        ),
        isTrue,
      );
    });

    test('returns true when payNo query param matches expectedPayNo', () {
      expect(
        matchesPaymentCallbackPayNo(
          Uri.parse('eypa://payment/return?payNo=RCH-100'),
          'RCH-100',
        ),
        isTrue,
      );
    });

    test(
      'returns false when payNo query param does not match expectedPayNo',
      () {
        expect(
          matchesPaymentCallbackPayNo(
            Uri.parse('eypa://payment/return?payNo=RCH-999'),
            'RCH-100',
          ),
          isFalse,
        );
        expect(
          matchesPaymentCallbackPayNo(
            Uri.parse('eypa://payment/return?payNo='),
            'RCH-100',
          ),
          isFalse,
        );
      },
    );
  });

  group('PaymentChannelSelector', () {
    testWidgets(
      'renders choice chips, reflects selection, and respects enabled state',
      (tester) async {
        final selectedEvents = <OnlinePaymentChannel>[];

        Widget buildSelector({
          required OnlinePaymentChannel selected,
          required bool enabled,
        }) {
          return MaterialApp(
            home: Scaffold(
              body: PaymentChannelSelector(
                channels: const [
                  OnlinePaymentChannel.alipay,
                  OnlinePaymentChannel.wechat,
                ],
                selectedChannel: selected,
                enabled: enabled,
                onSelected: selectedEvents.add,
              ),
            ),
          );
        }

        await tester.pumpWidget(
          buildSelector(selected: OnlinePaymentChannel.alipay, enabled: true),
        );

        final wrap = tester.widget<Wrap>(find.byType(Wrap));
        expect(wrap.spacing, 8);
        expect(wrap.runSpacing, 8);

        final alipayChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '支付宝'),
        );
        final wechatChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '微信支付'),
        );
        expect(alipayChip.selected, isTrue);
        expect(wechatChip.selected, isFalse);

        await tester.tap(find.text('微信支付'));
        await tester.pump();
        expect(selectedEvents, [OnlinePaymentChannel.wechat]);

        await tester.pumpWidget(
          buildSelector(selected: OnlinePaymentChannel.wechat, enabled: false),
        );
        final disabledChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '支付宝'),
        );
        expect(disabledChip.onSelected, isNull);

        await tester.tap(find.text('支付宝'));
        await tester.pump();
        expect(selectedEvents, [OnlinePaymentChannel.wechat]);
      },
    );
  });
}
