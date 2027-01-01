import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _TickableFakePlayer extends PlaybackAdapter {
  _TickableFakePlayer({
    this.position = Duration.zero,
    this.currentSource = 'https://cdn.example/track-1.mp3',
  });

  @override
  bool initialized = true;

  @override
  bool playing = true;

  @override
  bool get buffering => false;

  @override
  bool looping = false;

  @override
  Duration position;

  @override
  final Duration duration = const Duration(minutes: 3);

  @override
  double get aspectRatio => 1;

  @override
  String? currentSource;

  @override
  String? get error => null;

  void tick(Duration nextPosition, {bool? playing}) {
    position = nextPosition;
    if (playing != null) this.playing = playing;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {
    currentSource = source;
    initialized = true;
    position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration nextPosition) async {
    position = nextPosition;
    notifyListeners();
  }

  @override
  Future<void> setLooping(bool loop) async {
    looping = loop;
    notifyListeners();
  }

  @override
  Widget surface() => const SizedBox.shrink();
}

RenderRepaintBoundary? _nearestRepaintBoundary(RenderObject? object) {
  var current = object;
  while (current != null) {
    if (current is RenderRepaintBoundary) return current;
    current = current.parent;
  }
  return null;
}

List<LrcLine> _sampleLrcLines() {
  final buffer = StringBuffer();
  for (var i = 0; i < 20; i++) {
    final totalSec = i * 5;
    final mm = (totalSec ~/ 60).toString().padLeft(2, '0');
    final ss = (totalSec % 60).toString().padLeft(2, '0');
    buffer.writeln('[$mm:$ss.00]Lyric line $i');
  }
  return ResourceDetailViewModel.parseLrc(buffer.toString());
}

void main() {
  group('MusicPlayerPanel RepaintBoundary isolation and lyrics guard', () {
    testWidgets(
      'isolates blurred cover backdrop and per-tick timeline in distinct RepaintBoundary layers',
      (tester) async {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final player = _TickableFakePlayer(
          position: const Duration(seconds: 12),
        );
        addTearDown(player.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: MusicPlayerPanel(
                player: player,
                source: 'https://cdn.example/track-1.mp3',
                cover: 'asset:assets/demo/avatar.webp',
                trackTitle: 'Starlight',
                artistLabel: 'Artist A',
                images: deps.images,
                lrcLines: _sampleLrcLines(),
              ),
            ),
          ),
        );
        await tester.pump();

        final backdropBoundaryFinder = find.byKey(
          const ValueKey('music-backdrop-repaint-boundary'),
        );
        final timelineBoundaryFinder = find.byKey(
          const ValueKey('music-timeline-repaint-boundary'),
        );
        expect(backdropBoundaryFinder, findsOneWidget);
        expect(timelineBoundaryFinder, findsOneWidget);

        // Backdrop RepaintBoundary wraps both the ImageFiltered blur and gradient overlay.
        final blurFinder = find.descendant(
          of: backdropBoundaryFinder,
          matching: find.byType(ImageFiltered),
        );
        final gradientFinder = find.descendant(
          of: backdropBoundaryFinder,
          matching: find.byType(DecoratedBox),
        );
        expect(blurFinder, findsOneWidget);
        expect(gradientFinder, findsOneWidget);

        // Timeline RepaintBoundary wraps the per-tick ListenableBuilder and Slider.
        final timelineListenableFinder = find.descendant(
          of: timelineBoundaryFinder,
          matching: find.byType(ListenableBuilder),
        );
        final sliderFinder = find.descendant(
          of: timelineBoundaryFinder,
          matching: find.byType(Slider),
        );
        expect(timelineListenableFinder, findsOneWidget);
        expect(sliderFinder, findsOneWidget);

        // Blur backdrop and slider reside in distinct nearest RenderRepaintBoundary layers.
        final blurBoundary = _nearestRepaintBoundary(
          tester.renderObject(blurFinder),
        );
        final sliderBoundary = _nearestRepaintBoundary(
          tester.renderObject(sliderFinder),
        );
        expect(blurBoundary, isNotNull);
        expect(sliderBoundary, isNotNull);
        expect(
          blurBoundary,
          same(
            tester.renderObject<RenderRepaintBoundary>(backdropBoundaryFinder),
          ),
        );
        expect(
          sliderBoundary,
          same(
            tester.renderObject<RenderRepaintBoundary>(timelineBoundaryFinder),
          ),
        );
        expect(blurBoundary, isNot(same(sliderBoundary)));
      },
    );

    testWidgets(
      'switching tracks updates backdrop MediaImage source inside RepaintBoundary',
      (tester) async {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final player = _TickableFakePlayer(
          currentSource: 'https://cdn.example/track-1.mp3',
        );
        addTearDown(player.dispose);

        Widget buildPanel({
          required String source,
          required String cover,
          required String title,
        }) {
          return MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: MusicPlayerPanel(
                player: player,
                source: source,
                cover: cover,
                trackTitle: title,
                artistLabel: 'Artist A',
                images: deps.images,
              ),
            ),
          );
        }

        await tester.pumpWidget(
          buildPanel(
            source: 'https://cdn.example/track-1.mp3',
            cover: 'asset:assets/demo/avatar.webp',
            title: 'Track 1',
          ),
        );
        await tester.pump();

        final backdropBoundaryFinder = find.byKey(
          const ValueKey('music-backdrop-repaint-boundary'),
        );
        final backdropImageFinder = find.descendant(
          of: backdropBoundaryFinder,
          matching: find.byType(MediaImage),
        );
        expect(
          tester.widget<MediaImage>(backdropImageFinder).source,
          'asset:assets/demo/avatar.webp',
        );

        await tester.pumpWidget(
          buildPanel(
            source: 'https://cdn.example/track-2.mp3',
            cover: 'asset:assets/brand/eypa-logo.webp',
            title: 'Track 2',
          ),
        );
        await tester.pump();

        expect(
          tester.widget<MediaImage>(backdropImageFinder).source,
          'asset:assets/brand/eypa-logo.webp',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'collapsed lyrics mode skips lyrics scroll callbacks on playback ticks and opening full lyrics scrolls to activeIndex',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final deps = testDependencies();
        addTearDown(deps.dispose);
        final player = _TickableFakePlayer(
          position: const Duration(seconds: 2),
        );
        addTearDown(player.dispose);
        final syncCalls = <int>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: MusicPlayerPanel(
                player: player,
                source: 'https://cdn.example/track-1.mp3',
                cover: 'asset:assets/demo/avatar.webp',
                trackTitle: 'Starlight',
                artistLabel: 'Artist A',
                images: deps.images,
                lrcLines: _sampleLrcLines(),
                onLyricsScrollSync: syncCalls.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Collapsed mode (default): initial build does not schedule lyrics scroll sync.
        expect(syncCalls, isEmpty);

        // Advance playback across multiple lyric lines while collapsed.
        player.tick(const Duration(seconds: 7));
        await tester.pump();
        player.tick(const Duration(seconds: 12));
        await tester.pump();
        player.tick(const Duration(seconds: 52));
        await tester.pump();

        expect(syncCalls, isEmpty);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('music-inline-lyric')))
              .data,
          'Lyric line 10',
        );

        // Toggling to full lyrics mode schedules scroll sync and centers the active line.
        await tester.tap(find.text('歌词'));
        await tester.pumpAndSettle();

        expect(syncCalls, isNotEmpty);
        expect(syncCalls, contains(10));
        final stageRect = tester.getRect(
          find.byKey(const ValueKey('music-stage-lyrics-lrc')),
        );
        final activeTextFinder = find.byKey(
          const ValueKey('music-active-lyric-text'),
        );
        expect(activeTextFinder, findsOneWidget);
        expect(tester.widget<Text>(activeTextFinder).data, 'Lyric line 10');
        final activeRect = tester.getRect(activeTextFinder);
        expect(
          (activeRect.center.dy - stageRect.center.dy).abs(),
          lessThan(10),
        );

        // Closing full lyrics mode stops scheduling scroll sync on subsequent ticks.
        await tester.tap(find.text('封面'));
        await tester.pumpAndSettle();
        syncCalls.clear();

        player.tick(const Duration(seconds: 62));
        await tester.pump();
        expect(syncCalls, isEmpty);
      },
    );
  });
}
