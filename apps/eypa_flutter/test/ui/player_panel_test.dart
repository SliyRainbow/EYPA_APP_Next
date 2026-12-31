import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/playback/danmaku_control_pill.dart';
import 'package:eypa/features/playback/danmaku_overlay.dart';
import 'package:eypa/features/playback/episode_picker.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/playback/subtitle_overlay.dart';
import 'package:eypa/features/playback/subtitle_parser.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The test adapter intentionally keeps mutable private playback state while
// exposing the stable constructor names used by the widget tests.
// ignore_for_file: prefer_initializing_formals

class TestPlayer extends PlaybackAdapter {
  TestPlayer({
    bool playing = false,
    Duration position = Duration.zero,
    this.duration = const Duration(minutes: 1),
  }) : _playing = playing,
       _position = position;

  final List<Duration> seeks = [];
  bool _playing;
  Duration _position;
  double _playbackSpeed = 1.0;
  double _volume = 1.0;
  bool _looping = false;
  bool disposed = false;

  @override
  bool get initialized => true;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => _position;
  @override
  final Duration duration;
  @override
  Duration get bufferedPosition => const Duration(seconds: 35);
  @override
  double get aspectRatio => 16 / 9;
  @override
  double get playbackSpeed => _playbackSpeed;
  @override
  double get volume => _volume;
  @override
  bool get looping => _looping;
  @override
  String? get error => null;

  @override
  Future<void> open(String source) async {}

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _position = position;
    notifyListeners();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed;
    notifyListeners();
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    notifyListeners();
  }

  @override
  Future<void> setLooping(bool loop) async {
    _looping = loop;
    notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Widget surface() =>
      const SizedBox.expand(key: ValueKey('test-video-surface'));
}

void main() {
  testWidgets('a drag sends one native seek only after the gesture ends', (
    tester,
  ) async {
    final player = TestPlayer();
    addTearDown(() {
      if (!player.disposed) player.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerPanel(player: player, source: 'fixture'),
        ),
      ),
    );
    await tester.pump();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(player.seeks, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(player.seeks, hasLength(1));
    expect(player.seeks.single, greaterThan(Duration.zero));
  });

  testWidgets(
    'time controls are readable on the dark video surface with large text',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final player = TestPlayer();
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(player: player, source: 'fixture'),
          ),
        ),
      );
      await tester.pump();
      expect(
        DefaultTextStyle.of(tester.element(find.text('1:00'))).style.color,
        Colors.white,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'inline controls expose episode switch, playback speed picker, mute and fit settings',
    (tester) async {
      final player = TestPlayer();
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });
      final selectedEpisodes = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(
              player: player,
              source: 'ep1',
              title: '测试视频',
              showTopBar: true,
              episodes: [Episode('第一话', 'ep1'), Episode('第二话', 'ep2')],
              activeEpisodeIndex: 0,
              onSelectEpisode: selectedEpisodes.add,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('P1/2'), findsNothing);

      await tester.tap(find.byTooltip('下一集'));
      await tester.pump();
      expect(selectedEpisodes, [1]);

      await tester.tap(find.byKey(const ValueKey('video-speed-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();
      expect(player.playbackSpeed, closeTo(1.5, 0.01));
      expect(find.text('1.5x'), findsOneWidget);

      await tester.tap(find.byTooltip('静音'));
      await tester.pump(const Duration(seconds: 1));
      expect(player.volume, 0.0);

      await tester.tap(find.byTooltip('取消静音'));
      await tester.pump(const Duration(seconds: 1));
      expect(player.volume, 1.0);

      await tester.tap(find.byTooltip('播放设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('单集循环播放'));
      await tester.pump();
      expect(player.looping, isTrue);
    },
  );

  testWidgets(
    'double-tap zones seek ±10s or toggle play, and long-press boosts to 2.0x',
    (tester) async {
      final player = TestPlayer(
        playing: true,
        position: const Duration(seconds: 20),
      );
      await player.setPlaybackSpeed(1.25);
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: PlayerPanel(player: player, source: 'fixture'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final box = tester.getRect(find.byType(PlayerPanel));
      final rightZone = Offset(box.left + box.width * 0.85, box.center.dy);
      final leftZone = Offset(box.left + box.width * 0.15, box.center.dy);
      final centerZone = box.center;

      // Double-tap right -> +10s
      await tester.tapAt(rightZone);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(rightZone);
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 100));
      expect(player.seeks.last, const Duration(seconds: 30));

      // Double-tap left -> -10s
      await tester.tapAt(leftZone);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(leftZone);
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 100));
      expect(player.seeks.last, const Duration(seconds: 20));

      // Double-tap center -> pause
      await tester.tapAt(centerZone);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(centerZone);
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 100));
      expect(player.playing, isFalse);

      // Resume and test long-press 2.0x boost + restore
      await player.toggle();
      await tester.pump();
      final hold = await tester.startGesture(centerZone);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      expect(player.playbackSpeed, closeTo(2.0, 0.01));
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);

      await hold.up();
      await tester.pump(const Duration(seconds: 4));
      expect(player.playbackSpeed, closeTo(1.25, 0.01));
    },
  );

  testWidgets(
    'fullscreen reuses player, supports lock screen and episode drawer, and exits cleanly',
    (tester) async {
      final player = TestPlayer();
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });
      final selectedEpisodes = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(
              player: player,
              source: 'ep1',
              title: '测试番剧',
              showTopBar: true,
              episodes: [Episode('序章', 'ep1'), Episode('终章', 'ep2')],
              activeEpisodeIndex: 0,
              onSelectEpisode: selectedEpisodes.add,
              onComposeDanmaku: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('fullscreen-video-stage')),
        findsOneWidget,
      );
      expect(find.textContaining('测试番剧 · P1 序章'), findsOneWidget);
      expect(
        tester.getRect(find.byIcon(Icons.fullscreen_exit_rounded)).right,
        greaterThan(740),
      );

      // Open fullscreen side episode drawer and select episode 2
      await tester.tap(find.text('选集 (1/2)'));
      await tester.pump();
      await tester.tap(find.text('终章'));
      await tester.pump(const Duration(seconds: 1));
      expect(selectedEpisodes, [1]);

      // Lock screen hides controls; unlock restores them
      await tester.tap(find.byKey(const ValueKey('video-lock-button')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.fullscreen_exit_rounded), findsNothing);
      expect(find.byTooltip('解锁屏幕'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('video-lock-button')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

      // Exit fullscreen without disposing shared player
      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('fullscreen-video-stage')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('video-fullscreen-button')),
        findsOneWidget,
      );
      expect(player.disposed, isFalse);
    },
  );

  testWidgets(
    'unified DanmakuControlPill smoothly collapses compose input into toggle button',
    (tester) async {
      var enabled = true;
      var composeTapped = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Align(
                alignment: Alignment.centerRight,
                child: DanmakuControlPill(
                  key: const ValueKey('inline-pill'),
                  composeKey: const ValueKey('inline-compose'),
                  toggleKey: const ValueKey('inline-toggle'),
                  enabled: enabled,
                  onToggle: () => setState(() => enabled = !enabled),
                  onCompose: () => composeTapped++,
                  toggleLeading: false,
                  tone: DanmakuControlTone.surface,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final openRect = tester.getRect(
        find.byKey(const ValueKey('inline-pill')),
      );
      expect(find.text('点我发弹幕'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('inline-compose')));
      await tester.pump();
      expect(composeTapped, 1);

      // Tap toggle to turn off danmaku: right edge stays anchored while width animates down
      await tester.tap(find.byKey(const ValueKey('inline-toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final midRect = tester.getRect(find.byKey(const ValueKey('inline-pill')));
      expect(midRect.right, closeTo(openRect.right, 0.5));
      expect(midRect.width, lessThan(openRect.width - 10));

      await tester.pumpAndSettle();
      final closedRect = tester.getRect(
        find.byKey(const ValueKey('inline-pill')),
      );
      expect(closedRect.right, closeTo(openRect.right, 0.5));
      expect(closedRect.width, closeTo(38.0, 2.0));
      expect(find.text('点我发弹幕'), findsNothing);

      // Tap toggle again to smoothly expand back
      await tester.tap(find.byKey(const ValueKey('inline-toggle')));
      await tester.pumpAndSettle();
      final reopenedRect = tester.getRect(
        find.byKey(const ValueKey('inline-pill')),
      );
      expect(reopenedRect.width, closeTo(openRect.width, 0.5));
      expect(find.text('点我发弹幕'), findsOneWidget);
    },
  );

  testWidgets(
    'EpisodeSectionCard aligns single-row bar symmetrically and opens compact single-column sheet',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final episodes = [
        Episode('第一集：未卜之果', 'ep1', durationMs: 571000),
        Episode('第二集：唤醒', 'ep2', durationMs: 480000),
        Episode('第三集：方舟', 'ep3'),
      ];
      final activeNotifier = ValueNotifier<int>(0);
      addTearDown(activeNotifier.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ValueListenableBuilder<int>(
                valueListenable: activeNotifier,
                builder: (context, active, _) => EpisodeSectionCard(
                  episodes: episodes,
                  activeIndex: active,
                  onSelect: (index) => activeNotifier.value = index,
                  onOpenSheet: () => showEpisodePickerSheet(
                    context,
                    listenable: activeNotifier,
                    episodesBuilder: () => episodes,
                    activeIndexBuilder: () => activeNotifier.value,
                    onSelect: (index) => activeNotifier.value = index,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bar aligns flush with outer 16dp horizontal padding and right chevron sits near right edge
      final cardRect = tester.getRect(
        find.byKey(const ValueKey('episode-section-card')),
      );
      expect(cardRect.left, closeTo(16, 0.5));
      expect(cardRect.right, closeTo(390 - 16, 0.5));
      final chevronRect = tester.getRect(
        find.byIcon(Icons.chevron_right_rounded),
      );
      expect(cardRect.right - chevronRect.right, lessThanOrEqualTo(14));

      // Open compact single-column episode sheet
      await tester.tap(find.byKey(const ValueKey('episode-section-header')));
      await tester.pumpAndSettle();
      expect(find.text('共 3 集'), findsOneWidget);
      expect(find.text('9:31'), findsOneWidget);

      final ep1Rect = tester.getRect(find.text('第一集：未卜之果'));
      final ep2Rect = tester.getRect(find.text('第二集：唤醒'));
      expect(ep2Rect.top, greaterThan(ep1Rect.bottom));
      // Compact vertical rhythm (< 48dp center-to-center instead of 56dp+ sparse ListTiles)
      expect(ep2Rect.center.dy - ep1Rect.center.dy, lessThan(48));

      await tester.tap(find.text('第二集：唤醒'));
      await tester.pumpAndSettle();
      expect(activeNotifier.value, 1);
      expect(find.textContaining('2/3 · 第二集：唤醒'), findsOneWidget);
    },
  );

  testWidgets(
    'pure position ticks do not rebuild video surface with controls visible or hidden',
    (tester) async {
      var surfaceBuilds = 0;
      final player = _CountingPlayer(
        playing: true,
        duration: const Duration(minutes: 2),
        onSurfaceBuild: () => surfaceBuilds++,
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(
              player: player,
              source: 'fixture',
              showTopBar: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(surfaceBuilds, 1);

      // 60 pure position ticks while inline controls are visible.
      for (var i = 1; i <= 60; i++) {
        player.emitPosition(Duration(seconds: i));
        await tester.pump();
      }
      expect(surfaceBuilds, 1);
      expect(find.text('1:00'), findsOneWidget);

      // Wait for controls to auto-hide so the 2px LinearProgressIndicator renders.
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      final buildsBeforeHiddenTicks = surfaceBuilds;

      // 60 more position ticks while controls are hidden.
      for (var i = 61; i <= 120; i++) {
        player.emitPosition(Duration(seconds: i));
        await tester.pump();
      }
      expect(surfaceBuilds, buildsBeforeHiddenTicks);
      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, closeTo(1.0, 0.001));
    },
  );

  testWidgets(
    'dragging the seek slider across 20 steps updates preview timestamp without rebuilding video surface',
    (tester) async {
      var surfaceBuilds = 0;
      final player = _CountingPlayer(
        playing: false,
        duration: const Duration(minutes: 2),
        onSurfaceBuild: () => surfaceBuilds++,
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(
              player: player,
              source: 'fixture',
              showTopBar: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(surfaceBuilds, 1);
      expect(find.text('0:00'), findsOneWidget);

      final sliderRect = tester.getRect(find.byType(Slider));
      final gesture = await tester.startGesture(
        Offset(sliderRect.left + 8, sliderRect.center.dy),
      );
      await tester.pump();

      final stepDx = (sliderRect.width - 16) / 20;
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(Offset(stepDx, 0));
        await tester.pump();
      }

      // Video surface never rebuilt during scrubbing, preview moved off 0:00, and no seek dispatched yet.
      expect(surfaceBuilds, 1);
      expect(find.text('0:00'), findsNothing);
      expect(player.seeks, isEmpty);

      await gesture.up();
      await tester.pump();
      expect(surfaceBuilds, 1);
      expect(player.seeks, hasLength(1));
      expect(player.seeks.single, greaterThan(Duration.zero));
    },
  );

  testWidgets(
    'low-frequency player state toggles update controls and overlays, and inline/fullscreen share cached dark ThemeData',
    (tester) async {
      final player = _CountingPlayer(
        playing: false,
        duration: const Duration(minutes: 2),
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(
              player: player,
              source: 'fixture',
              showTopBar: true,
            ),
          ),
        ),
      );
      await tester.pump();

      final inlineTheme = tester
          .widget<Theme>(
            find
                .ancestor(of: find.byType(Slider), matching: find.byType(Theme))
                .first,
          )
          .data;

      // Toggle playing -> pause icon appears.
      expect(find.byTooltip('播放'), findsOneWidget);
      player.setPlaying(true);
      await tester.pump();
      expect(find.byTooltip('暂停'), findsOneWidget);

      // Toggle buffering -> CircularProgressIndicator appears and clears.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      player.setBuffering(true);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      player.setBuffering(false);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Toggle error -> error message and reload button appear and clear.
      player.setError('播放失败测试');
      await tester.pump();
      expect(find.text('播放失败测试'), findsOneWidget);
      expect(find.text('重新加载'), findsOneWidget);
      player.setError(null);
      await tester.pump();
      expect(find.text('播放失败测试'), findsNothing);

      // Toggle aspectRatio -> video frame AspectRatio updates.
      player.setAspectRatio(4 / 3);
      await tester.pump();
      final videoAspect = tester.widget<AspectRatio>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('counting-video-surface')),
              matching: find.byType(AspectRatio),
            )
            .first,
      );
      expect(videoAspect.aspectRatio, closeTo(4 / 3, 0.001));

      // Toggle volume -> mute icon/tooltip updates.
      await player.setVolume(0.0);
      await tester.pump();
      expect(find.byTooltip('取消静音'), findsOneWidget);

      // Toggle playbackSpeed -> speed label updates.
      await player.setPlaybackSpeed(1.5);
      await tester.pump();
      expect(find.text('1.5x'), findsOneWidget);

      // Pause to keep controls visible and verify looping state toggle updates settings sheet.
      player.setPlaying(false);
      await tester.pump();
      await tester.tap(find.byTooltip('播放设置'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await player.setLooping(true);
      await tester.pump();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      Navigator.of(tester.element(find.byType(SwitchListTile))).pop();
      await tester.pumpAndSettle();

      // Enter fullscreen and verify cached ThemeData instance is reused.
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();

      final fullscreenTheme = tester
          .widget<Theme>(
            find
                .ancestor(of: find.byType(Slider), matching: find.byType(Theme))
                .first,
          )
          .data;
      expect(identical(inlineTheme, fullscreenTheme), isTrue);

      // Clean exit from fullscreen.
      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'SubtitleOverlay syncs to position + offset without rebuilding video surface, and inline/fullscreen CC pickers stay synchronized',
    (tester) async {
      var surfaceBuilds = 0;
      final player = _CountingPlayer(
        playing: false,
        position: const Duration(seconds: 2),
        duration: const Duration(minutes: 1),
        onSurfaceBuild: () => surfaceBuilds++,
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      const tracks = [
        VideoSubtitleTrack(
          id: 1,
          languageTag: 'zh-CN',
          label: '中文',
          format: 'VTT',
          source: 'eypa-asset:1',
          isDefault: true,
        ),
        VideoSubtitleTrack(
          id: 2,
          languageTag: 'zh-CN',
          label: '中文 2',
          format: 'SRT',
          source: 'eypa-asset:2',
        ),
      ];
      final cuesByTrack = {
        1: const [
          SubtitleCue(
            start: Duration(seconds: 2),
            end: Duration(seconds: 4),
            text: '第一句中文',
          ),
          SubtitleCue(
            start: Duration(seconds: 5),
            end: Duration(seconds: 7),
            text: '第二句中文',
          ),
        ],
        2: const [
          SubtitleCue(
            start: Duration(seconds: 2),
            end: Duration(seconds: 6),
            text: '备用中文字幕',
          ),
        ],
      };

      int? activeTrackId = 1;
      var offset = Duration.zero;
      String? notice;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: PlayerPanel(
                player: player,
                source: 'fixture',
                showTopBar: true,
                subtitleTracks: tracks,
                activeSubtitleTrackId: activeTrackId,
                subtitleCues: activeTrackId == null
                    ? const []
                    : cuesByTrack[activeTrackId]!,
                subtitleOffset: offset,
                subtitleNotice: notice,
                onSelectSubtitleTrack: (id) => setState(() {
                  activeTrackId = id;
                }),
                onChangeSubtitleOffset: (next) => setState(() {
                  offset = next;
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(surfaceBuilds, 1);
      expect(
        find.byKey(const ValueKey('video-subtitle-button')),
        findsOneWidget,
      );
      expect(find.text('第一句中文'), findsOneWidget);

      // Pure position tick updates subtitle cue without rebuilding video surface.
      player.emitPosition(const Duration(milliseconds: 4500));
      await tester.pump();
      expect(surfaceBuilds, 1);
      expect(find.text('第一句中文'), findsNothing);

      // Open inline CC sheet and bump offset +0.5s -> 4.5s + 0.5s = 5.0s -> 第二句中文.
      await tester.tap(find.byKey(const ValueKey('video-subtitle-button')));
      await tester.pumpAndSettle();
      expect(find.text('关闭字幕'), findsOneWidget);
      expect(find.text('中文'), findsOneWidget);
      expect(find.text('中文 2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('subtitle-offset-plus')));
      await tester.pumpAndSettle();
      expect(find.text('+0.5s'), findsWidgets);
      expect(find.text('第二句中文'), findsOneWidget);

      // Switch to second track from inline sheet.
      await tester.tap(find.byKey(const ValueKey('subtitle-option-2')));
      await tester.pumpAndSettle();
      expect(activeTrackId, 2);
      expect(find.text('备用中文字幕'), findsOneWidget);

      // Enter fullscreen -> same active track and offset stay synchronized.
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();
      expect(find.text('备用中文字幕'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('fullscreen-subtitle-button')),
        findsOneWidget,
      );

      // Open fullscreen CC drawer, reset offset, and turn Off.
      await tester.tap(
        find.byKey(const ValueKey('fullscreen-subtitle-button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('fullscreen-subtitle-offset-reset')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('fullscreen-subtitle-offset-reset')),
      );
      await tester.pumpAndSettle();
      expect(offset, Duration.zero);

      await tester.tap(
        find.byKey(const ValueKey('fullscreen-subtitle-option-off')),
      );
      await tester.pumpAndSettle();
      expect(activeTrackId, isNull);
      expect(find.text('备用中文字幕'), findsNothing);

      // Exit fullscreen cleanly.
      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();
      expect(find.text('备用中文字幕'), findsNothing);
    },
  );

  testWidgets(
    'SubtitleOverlay skips rebuilds during steady playback ticks and invalidates on seeks, offsets, tracks, and player swaps',
    (tester) async {
      final playerA = _CountingPlayer(
        playing: true,
        position: const Duration(seconds: 2),
        duration: const Duration(minutes: 1),
      );
      final playerB = _CountingPlayer(
        playing: true,
        position: const Duration(seconds: 8, milliseconds: 500),
        duration: const Duration(minutes: 1),
      );
      addTearDown(() {
        if (!playerA.disposed) playerA.dispose();
        if (!playerB.disposed) playerB.dispose();
      });

      const track1 = [
        SubtitleCue(
          start: Duration(seconds: 2),
          end: Duration(seconds: 5),
          text: 'Line A',
        ),
        SubtitleCue(
          start: Duration(seconds: 5),
          end: Duration(seconds: 7),
          text: 'Line A',
        ),
        SubtitleCue(
          start: Duration(seconds: 8),
          end: Duration(seconds: 10),
          text: 'Line B',
        ),
      ];
      const track2 = [
        SubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 12),
          text: 'Track 2 Line',
        ),
      ];

      PlaybackAdapter activePlayer = playerA;
      List<SubtitleCue> activeCues = track1;
      var offset = Duration.zero;
      late StateSetter updateHost;

      var overlayRebuilds = 0;
      final previousOnRebuild = debugOnRebuildDirtyWidget;
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousOnRebuild;
      });
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (element.widget is SubtitleOverlay) {
          overlayRebuilds++;
        }
        previousOnRebuild?.call(element, builtOnce);
      };

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return Scaffold(
                body: SubtitleOverlay(
                  player: activePlayer,
                  cues: activeCues,
                  offset: offset,
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Line A'), findsOneWidget);
      final initialTextWidget = tester.widget<Text>(
        find.byKey(const ValueKey('video-subtitle-text')),
      );
      overlayRebuilds = 0;

      // 20 steady playback ticks inside [2s, 5s): zero SubtitleOverlay rebuilds.
      for (var i = 1; i <= 20; i++) {
        playerA.emitPosition(Duration(milliseconds: 2000 + i * 120));
        await tester.pump();
      }
      expect(overlayRebuilds, 0);
      expect(
        identical(
          tester.widget<Text>(
            find.byKey(const ValueKey('video-subtitle-text')),
          ),
          initialTextWidget,
        ),
        isTrue,
      );

      // Crossing into adjacent cue [5s, 7s) with identical text skips setState.
      playerA.emitPosition(const Duration(seconds: 5, milliseconds: 500));
      await tester.pump();
      expect(overlayRebuilds, 0);
      expect(find.text('Line A'), findsOneWidget);

      // Crossing into gap [7s, 8s) rebuilds once to hide text; steady gap ticks skip rebuilds.
      playerA.emitPosition(const Duration(seconds: 7));
      await tester.pump();
      expect(overlayRebuilds, 1);
      expect(find.byKey(const ValueKey('video-subtitle-text')), findsNothing);

      for (var i = 1; i <= 5; i++) {
        playerA.emitPosition(Duration(milliseconds: 7000 + i * 150));
        await tester.pump();
      }
      expect(overlayRebuilds, 1);

      // Crossing into [8s, 10s) rebuilds once to show Line B.
      playerA.emitPosition(const Duration(seconds: 8, milliseconds: 200));
      await tester.pump();
      expect(overlayRebuilds, 2);
      expect(find.text('Line B'), findsOneWidget);

      // Backward seek within same cue [8s, 10s) skips rebuild.
      playerA.emitPosition(const Duration(seconds: 8, milliseconds: 50));
      await tester.pump();
      expect(overlayRebuilds, 2);
      expect(find.text('Line B'), findsOneWidget);

      // Backward seek across boundary into [2s, 5s) invalidates cache and rebuilds.
      playerA.emitPosition(const Duration(seconds: 3));
      await tester.pump();
      expect(overlayRebuilds, 3);
      expect(find.text('Line A'), findsOneWidget);

      // Advance past last cue (validUntil == null): rebuilds once, then skips steady ticks.
      playerA.emitPosition(const Duration(seconds: 10));
      await tester.pump();
      expect(overlayRebuilds, 4);
      expect(find.byKey(const ValueKey('video-subtitle-text')), findsNothing);

      for (var i = 1; i <= 10; i++) {
        playerA.emitPosition(Duration(seconds: 10 + i));
        await tester.pump();
      }
      expect(overlayRebuilds, 4);

      // Negative offset brings 10s back into [8s, 10s) -> Line B appears immediately.
      playerA.emitPosition(const Duration(seconds: 10));
      updateHost(() {
        offset = const Duration(seconds: -1);
      });
      await tester.pump();
      expect(find.text('Line B'), findsOneWidget);

      // Track switch invalidates cached index immediately.
      updateHost(() {
        offset = Duration.zero;
        activeCues = track2;
      });
      await tester.pump();
      expect(find.text('Track 2 Line'), findsOneWidget);

      // Swapping player instance detaches old listener and reads new player position.
      updateHost(() {
        activeCues = track1;
        activePlayer = playerB;
      });
      await tester.pump();
      expect(find.text('Line B'), findsOneWidget);

      // Ticks on old player no longer affect overlay.
      overlayRebuilds = 0;
      playerA.emitPosition(const Duration(seconds: 3));
      await tester.pump();
      expect(overlayRebuilds, 0);
      expect(find.text('Line B'), findsOneWidget);
    },
  );

  testWidgets('non-blocking subtitle failure notice displays and auto-clears', (
    tester,
  ) async {
    final player = _CountingPlayer(playing: false);
    addTearDown(() {
      if (!player.disposed) player.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerPanel(
            player: player,
            source: 'fixture',
            showTopBar: true,
            subtitleNotice: '字幕加载失败',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('video-subtitle-notice')), findsOneWidget);
    expect(find.text('字幕加载失败'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const ValueKey('video-subtitle-notice')), findsNothing);
  });

  testWidgets(
    'PlayerPanel live room ValueListenables update inline and fullscreen without parent rebuilds and detach cleanly on update and dispose',
    (tester) async {
      final player = TestPlayer(
        playing: true,
        position: const Duration(seconds: 5),
      );
      final itemsA = ValueNotifier<List<VideoDanmakuItem>>(const []);
      final enabledA = ValueNotifier<bool>(true);
      final watchingA = ValueNotifier<int>(5);
      final itemsB = ValueNotifier<List<VideoDanmakuItem>>(const []);
      final enabledB = ValueNotifier<bool>(true);
      final watchingB = ValueNotifier<int>(10);
      addTearDown(() {
        if (!player.disposed) player.dispose();
        itemsA.dispose();
        enabledA.dispose();
        watchingA.dispose();
        itemsB.dispose();
        enabledB.dispose();
        watchingB.dispose();
      });

      var parentBuilds = 0;
      late StateSetter setParentState;
      var useSecondSet = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setParentState = setState;
                parentBuilds++;
                return PlayerPanel(
                  player: player,
                  source: 'ep1',
                  title: '测试视频',
                  showTopBar: true,
                  danmakuItemsListenable: useSecondSet ? itemsB : itemsA,
                  danmakuEnabledListenable: useSecondSet ? enabledB : enabledA,
                  watchingCountListenable: useSecondSet ? watchingB : watchingA,
                  onToggleDanmaku: () {
                    final target = useSecondSet ? enabledB : enabledA;
                    target.value = !target.value;
                  },
                  onComposeDanmaku: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(parentBuilds, 1);
      expect(find.byType(DanmakuOverlay), findsNothing);

      // Update watchingCount and danmakuItems via listenables -> inline updates with 0 parent rebuilds.
      watchingA.value = 18;
      itemsA.value = const [
        VideoDanmakuItem(text: '前方高能', timeSeconds: 5.0, messageId: 'm1'),
      ];
      await tester.pump();
      expect(parentBuilds, 1);
      expect(find.byType(DanmakuOverlay), findsOneWidget);

      // Enter fullscreen -> live room updates propagate to fullscreen without parent rebuilds.
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('fullscreen-video-stage')),
        findsOneWidget,
      );
      expect(find.text('18 人正在看'), findsOneWidget);
      expect(find.byType(DanmakuOverlay), findsOneWidget);

      watchingA.value = 27;
      enabledA.value = false;
      await tester.pump();
      expect(parentBuilds, 1);
      expect(find.text('27 人正在看'), findsOneWidget);
      expect(find.byType(DanmakuOverlay), findsNothing);

      // Exit fullscreen cleanly.
      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();

      // Swap listenables via didUpdateWidget -> old listeners detached, new attached.
      setParentState(() => useSecondSet = true);
      await tester.pump();
      await tester.pump();
      // ignore: invalid_use_of_protected_member
      expect(itemsA.hasListeners, isFalse);
      // ignore: invalid_use_of_protected_member
      expect(enabledA.hasListeners, isFalse);
      // ignore: invalid_use_of_protected_member
      expect(watchingA.hasListeners, isFalse);
      // ignore: invalid_use_of_protected_member
      expect(watchingB.hasListeners, isTrue);

      itemsB.value = const [
        VideoDanmakuItem(text: '新房间弹幕', timeSeconds: 5.0, messageId: 'm2'),
      ];
      await tester.pump();
      expect(find.byType(DanmakuOverlay), findsOneWidget);

      // Unmount PlayerPanel -> all listeners detached.
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      await tester.pump();
      // ignore: invalid_use_of_protected_member
      expect(itemsB.hasListeners, isFalse);
      // ignore: invalid_use_of_protected_member
      expect(enabledB.hasListeners, isFalse);
      // ignore: invalid_use_of_protected_member
      expect(watchingB.hasListeners, isFalse);
    },
  );
}

class _CountingPlayer extends PlaybackAdapter {
  _CountingPlayer({
    bool playing = false,
    Duration position = Duration.zero,
    this.duration = const Duration(minutes: 1),
    this.onSurfaceBuild,
  }) : _playing = playing,
       _position = position;

  final VoidCallback? onSurfaceBuild;
  final List<Duration> seeks = [];
  bool _initialized = true;
  bool _playing;
  bool _buffering = false;
  Duration _position;
  double _aspectRatio = 16 / 9;
  double _playbackSpeed = 1.0;
  double _volume = 1.0;
  bool _looping = false;
  String? _error;
  bool disposed = false;

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => _buffering;
  @override
  Duration get position => _position;
  @override
  final Duration duration;
  @override
  Duration get bufferedPosition => const Duration(seconds: 35);
  @override
  double get aspectRatio => _aspectRatio;
  @override
  double get playbackSpeed => _playbackSpeed;
  @override
  double get volume => _volume;
  @override
  bool get looping => _looping;
  @override
  String? get error => _error;

  void emitPosition(Duration next) {
    _position = next;
    notifyListeners();
  }

  void setPlaying(bool value) {
    _playing = value;
    notifyListeners();
  }

  void setBuffering(bool value) {
    _buffering = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  void setAspectRatio(double value) {
    _aspectRatio = value;
    notifyListeners();
  }

  void setInitialized(bool value) {
    _initialized = value;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {}

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _position = position;
    notifyListeners();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed;
    notifyListeners();
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    notifyListeners();
  }

  @override
  Future<void> setLooping(bool loop) async {
    _looping = loop;
    notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Widget surface() => Builder(
    builder: (_) {
      onSurfaceBuild?.call();
      return const SizedBox.expand(key: ValueKey('counting-video-surface'));
    },
  );
}
