import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:eypa/platform/playback/platform_media_session_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _ControllableStubPlayer extends PlaybackAdapter {
  bool isPlaying = true;
  Duration currentPosition = const Duration(seconds: 12);

  @override
  bool get initialized => true;
  @override
  bool get playing => isPlaying;
  @override
  bool get buffering => false;
  @override
  Duration get position => currentPosition;
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get error => null;

  @override
  Future<void> open(String source) async {
    notifyListeners();
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    isPlaying = !isPlaying;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    currentPosition = position;
    notifyListeners();
  }

  @override
  Widget surface() => const ColoredBox(color: Colors.black);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'PlatformMediaSessionService isolates stacked owners, restores parent on pop, and routes remote commands',
    () async {
      const channel = MethodChannel('test.eypa/media_session');
      final log = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            log.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = PlatformMediaSessionService(channel: channel);
      final ownerA = Object();
      final ownerB = Object();
      final eventsA = <String>[];
      final eventsB = <String>[];

      service.attachOwner(
        ownerA,
        MediaSessionCommandHandler(
          onPlay: () => eventsA.add('play'),
          onPause: () => eventsA.add('pause'),
          onToggle: () => eventsA.add('toggle'),
          onSeek: (d) => eventsA.add('seek:${d.inMilliseconds}'),
        ),
      );
      await service.updateMetadata(
        ownerA,
        const MediaSessionMetadata(
          assetId: '1:1',
          title: 'Track A',
          artist: 'Artist A',
          durationMs: 180000,
        ),
      );
      await service.updatePlaybackState(
        ownerA,
        const MediaSessionPlaybackState(
          playing: false,
          buffering: false,
          positionMs: 5000,
          durationMs: 180000,
        ),
      );

      // Push nested owner B: owner A updates no longer overwrite active B
      service.attachOwner(
        ownerB,
        MediaSessionCommandHandler(
          onPlay: () => eventsB.add('play'),
          onPause: () => eventsB.add('pause'),
          onToggle: () => eventsB.add('toggle'),
          onSeek: (d) => eventsB.add('seek:${d.inMilliseconds}'),
          onNext: () => eventsB.add('next'),
        ),
      );
      await service.updateMetadata(
        ownerB,
        const MediaSessionMetadata(
          assetId: '2:1',
          title: 'Track B',
          artist: 'Artist B',
          canSkipNext: true,
        ),
      );
      await service.updatePlaybackState(
        ownerA,
        const MediaSessionPlaybackState(
          playing: false,
          buffering: false,
          positionMs: 6000,
          durationMs: 180000,
        ),
      );
      expect((log.last.arguments as Map)['title'], 'Track B');

      // Simulate native control center commands -> routed exclusively to B
      Future<void> sendNativeCommand(Object arg) async {
        final data = const StandardMethodCodec().encodeMethodCall(
          MethodCall('onCommand', arg),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(channel.name, data, (_) {});
      }

      await sendNativeCommand('play');
      await sendNativeCommand('seek:42500');
      await sendNativeCommand('next');
      expect(eventsA, isEmpty);
      expect(eventsB, ['play', 'seek:42500', 'next']);

      // Detach B -> restores A's metadata & state
      log.clear();
      service.detachOwner(ownerB);
      await Future<void>.delayed(Duration.zero);
      expect(log.map((c) => c.method), [
        'updateMetadata',
        'updatePlaybackState',
      ]);
      expect((log.first.arguments as Map)['title'], 'Track A');

      // Detach A -> deactivates OS media session
      log.clear();
      service.detachOwner(ownerA);
      await Future<void>.delayed(Duration.zero);
      expect(log.map((c) => c.method), ['deactivate']);
    },
  );

  testWidgets(
    'media playback continues across inactive/background lifecycle transitions and responds to OS media session commands',
    (tester) async {
      const channel = MethodChannel('test.eypa/detail_media_session');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final mediaSession = PlatformMediaSessionService(channel: channel);
      final player = _ControllableStubPlayer();
      final musicSummary = DemoResourceRepository.resources[2];
      final vm = ResourceDetailViewModel(
        deps.resources,
        musicSummary,
        deps.session,
        profiles: deps.profiles,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            mediaSession: mediaSession,
            comments: CommentsViewModel(
              deps.comments,
              musicSummary.id,
              deps.session,
            ),
            images: deps.images,
            player: player,
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (_, _) {},
            onDownload: (_) {},
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(player.playing, isTrue);
      expect(calls.any((c) => c.method == 'updateMetadata'), isTrue);

      // Foreground window focus loss (inactive) and app backgrounding (hidden/paused)
      // must NOT pause active playback!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(player.playing, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(player.playing, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(player.playing, isTrue);

      // OS Control Center pause & seek commands drive the player while running
      Future<void> sendRemote(String cmd) async {
        final encoded = const StandardMethodCodec().encodeMethodCall(
          MethodCall('onCommand', cmd),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(channel.name, encoded, (_) {});
      }

      await sendRemote('pause');
      await tester.pump();
      expect(player.playing, isFalse);

      await sendRemote('play');
      await tester.pump();
      expect(player.playing, isTrue);

      await sendRemote('seek:95000');
      await tester.pump();
      expect(player.position, const Duration(seconds: 95));
    },
  );
}
