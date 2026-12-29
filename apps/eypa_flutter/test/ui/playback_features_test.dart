// ignore_for_file: prefer_initializing_formals

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/domain/models/danmaku_settings.dart';
import 'package:eypa/domain/models/playback_resume.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/playback/danmaku_control_pill.dart';
import 'package:eypa/features/playback/danmaku_overlay.dart';
import 'package:eypa/features/playback/danmaku_settings_sheet.dart';
import 'package:eypa/features/playback/episode_picker.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _PlaybackTestAdapter extends PlaybackAdapter {
  _PlaybackTestAdapter({
    bool initialized = true,
    bool playing = false,
    Duration position = Duration.zero,
    this.duration = const Duration(minutes: 2),
  }) : _initialized = initialized,
       _playing = playing,
       _position = position;

  final List<Duration> seeks = [];
  final List<String> openedSources = [];
  bool _initialized;
  bool _playing;
  Duration _position;
  bool _looping = false;
  bool disposed = false;

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => _position;
  @override
  final Duration duration;
  @override
  double get aspectRatio => 16 / 9;
  @override
  bool get looping => _looping;
  @override
  String? get error => null;

  void emitPosition(Duration next, {bool? playing}) {
    _position = next;
    if (playing != null) _playing = playing;
    notifyListeners();
  }

  void setInitialized(bool value) {
    _initialized = value;
    notifyListeners();
  }

  void setPlaying(bool value) {
    _playing = value;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {
    openedSources.add(source);
  }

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
      const SizedBox.expand(key: ValueKey('playback-test-surface'));
}

void main() {
  group('DanmakuSettings shield filtering & safe regex validation', () {
    test('filters scroll, top, and bottom modes independently', () {
      const scroll = VideoDanmakuItem(text: 'scroll', timeSeconds: 5, mode: 0);
      const top = VideoDanmakuItem(text: 'top', timeSeconds: 5, mode: 1);
      const bottom = VideoDanmakuItem(text: 'bottom', timeSeconds: 5, mode: 2);

      final noScroll = DanmakuSettings(allowScroll: false);
      expect(noScroll.shouldDisplay(scroll), isFalse);
      expect(noScroll.shouldDisplay(top), isTrue);
      expect(noScroll.shouldDisplay(bottom), isTrue);

      final noTop = DanmakuSettings(allowTop: false);
      expect(noTop.shouldDisplay(top), isFalse);
      expect(noTop.shouldDisplay(scroll), isTrue);

      final noBottom = DanmakuSettings(allowBottom: false);
      expect(noBottom.shouldDisplay(bottom), isFalse);
      expect(noBottom.shouldDisplay(scroll), isTrue);
    });

    test('filters case-insensitive keywords and safe regex patterns', () {
      final settings = DanmakuSettings(
        blockedKeywords: const ['剧透', 'Spoiler'],
        blockedRegexes: const [r'^刷屏\d+$', r'广告|推广'],
      );
      final filter = settings.compileFilter();

      expect(
        filter.shouldDisplay(
          const VideoDanmakuItem(text: '前方剧透预警', timeSeconds: 2),
        ),
        isFalse,
      );
      expect(
        filter.shouldDisplay(
          const VideoDanmakuItem(text: 'big SPOILER ahead', timeSeconds: 2),
        ),
        isFalse,
      );
      expect(
        filter.shouldDisplay(
          const VideoDanmakuItem(text: '刷屏999', timeSeconds: 2),
        ),
        isFalse,
      );
      expect(
        filter.shouldDisplay(
          const VideoDanmakuItem(text: '正常弹幕内容', timeSeconds: 2),
        ),
        isTrue,
      );
    });

    test(
      'validateRegex guards against FormatException, length limits, and nested quantifiers',
      () {
        expect(DanmakuSettings.validateRegex(''), isNotNull);
        expect(DanmakuSettings.validateRegex('[unclosed('), isNotNull);
        expect(DanmakuSettings.validateRegex('a' * 65), isNotNull);
        expect(DanmakuSettings.validateRegex(r'(a+)+$'), isNotNull);
        expect(DanmakuSettings.validateRegex(r'a++'), isNotNull);
        expect(DanmakuSettings.validateRegex(r'^正常正则\d{1,3}$'), isNull);

        // Even if malformed or overlong patterns are passed directly, constructor strips them safely.
        final sanitized = DanmakuSettings(
          blockedRegexes: ['[invalid(', 'x' * 70, r'(a+)+', r'^ok\d+$'],
        );
        expect(sanitized.blockedRegexes, [r'^ok\d+$']);
      },
    );
  });

  group('PlaybackResumeHistory LRU cap & 5s edge clamping', () {
    test('enforces 200-entry LRU cap and promotes recently updated entries', () {
      final history = PlaybackResumeHistory(maxEntries: 200);
      for (var i = 0; i < 200; i++) {
        history.record('ep:$i', const Duration(seconds: 30));
      }
      expect(history.length, 200);

      // Re-record ep:0 so it becomes most-recently-used.
      history.record('ep:0', const Duration(seconds: 45));
      // Insert 201st episode; ep:1 (oldest) should be evicted while ep:0 stays.
      history.record('ep:200', const Duration(seconds: 60));

      expect(history.length, 200);
      expect(history.resolve('ep:1'), isNull);
      expect(history.resolve('ep:0'), const Duration(seconds: 45));
      expect(history.resolve('ep:200'), const Duration(seconds: 60));
    });

    test('ignores and clears positions within first 5s or final 5s', () {
      final history = PlaybackResumeHistory();
      const dur = Duration(seconds: 100);

      expect(
        history.record('ep:1', const Duration(seconds: 4), duration: dur),
        isFalse,
      );
      expect(history.resolve('ep:1', duration: dur), isNull);

      expect(
        history.record('ep:1', const Duration(seconds: 5), duration: dur),
        isTrue,
      );
      expect(
        history.resolve('ep:1', duration: dur),
        const Duration(seconds: 5),
      );

      expect(
        history.record('ep:1', const Duration(seconds: 94), duration: dur),
        isTrue,
      );
      expect(
        history.resolve('ep:1', duration: dur),
        const Duration(seconds: 94),
      );

      // Within final 5s clears the saved entry so reopening starts from 0:00.
      expect(
        history.record('ep:1', const Duration(seconds: 95), duration: dur),
        isTrue,
      );
      expect(history.resolve('ep:1', duration: dur), isNull);

      // Resolving a stored timestamp against a shorter duration clamps out final 5s.
      history.record('ep:2', const Duration(seconds: 20));
      expect(
        history.resolve('ep:2', duration: const Duration(seconds: 24)),
        isNull,
      );
      expect(
        history.resolve('ep:2', duration: const Duration(seconds: 10)),
        isNull,
      );
      expect(
        history.resolve('ep:2', duration: const Duration(seconds: 30)),
        const Duration(seconds: 20),
      );
    });

    test(
      'AppSettings persists autoplay next, danmaku settings, and resume history within 16KB',
      () async {
        final store = MemoryPreferencesStore();
        final first = AppSettings(store: store);
        first.setAutoPlayNextEpisode(true);
        first.setDanmakuSettings(
          DanmakuSettings(
            opacity: 0.65,
            speed: 1.5,
            fontSize: 18,
            displayArea: 0.5,
            allowTop: false,
            blockedKeywords: const ['剧透'],
            blockedRegexes: const [r'^广告\d+$'],
          ),
        );
        first.saveResumePosition(
          'ep:42',
          const Duration(seconds: 75),
          duration: const Duration(seconds: 300),
        );

        final raw = await store.read();
        expect(raw, isNotNull);
        expect(raw!.length, lessThanOrEqualTo(16000));

        final restored = AppSettings(store: store);
        await restored.restore();
        expect(restored.autoPlayNextEpisode, isTrue);
        expect(restored.danmakuSettings.opacity, closeTo(0.65, 0.001));
        expect(restored.danmakuSettings.speed, closeTo(1.5, 0.001));
        expect(restored.danmakuSettings.fontSize, closeTo(18.0, 0.001));
        expect(restored.danmakuSettings.displayArea, closeTo(0.5, 0.001));
        expect(restored.danmakuSettings.allowTop, isFalse);
        expect(restored.danmakuSettings.blockedKeywords, ['剧透']);
        expect(restored.danmakuSettings.blockedRegexes, [r'^广告\d+$']);
        expect(
          restored.resumePositionFor(
            'ep:42',
            duration: const Duration(seconds: 300),
          ),
          const Duration(seconds: 75),
        );

        first.dispose();
        restored.dispose();
      },
    );
  });

  group('DanmakuOverlay & DanmakuSettingsSheet widget behavior', () {
    testWidgets(
      'DanmakuOverlay applies display settings and filters historical and live danmaku immediately',
      (tester) async {
        final player = _PlaybackTestAdapter(
          position: const Duration(seconds: 10),
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
        });

        final settingsNotifier = ValueNotifier<DanmakuSettings>(
          DanmakuSettings(opacity: 0.6, fontSize: 18.0, speed: 1.5),
        );
        final itemsNotifier = ValueNotifier<List<VideoDanmakuItem>>(const [
          VideoDanmakuItem(text: '历史正常弹幕', timeSeconds: 9.0, mode: 0),
          VideoDanmakuItem(text: '历史剧透内容', timeSeconds: 9.2, mode: 0),
          VideoDanmakuItem(text: '顶部固定弹幕', timeSeconds: 9.5, mode: 1),
        ]);
        addTearDown(() {
          settingsNotifier.dispose();
          itemsNotifier.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 225,
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    settingsNotifier,
                    itemsNotifier,
                  ]),
                  builder: (context, _) => DanmakuOverlay(
                    player: player,
                    items: itemsNotifier.value,
                    settings: settingsNotifier.value,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final textWidget = tester.widget<Text>(find.text('历史正常弹幕'));
        expect(textWidget.style?.fontSize, closeTo(18.0, 0.01));
        expect(textWidget.style?.color?.a, closeTo(0.6, 0.02));
        expect(find.text('历史剧透内容'), findsOneWidget);
        expect(find.text('顶部固定弹幕'), findsOneWidget);

        // Apply keyword & top-mode shield rules: historical items filter immediately.
        settingsNotifier.value = settingsNotifier.value.copyWith(
          allowTop: false,
          blockedKeywords: const ['剧透'],
        );
        await tester.pump();
        expect(find.text('历史正常弹幕'), findsOneWidget);
        expect(find.text('历史剧透内容'), findsNothing);
        expect(find.text('顶部固定弹幕'), findsNothing);

        // Live incoming danmaku also filtered immediately.
        itemsNotifier.value = [
          ...itemsNotifier.value,
          const VideoDanmakuItem(text: '实时剧透弹幕', timeSeconds: 9.8, mode: 0),
          const VideoDanmakuItem(text: '实时可见弹幕', timeSeconds: 9.9, mode: 0),
        ];
        await tester.pump();
        expect(find.text('实时剧透弹幕'), findsNothing);
        expect(find.text('实时可见弹幕'), findsOneWidget);
      },
    );

    testWidgets(
      'DanmakuControlPill opens DanmakuSettingsSheet, validates regex, and persists updates',
      (tester) async {
        final store = MemoryPreferencesStore();
        final settings = AppSettings(store: store);
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: DanmakuControlPill(
                    enabled: true,
                    onToggle: () {},
                    onCompose: () {},
                    settingsKey: const ValueKey('test-danmaku-settings'),
                    onSettings: () => showDanmakuSettingsSheet(
                      context,
                      listenable: settings,
                      settingsBuilder: () => settings.danmakuSettings,
                      onChanged: settings.setDanmakuSettings,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('test-danmaku-settings')));
        await tester.pumpAndSettle();

        expect(find.text('弹幕设置'), findsOneWidget);

        // Toggle top mode off.
        final topChip = find.byKey(const ValueKey('danmaku-mode-top'));
        await tester.ensureVisible(topChip);
        await tester.tap(topChip);
        await tester.pump();
        expect(settings.danmakuSettings.allowTop, isFalse);

        // Add keyword.
        final keywordInput = find.byKey(
          const ValueKey('danmaku-keyword-input'),
        );
        await tester.ensureVisible(keywordInput);
        await tester.enterText(keywordInput, '剧透');
        final keywordAdd = find.byKey(const ValueKey('danmaku-keyword-add'));
        await tester.ensureVisible(keywordAdd);
        await tester.tap(keywordAdd);
        await tester.pump();
        expect(settings.danmakuSettings.blockedKeywords, ['剧透']);

        // Reject invalid regex with FormatException guard.
        final regexInput = find.byKey(const ValueKey('danmaku-regex-input'));
        await tester.ensureVisible(regexInput);
        await tester.enterText(regexInput, '[bad(');
        final regexAdd = find.byKey(const ValueKey('danmaku-regex-add'));
        await tester.ensureVisible(regexAdd);
        await tester.tap(regexAdd);
        await tester.pump();
        expect(find.text('正则表达式语法无效'), findsOneWidget);
        expect(settings.danmakuSettings.blockedRegexes, isEmpty);

        // Accept valid regex.
        await tester.ensureVisible(regexInput);
        await tester.enterText(regexInput, r'^刷屏\d+$');
        await tester.ensureVisible(regexAdd);
        await tester.tap(regexAdd);
        await tester.pump();
        expect(settings.danmakuSettings.blockedRegexes, [r'^刷屏\d+$']);

        // Verify persisted into store.
        final restored = AppSettings(store: store);
        await restored.restore();
        expect(restored.danmakuSettings.allowTop, isFalse);
        expect(restored.danmakuSettings.blockedKeywords, ['剧透']);
        expect(restored.danmakuSettings.blockedRegexes, [r'^刷屏\d+$']);
        restored.dispose();
      },
    );
  });

  group('PlayerPanel local resume & autoplay next transitions', () {
    testWidgets(
      'restores saved resume position via seek, shows restart toast, and supports restart',
      (tester) async {
        final store = MemoryPreferencesStore();
        final settings = AppSettings(store: store);
        addTearDown(settings.dispose);
        settings.saveResumePosition(
          'ep:101',
          const Duration(seconds: 42),
          duration: const Duration(minutes: 2),
        );

        final player = _PlaybackTestAdapter(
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
                source: 'ep1',
                resumeKey: 'ep:101',
                resolveResumePosition: (dur) =>
                    settings.resumePositionFor('ep:101', duration: dur),
                onSaveResumePosition: (pos, dur) =>
                    settings.saveResumePosition('ep:101', pos, duration: dur),
                onClearResumePosition: () =>
                    settings.clearResumePosition('ep:101'),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(player.seeks, [const Duration(seconds: 42)]);
        expect(
          find.byKey(const ValueKey('playback-resume-toast')),
          findsOneWidget,
        );
        expect(find.text('已续播至 0:42'), findsOneWidget);

        // Tap restart from beginning.
        await tester.tap(find.byKey(const ValueKey('playback-resume-restart')));
        await tester.pump();
        expect(player.seeks.last, Duration.zero);
        expect(
          find.byKey(const ValueKey('playback-resume-toast')),
          findsNothing,
        );
        expect(settings.resumePositionFor('ep:101'), isNull);
      },
    );

    testWidgets(
      'episode picker autoplay switch toggles AppSettings and PlayerPanel auto-advances with cancelable notice',
      (tester) async {
        final store = MemoryPreferencesStore();
        final settings = AppSettings(store: store);
        addTearDown(settings.dispose);

        final episodes = [
          Episode('第一话', 'ep1', id: 1),
          Episode('第二话', 'ep2', id: 2),
        ];
        final activeIndex = ValueNotifier<int>(0);
        addTearDown(activeIndex.dispose);

        // 1. Verify EpisodePickerSheet persists autoplay toggle.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showEpisodePickerSheet(
                    context,
                    listenable: Listenable.merge([activeIndex, settings]),
                    episodesBuilder: () => episodes,
                    activeIndexBuilder: () => activeIndex.value,
                    onSelect: (idx) => activeIndex.value = idx,
                    autoPlayNextBuilder: () => settings.autoPlayNextEpisode,
                    onToggleAutoPlayNext: settings.setAutoPlayNextEpisode,
                  ),
                  child: const Text('打开选集'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开选集'));
        await tester.pumpAndSettle();
        expect(find.text('自动连播'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('episode-autoplay-switch')));
        await tester.pump();
        expect(settings.autoPlayNextEpisode, isTrue);

        // Close episode picker sheet before mounting PlayerPanel test.
        Navigator.of(
          tester.element(find.byKey(const ValueKey('episode-autoplay-switch'))),
        ).pop();
        await tester.pumpAndSettle();

        // 2. Verify PlayerPanel completion triggers cancelable countdown, and Cancel stops advance.
        final player = _PlaybackTestAdapter(
          playing: true,
          duration: const Duration(seconds: 60),
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
        });
        final selected = <int>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PlayerPanel(
                player: player,
                source: 'ep1',
                episodes: episodes,
                activeEpisodeIndex: 0,
                autoPlayNext: true,
                autoplayCountdown: const Duration(seconds: 3),
                onSelectEpisode: selected.add,
              ),
            ),
          ),
        );
        await tester.pump();

        // Simulate playback reaching completion.
        player.emitPosition(const Duration(seconds: 60), playing: false);
        await tester.pump();
        expect(
          find.byKey(const ValueKey('autoplay-next-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('3s 后播放下一集：第二话'), findsOneWidget);

        // Cancel stops automatic advance.
        await tester.tap(find.byKey(const ValueKey('autoplay-next-cancel')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('autoplay-next-banner')),
          findsNothing,
        );
        await tester.pump(const Duration(seconds: 4));
        expect(selected, isEmpty);

        // Seeking back and reaching the end again triggers countdown and auto-advances after 3s.
        player.emitPosition(const Duration(seconds: 20), playing: true);
        await tester.pump();
        player.emitPosition(const Duration(seconds: 60), playing: false);
        await tester.pump();
        expect(
          find.byKey(const ValueKey('autoplay-next-banner')),
          findsOneWidget,
        );

        await tester.pump(const Duration(seconds: 3));
        expect(selected, [1]);
        expect(
          find.byKey(const ValueKey('autoplay-next-banner')),
          findsNothing,
        );
      },
    );

    testWidgets('does not autoplay next when looping is enabled', (
      tester,
    ) async {
      final player = _PlaybackTestAdapter(
        playing: true,
        duration: const Duration(seconds: 60),
      );
      await player.setLooping(true);
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });
      final selected = <int>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerPanel(
              player: player,
              source: 'ep1',
              episodes: [Episode('第一话', 'ep1'), Episode('第二话', 'ep2')],
              activeEpisodeIndex: 0,
              autoPlayNext: true,
              onSelectEpisode: selected.add,
            ),
          ),
        ),
      );
      await tester.pump();

      player.emitPosition(const Duration(seconds: 60), playing: false);
      await tester.pump(const Duration(seconds: 4));
      expect(find.byKey(const ValueKey('autoplay-next-banner')), findsNothing);
      expect(selected, isEmpty);
    });
  });
}
