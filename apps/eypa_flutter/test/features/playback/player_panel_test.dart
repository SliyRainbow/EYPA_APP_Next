import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/playback/danmaku_overlay.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/playback/subtitle_overlay.dart';
import 'package:eypa/features/playback/subtitle_parser.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _HudIsolationPlayer extends PlaybackAdapter {
  _HudIsolationPlayer({
    bool initialPlaying = true,
    Duration initialPosition = const Duration(seconds: 30),
    this.duration = const Duration(minutes: 2),
    double initialVolume = 0.8,
    this.onSurfaceBuild,
  }) : _playing = initialPlaying,
       _position = initialPosition,
       _volume = initialVolume;

  final VoidCallback? onSurfaceBuild;
  final List<Duration> seeks = [];
  bool _playing;
  Duration _position;
  double _playbackSpeed = 1.0;
  double _volume;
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
  Duration get bufferedPosition => const Duration(minutes: 1);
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

  void emitPosition(Duration next) {
    _position = next;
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
      return const SizedBox.expand(key: ValueKey('hud-isolation-surface'));
    },
  );
}

void main() {
  testWidgets(
    'horizontal and vertical drag gestures update HUD pill without rebuilding video stage or sibling overlays',
    (tester) async {
      var surfaceBuilds = 0;
      var subtitleOverlayRebuilds = 0;
      var danmakuOverlayRebuilds = 0;

      final player = _HudIsolationPlayer(
        initialPlaying: false,
        initialPosition: const Duration(seconds: 30),
        duration: const Duration(minutes: 2),
        initialVolume: 0.8,
        onSurfaceBuild: () => surfaceBuilds++,
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      final previousOnRebuild = debugOnRebuildDirtyWidget;
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousOnRebuild;
      });
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (element.widget is SubtitleOverlay) {
          subtitleOverlayRebuilds++;
        } else if (element.widget is DanmakuOverlay) {
          danmakuOverlayRebuilds++;
        }
        previousOnRebuild?.call(element, builtOnce);
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: PlayerPanel(
                  player: player,
                  source: 'fixture',
                  showTopBar: true,
                  subtitleCues: const [
                    SubtitleCue(
                      start: Duration(seconds: 20),
                      end: Duration(minutes: 2),
                      text: '当前字幕',
                    ),
                  ],
                  danmakuEnabled: true,
                  danmakuItems: const [
                    VideoDanmakuItem(
                      text: '弹幕测试',
                      timeSeconds: 30.0,
                      messageId: 'd1',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(surfaceBuilds, 1);
      expect(find.byType(SubtitleOverlay), findsOneWidget);
      expect(find.byType(DanmakuOverlay), findsOneWidget);
      expect(find.byKey(const ValueKey('player-gesture-hud')), findsNothing);

      subtitleOverlayRebuilds = 0;
      danmakuOverlayRebuilds = 0;

      final stageRect = tester.getRect(
        find.byKey(const ValueKey('hud-isolation-surface')),
      );

      // 1. Horizontal seek drag across 12 ticks: HUD text updates, stage & overlays do not rebuild.
      final hDrag = await tester.startGesture(stageRect.center);
      await tester.pump();

      String? firstSeekHudText;
      String? lastSeekHudText;
      for (var i = 0; i < 12; i++) {
        await hDrag.moveBy(const Offset(10, 0));
        await tester.pump();
        final hudFinder = find.descendant(
          of: find.byKey(const ValueKey('player-gesture-hud')),
          matching: find.byType(Text),
        );
        if (hudFinder.evaluate().isNotEmpty) {
          final text = tester.widget<Text>(hudFinder).data;
          firstSeekHudText ??= text;
          lastSeekHudText = text;
        }
      }

      expect(firstSeekHudText, isNotNull);
      expect(lastSeekHudText, isNotNull);
      expect(lastSeekHudText, isNot(firstSeekHudText));
      expect(lastSeekHudText, contains('/ 2:00'));
      expect(player.seeks, isEmpty);
      expect(surfaceBuilds, 1);
      expect(subtitleOverlayRebuilds, 0);
      expect(danmakuOverlayRebuilds, 0);

      await hDrag.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('player-gesture-hud')), findsNothing);
      expect(player.seeks, hasLength(1));
      expect(surfaceBuilds, 1);
      expect(subtitleOverlayRebuilds, 0);
      expect(danmakuOverlayRebuilds, 0);

      // 2. Vertical volume drag on right half across 10 ticks spanning > 1s:
      // HUD stays visible while dragging, updates text, does not rebuild stage/overlays,
      // and auto-clears only after drag end.
      final rightHalfStart = Offset(
        stageRect.left + stageRect.width * 0.75,
        stageRect.center.dy,
      );
      final vDrag = await tester.startGesture(rightHalfStart);
      await tester.pump();

      String? firstVolHudText;
      String? lastVolHudText;
      for (var i = 0; i < 10; i++) {
        await vDrag.moveBy(const Offset(0, 6));
        await tester.pump(const Duration(milliseconds: 150));
        final hudFinder = find.descendant(
          of: find.byKey(const ValueKey('player-gesture-hud')),
          matching: find.byType(Text),
        );
        if (hudFinder.evaluate().isNotEmpty) {
          final text = tester.widget<Text>(hudFinder).data;
          firstVolHudText ??= text;
          lastVolHudText = text;
        }
      }

      // Over 1500ms elapsed during active drag, HUD must still be visible (not cleared mid-drag).
      expect(find.byKey(const ValueKey('player-gesture-hud')), findsOneWidget);
      expect(firstVolHudText, isNotNull);
      expect(lastVolHudText, isNotNull);
      expect(lastVolHudText, isNot(firstVolHudText));
      expect(lastVolHudText, startsWith('音量 '));
      expect(player.volume, lessThan(0.8));
      expect(player.volume, greaterThan(0.01));
      expect(surfaceBuilds, 1);
      expect(subtitleOverlayRebuilds, 0);
      expect(danmakuOverlayRebuilds, 0);

      await vDrag.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('player-gesture-hud')), findsOneWidget);

      // Auto-clear timer fires 950ms after vertical drag ends.
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.byKey(const ValueKey('player-gesture-hud')), findsNothing);
      expect(surfaceBuilds, 1);
      expect(subtitleOverlayRebuilds, 0);
      expect(danmakuOverlayRebuilds, 0);
    },
  );

  testWidgets(
    'long-press 2.0x boost renders top-aligned HUD pill and clears cleanly on release',
    (tester) async {
      final player = _HudIsolationPlayer(
        initialPlaying: true,
        initialPosition: const Duration(seconds: 10),
        duration: const Duration(minutes: 2),
      );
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

      final stageRect = tester.getRect(
        find.byKey(const ValueKey('hud-isolation-surface')),
      );
      final hold = await tester.startGesture(stageRect.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('player-gesture-hud')), findsOneWidget);
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);
      final align = tester.widget<Align>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('player-gesture-hud')),
              matching: find.byType(Align),
            )
            .first,
      );
      expect(align.alignment, const Alignment(0, -0.78));

      await hold.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('player-gesture-hud')), findsNothing);
      expect(player.playbackSpeed, closeTo(1.0, 0.01));

      // Drain any pending hide-controls timer before test ends.
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'pure playback position ticks cause zero settings-sheet rebuilds while fit and looping updates still apply',
    (tester) async {
      var surfaceBuilds = 0;
      final player = _HudIsolationPlayer(
        initialPlaying: true,
        initialPosition: const Duration(seconds: 10),
        duration: const Duration(minutes: 2),
        onSurfaceBuild: () => surfaceBuilds++,
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: PlayerPanel(
                  player: player,
                  source: 'fixture',
                  showTopBar: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byTooltip('播放设置'));
      await tester.pumpAndSettle();

      expect(find.text('播放设置'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );

      var switchRebuilds = 0;
      var chipRebuilds = 0;
      final surfaceBuildsBeforeTicks = surfaceBuilds;
      final previousOnRebuild = debugOnRebuildDirtyWidget;
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousOnRebuild;
      });
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (element.widget is SwitchListTile) {
          switchRebuilds++;
        } else if (element.widget is ChoiceChip) {
          chipRebuilds++;
        }
        previousOnRebuild?.call(element, builtOnce);
      };

      for (var i = 1; i <= 20; i++) {
        player.emitPosition(Duration(seconds: 10 + i));
        await tester.pump();
      }

      expect(switchRebuilds, 0);
      expect(chipRebuilds, 0);
      expect(surfaceBuilds, surfaceBuildsBeforeTicks);

      // Toggling looping and fit mode still updates the settings sheet.
      await tester.tap(find.text('单集循环播放'));
      await tester.pump();
      expect(player.looping, isTrue);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      expect(switchRebuilds, greaterThan(0));

      await tester.tap(find.text('铺满'));
      await tester.pump();
      final coverChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '铺满'),
      );
      expect(coverChip.selected, isTrue);
      expect(chipRebuilds, greaterThan(0));

      // Dismiss sheet and drain timers cleanly.
      Navigator.of(tester.element(find.text('播放设置'))).pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'identical PlayerPanel parent rebuilds cause zero _VideoStageCore rebuilds',
    (tester) async {
      var surfaceBuilds = 0;
      final player = _HudIsolationPlayer(
        initialPlaying: false,
        initialPosition: const Duration(seconds: 15),
        duration: const Duration(minutes: 2),
        onSurfaceBuild: () => surfaceBuilds++,
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });

      final episodes = [Episode('第一话', 'ep1'), Episode('第二话', 'ep2')];
      const cues = [
        SubtitleCue(
          start: Duration(seconds: 10),
          end: Duration(seconds: 30),
          text: '测试字幕',
        ),
      ];
      const danmakuItems = [
        VideoDanmakuItem(text: '测试弹幕', timeSeconds: 15.0, messageId: 'd1'),
      ];
      void onSelectEpisode(int _) {}
      void onToggleDanmaku() {}

      var parentBuilds = 0;
      var title = '测试视频';
      late StateSetter setParentState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    setParentState = setState;
                    parentBuilds++;
                    return PlayerPanel(
                      player: player,
                      source: 'ep1',
                      title: title,
                      showTopBar: true,
                      episodes: episodes,
                      activeEpisodeIndex: 0,
                      onSelectEpisode: onSelectEpisode,
                      subtitleCues: cues,
                      danmakuItems: danmakuItems,
                      danmakuEnabled: true,
                      onToggleDanmaku: onToggleDanmaku,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(parentBuilds, 1);

      // Enter fullscreen so _VideoStageCore lives in the fullscreen route and is
      // driven solely by _liveProps on parent updates.
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('fullscreen-video-stage')),
        findsOneWidget,
      );

      var stageCoreRebuilds = 0;
      var stageListenableRebuilds = 0;
      final previousOnRebuild = debugOnRebuildDirtyWidget;
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousOnRebuild;
      });
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        final typeName = element.widget.runtimeType.toString();
        if (typeName == '_VideoStageCore') {
          stageCoreRebuilds++;
        } else if (element.widget is ListenableBuilder) {
          stageListenableRebuilds++;
        }
        previousOnRebuild?.call(element, builtOnce);
      };

      surfaceBuilds = 0;
      for (var i = 0; i < 5; i++) {
        setParentState(() {});
        await tester.pump();
        await tester.pump();
      }

      expect(parentBuilds, 6);
      expect(stageCoreRebuilds, 0);
      expect(stageListenableRebuilds, 0);
      expect(surfaceBuilds, 0);

      // A real prop change still propagates via _liveProps.
      setParentState(() => title = '更新后的标题');
      await tester.pump();
      await tester.pump();
      expect(find.text('更新后的标题 · P1 第一话'), findsOneWidget);

      // Exit fullscreen and verify inline parent rebuild causes zero follow-up
      // _liveProps microtask rebuilds.
      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();

      surfaceBuilds = 0;
      setParentState(() {});
      await tester.pump();
      final buildsAfterSyncFrame = surfaceBuilds;
      await tester.pump();
      expect(surfaceBuilds, buildsAfterSyncFrame);
    },
  );
}
