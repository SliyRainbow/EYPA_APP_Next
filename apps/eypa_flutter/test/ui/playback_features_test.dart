import 'dart:collection';

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/domain/models/danmaku_settings.dart';
import 'package:eypa/domain/models/playback_resume.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/playback/danmaku_control_pill.dart';
import 'package:eypa/features/playback/danmaku_list_sheet.dart';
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
    this._playing = false,
    this._position = Duration.zero,
    this.duration = const Duration(minutes: 2),
  });

  final List<Duration> seeks = [];
  final List<String> openedSources = [];
  bool _initialized = true;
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

class _CountingList<T> extends ListBase<T> {
  _CountingList(this._inner);

  final List<T> _inner;
  int whereCalls = 0;
  int elementReads = 0;

  @override
  int get length => _inner.length;

  @override
  set length(int value) => throw UnsupportedError('unmodifiable');

  @override
  T operator [](int index) {
    elementReads++;
    return _inner[index];
  }

  @override
  void operator []=(int index, T value) =>
      throw UnsupportedError('unmodifiable');

  @override
  Iterable<T> where(bool Function(T element) test) {
    whereCalls++;
    return super.where(test);
  }
}

class _UnrelatedNotifier extends ChangeNotifier {
  void ping() => notifyListeners();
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

    test(
      'compileFilter memoizes compiled filter per DanmakuSettings instance',
      () {
        const defaults = DanmakuSettings.defaults();
        expect(
          identical(defaults.compileFilter(), defaults.compileFilter()),
          isTrue,
        );

        final custom = DanmakuSettings(
          blockedKeywords: const ['剧透'],
          blockedRegexes: const [r'^刷屏\d+$'],
        );
        final first = custom.compileFilter();
        final second = custom.compileFilter();
        expect(identical(first, second), isTrue);

        final updated = custom.copyWith(allowTop: false);
        final updatedFilter = updated.compileFilter();
        expect(identical(first, updatedFilter), isFalse);
        expect(
          first.shouldDisplay(
            const VideoDanmakuItem(text: '顶部弹幕', timeSeconds: 1, mode: 1),
          ),
          isTrue,
        );
        expect(
          updatedFilter.shouldDisplay(
            const VideoDanmakuItem(text: '顶部弹幕', timeSeconds: 1, mode: 1),
          ),
          isFalse,
        );
      },
    );

    test('validateRegex preserves exact localized error messages', () {
      expect(DanmakuSettings.validateRegex('   '), '请输入正则表达式');
      expect(
        DanmakuSettings.validateRegex(
          'a' * (DanmakuSettings.maxRegexLength + 1),
        ),
        '正则表达式长度不能超过 ${DanmakuSettings.maxRegexLength} 个字符',
      );
      expect(DanmakuSettings.validateRegex(r'(a+)+$'), '正则表达式包含嵌套重复量词，可能影响性能');
      expect(DanmakuSettings.validateRegex('[unclosed('), '正则表达式语法无效');
      expect(DanmakuSettings.validateRegex(r'  ^正常\d+$  '), isNull);
    });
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
        await first.flushPersistence();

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
      'DanmakuOverlay memoizes filtering and colors across ticks, invalidates on updates, and isolates RepaintBoundary',
      (tester) async {
        final player = _PlaybackTestAdapter(
          position: const Duration(seconds: 10),
        );
        final unrelated = _UnrelatedNotifier();
        final initialItems = _CountingList<VideoDanmakuItem>(const [
          VideoDanmakuItem(
            text: '彩色正常弹幕',
            timeSeconds: 9.0,
            colorHex: '#FF8A80',
            mode: 0,
          ),
          VideoDanmakuItem(
            text: '刷屏123',
            timeSeconds: 9.2,
            colorHex: '#80D8FF',
            mode: 0,
          ),
          VideoDanmakuItem(
            text: '顶部正常弹幕',
            timeSeconds: 9.5,
            colorHex: '#FFD54F',
            mode: 1,
          ),
        ]);
        final itemsNotifier = ValueNotifier<List<VideoDanmakuItem>>(
          initialItems,
        );
        var currentSettings = DanmakuSettings(
          opacity: 0.75,
          blockedRegexes: const [r'^刷屏\d+$'],
        );
        final settingsNotifier = ValueNotifier<DanmakuSettings>(
          currentSettings,
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
          unrelated.dispose();
          itemsNotifier.dispose();
          settingsNotifier.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 225,
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    itemsNotifier,
                    settingsNotifier,
                    unrelated,
                  ]),
                  builder: (context, _) => DanmakuOverlay(
                    player: player,
                    items: itemsNotifier.value,
                    settings: DanmakuSettings(
                      opacity: settingsNotifier.value.opacity,
                      speed: settingsNotifier.value.speed,
                      fontSize: settingsNotifier.value.fontSize,
                      displayArea: settingsNotifier.value.displayArea,
                      allowScroll: settingsNotifier.value.allowScroll,
                      allowTop: settingsNotifier.value.allowTop,
                      allowBottom: settingsNotifier.value.allowBottom,
                      blockedKeywords: settingsNotifier.value.blockedKeywords,
                      blockedRegexes: settingsNotifier.value.blockedRegexes,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Scanned once on initState.
        expect(initialItems.elementReads, initialItems.length);
        expect(find.text('彩色正常弹幕'), findsOneWidget);
        expect(find.text('刷屏123'), findsNothing);
        expect(find.text('顶部正常弹幕'), findsOneWidget);

        // Pre-parsed color with settings.opacity applied.
        final initialText = tester.widget<Text>(find.text('彩色正常弹幕'));
        expect(
          initialText.style?.color?.toARGB32(),
          const Color(0xFFFF8A80).withValues(alpha: 0.75).toARGB32(),
        );

        // RepaintBoundary wraps ClipRect(child: Stack(...)) inside DanmakuOverlay.
        final overlayFinder = find.byType(DanmakuOverlay);
        final repaintBoundaryFinder = find.descendant(
          of: overlayFinder,
          matching: find.byType(RepaintBoundary),
        );
        expect(repaintBoundaryFinder, findsOneWidget);
        final clipRectFinder = find.descendant(
          of: repaintBoundaryFinder,
          matching: find.byType(ClipRect),
        );
        expect(clipRectFinder, findsOneWidget);
        expect(
          find.descendant(of: clipRectFinder, matching: find.byType(Stack)),
          findsOneWidget,
        );

        // Playback ticks must not rescan widget.items.
        for (final ms in [10100, 10500, 11000, 11500]) {
          player.emitPosition(Duration(milliseconds: ms));
          await tester.pump();
        }
        expect(initialItems.elementReads, initialItems.length);

        // Unrelated parent rebuild with identical items & equal settings must not rescan.
        unrelated.ping();
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length);

        // Positioned children carry stable ValueKeys.
        final positionedWidgets = tester
            .widgetList<Positioned>(
              find.descendant(
                of: overlayFinder,
                matching: find.byType(Positioned),
              ),
            )
            .toList();
        expect(positionedWidgets, hasLength(2));
        expect(positionedWidgets.map((w) => w.key).toList(), const [
          ValueKey<int>(0),
          ValueKey<int>(1),
        ]);

        // Display-only slider updates (fontSize, speed, displayArea, opacity)
        // must not rescan widget.items while still updating rendered styling.
        currentSettings = currentSettings.copyWith(fontSize: 18.0);
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length);
        expect(tester.widget<Text>(find.text('彩色正常弹幕')).style?.fontSize, 18.0);

        currentSettings = currentSettings.copyWith(speed: 1.5);
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length);

        currentSettings = currentSettings.copyWith(displayArea: 0.5);
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length);

        currentSettings = currentSettings.copyWith(opacity: 0.4);
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length);
        final opacityOnlyText = tester.widget<Text>(find.text('彩色正常弹幕'));
        expect(
          opacityOnlyText.style?.color?.toARGB32(),
          const Color(0xFFFF8A80).withValues(alpha: 0.4).toARGB32(),
        );
        expect(
          opacityOnlyText.style?.shadows?.first.color.toARGB32(),
          Colors.black.withValues(alpha: 0.87 * 0.4).toARGB32(),
        );

        // Updating filter rules invalidates cache once and updates filtering & color opacity.
        currentSettings = currentSettings.copyWith(
          opacity: 0.5,
          allowTop: false,
        );
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length * 2);
        expect(find.text('顶部正常弹幕'), findsNothing);
        expect(find.text('彩色正常弹幕'), findsOneWidget);
        final updatedColorText = tester.widget<Text>(find.text('彩色正常弹幕'));
        expect(
          updatedColorText.style?.color?.toARGB32(),
          const Color(0xFFFF8A80).withValues(alpha: 0.5).toARGB32(),
        );

        // Updating blockedKeywords also invalidates the filter cache immediately.
        currentSettings = currentSettings.copyWith(blockedKeywords: ['彩色']);
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length * 3);
        expect(find.text('彩色正常弹幕'), findsNothing);

        // Clearing blockedKeywords and updating blockedRegexes invalidates again.
        currentSettings = currentSettings.copyWith(
          blockedKeywords: const [],
          blockedRegexes: const [r'^刷屏\d+$', r'^不存在$'],
        );
        settingsNotifier.value = currentSettings;
        await tester.pump();
        expect(initialItems.elementReads, initialItems.length * 4);
        expect(find.text('彩色正常弹幕'), findsOneWidget);

        // Replacing items reference invalidates cache and scans the new list once.
        final updatedItems = _CountingList<VideoDanmakuItem>(const [
          VideoDanmakuItem(
            text: '彩色正常弹幕',
            timeSeconds: 9.0,
            colorHex: '#FF8A80',
            mode: 0,
          ),
          VideoDanmakuItem(
            text: '刷屏999',
            timeSeconds: 11.2,
            colorHex: '#80D8FF',
            mode: 0,
          ),
          VideoDanmakuItem(
            text: '新增绿幕弹幕',
            timeSeconds: 11.3,
            colorHex: '#B9F6CA',
            mode: 0,
          ),
        ]);
        itemsNotifier.value = updatedItems;
        await tester.pump();
        expect(updatedItems.elementReads, updatedItems.length);
        expect(find.text('刷屏999'), findsNothing);
        expect(find.text('新增绿幕弹幕'), findsOneWidget);
        final newColorText = tester.widget<Text>(find.text('新增绿幕弹幕'));
        expect(
          newColorText.style?.color?.toARGB32(),
          const Color(0xFFB9F6CA).withValues(alpha: 0.5).toARGB32(),
        );

        // Subsequent playback ticks do not rescan updatedItems.
        player.emitPosition(const Duration(milliseconds: 11800));
        await tester.pump();
        expect(updatedItems.elementReads, updatedItems.length);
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
        await tester.pump(AppSettings.defaultPersistDebounce);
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

  group('DanmakuListSheet & DanmakuControlPill list trigger', () {
    test(
      'formatDanmakuTimestamp formats MM:SS, HH:MM:SS, and invalid values',
      () {
        expect(formatDanmakuTimestamp(0), '00:00');
        expect(formatDanmakuTimestamp(-12.5), '00:00');
        expect(formatDanmakuTimestamp(double.nan), '00:00');
        expect(formatDanmakuTimestamp(double.infinity), '00:00');
        expect(formatDanmakuTimestamp(5.9), '00:05');
        expect(formatDanmakuTimestamp(65.4), '01:05');
        expect(formatDanmakuTimestamp(3599), '59:59');
        expect(formatDanmakuTimestamp(3600), '01:00:00');
        expect(formatDanmakuTimestamp(3661.8), '01:01:01');
      },
    );

    test(
      'clampDanmakuSeekPosition clamps between zero and positive duration',
      () {
        expect(
          clampDanmakuSeekPosition(
            const Duration(seconds: -5),
            const Duration(minutes: 2),
          ),
          Duration.zero,
        );
        expect(
          clampDanmakuSeekPosition(
            const Duration(seconds: 45),
            const Duration(minutes: 2),
          ),
          const Duration(seconds: 45),
        );
        expect(
          clampDanmakuSeekPosition(
            const Duration(minutes: 5),
            const Duration(minutes: 2),
          ),
          const Duration(minutes: 2),
        );
        expect(
          clampDanmakuSeekPosition(const Duration(seconds: 90), Duration.zero),
          const Duration(seconds: 90),
        );
      },
    );

    testWidgets(
      'filters by mode, keyword, and regex, reacts to updates, and seeks + closes on tap',
      (tester) async {
        final itemsNotifier = ValueNotifier<List<VideoDanmakuItem>>(const [
          VideoDanmakuItem(
            messageId: '1',
            text: '开头好听',
            timeSeconds: 12.5,
            mode: 0,
          ),
          VideoDanmakuItem(
            messageId: '2',
            text: '顶部弹幕被屏蔽',
            timeSeconds: 30,
            mode: 1,
          ),
          VideoDanmakuItem(
            messageId: '3',
            text: '前方剧透预警',
            timeSeconds: 45,
            mode: 0,
          ),
          VideoDanmakuItem(
            messageId: '4',
            text: '刷屏999',
            timeSeconds: 60,
            mode: 0,
          ),
          VideoDanmakuItem(
            messageId: '5',
            text: '超长视频高能名场面',
            timeSeconds: 3661,
            mode: 2,
          ),
        ]);
        addTearDown(itemsNotifier.dispose);

        final settingsNotifier = ValueNotifier<DanmakuSettings>(
          DanmakuSettings(
            allowTop: false,
            blockedKeywords: const ['剧透'],
            blockedRegexes: const [r'^刷屏\d+$'],
          ),
        );
        addTearDown(settingsNotifier.dispose);

        final player = _PlaybackTestAdapter(
          duration: const Duration(minutes: 2),
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
        });
        final sought = <Duration>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showDanmakuListSheet(
                    context,
                    listenable: Listenable.merge([
                      itemsNotifier,
                      settingsNotifier,
                    ]),
                    itemsBuilder: () => itemsNotifier.value,
                    settingsBuilder: () => settingsNotifier.value,
                    onSeek: (target) {
                      final clamped = clampDanmakuSeekPosition(
                        target,
                        player.duration,
                      );
                      sought.add(clamped);
                      player.seek(clamped);
                    },
                  ),
                  child: const Text('打开弹幕列表'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开弹幕列表'));
        await tester.pumpAndSettle();

        expect(find.text('弹幕列表'), findsOneWidget);
        expect(find.text('共 2 条'), findsOneWidget);
        expect(find.text('已屏蔽 3 条'), findsOneWidget);
        expect(find.text('00:12'), findsOneWidget);
        expect(find.text('开头好听'), findsOneWidget);
        expect(find.text('01:01:01'), findsOneWidget);
        expect(find.text('超长视频高能名场面'), findsOneWidget);
        expect(find.text('顶部弹幕被屏蔽'), findsNothing);
        expect(find.text('前方剧透预警'), findsNothing);
        expect(find.text('刷屏999'), findsNothing);

        // Live update while sheet is open updates filtered list reactively.
        itemsNotifier.value = [
          ...itemsNotifier.value,
          const VideoDanmakuItem(
            messageId: '6',
            text: '新增弹幕',
            timeSeconds: 75,
            mode: 0,
          ),
        ];
        await tester.pump();
        expect(find.text('共 3 条'), findsOneWidget);
        expect(find.text('01:15'), findsOneWidget);
        expect(find.text('新增弹幕'), findsOneWidget);

        // Tapping an item beyond player.duration clamps to duration and closes sheet.
        await tester.tap(find.text('超长视频高能名场面'));
        await tester.pumpAndSettle();

        expect(sought, [const Duration(minutes: 2)]);
        expect(player.seeks, [const Duration(minutes: 2)]);
        expect(find.text('弹幕列表'), findsNothing);
      },
    );

    testWidgets(
      'renders distinct empty states for empty list vs all filtered',
      (tester) async {
        final itemsNotifier = ValueNotifier<List<VideoDanmakuItem>>(const []);
        final settingsNotifier = ValueNotifier<DanmakuSettings>(
          const DanmakuSettings.defaults(),
        );
        addTearDown(itemsNotifier.dispose);
        addTearDown(settingsNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showDanmakuListSheet(
                    context,
                    listenable: Listenable.merge([
                      itemsNotifier,
                      settingsNotifier,
                    ]),
                    itemsBuilder: () => itemsNotifier.value,
                    settingsBuilder: () => settingsNotifier.value,
                    onSeek: (_) {},
                  ),
                  child: const Text('打开空列表'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开空列表'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('danmaku-list-empty')),
          findsOneWidget,
        );
        expect(find.text('共 0 条'), findsOneWidget);
        expect(find.text('当前暂无弹幕'), findsOneWidget);

        // Populate with items that are all blocked by shield rules.
        itemsNotifier.value = const [
          VideoDanmakuItem(text: '剧透内容', timeSeconds: 10),
        ];
        settingsNotifier.value = DanmakuSettings(blockedKeywords: const ['剧透']);
        await tester.pump();

        expect(
          find.byKey(const ValueKey('danmaku-list-empty')),
          findsOneWidget,
        );
        expect(find.text('共 0 条'), findsOneWidget);
        expect(find.text('已屏蔽 1 条'), findsOneWidget);
        expect(find.text('当前弹幕已被屏蔽规则过滤'), findsOneWidget);
      },
    );

    testWidgets(
      'skips re-filtering when unrelated listenable or AppSettings updates notify',
      (tester) async {
        final initialItems = _CountingList<VideoDanmakuItem>(const [
          VideoDanmakuItem(messageId: '1', text: '正常弹幕', timeSeconds: 5),
          VideoDanmakuItem(messageId: '2', text: '前方剧透预警', timeSeconds: 10),
        ]);
        final itemsNotifier = ValueNotifier<List<VideoDanmakuItem>>(
          initialItems,
        );
        final appSettings = AppSettings(store: MemoryPreferencesStore());
        final unrelated = _UnrelatedNotifier();
        addTearDown(itemsNotifier.dispose);
        addTearDown(appSettings.dispose);
        addTearDown(unrelated.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showDanmakuListSheet(
                    context,
                    listenable: Listenable.merge([
                      itemsNotifier,
                      appSettings,
                      unrelated,
                    ]),
                    itemsBuilder: () => itemsNotifier.value,
                    settingsBuilder: () => appSettings.danmakuSettings,
                    onSeek: (_) {},
                  ),
                  child: const Text('打开缓存列表'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开缓存列表'));
        await tester.pumpAndSettle();

        expect(initialItems.whereCalls, 1);
        expect(find.text('共 2 条'), findsOneWidget);

        // Unrelated AppSettings and merged listenable notifications must not rescan.
        appSettings.setAutoPlayNextEpisode(true);
        unrelated.ping();
        await tester.pump();
        expect(initialItems.whereCalls, 1);
        expect(find.text('共 2 条'), findsOneWidget);

        // Changing danmakuSettings triggers a rescan and updates counts.
        appSettings.setDanmakuSettings(
          DanmakuSettings(blockedKeywords: const ['剧透']),
        );
        await tester.pump();
        expect(initialItems.whereCalls, 2);
        expect(find.text('共 1 条'), findsOneWidget);
        expect(find.text('已屏蔽 1 条'), findsOneWidget);

        // Replacing itemsNotifier value with a new list scans the new list once.
        final updatedItems = _CountingList<VideoDanmakuItem>(const [
          VideoDanmakuItem(messageId: '1', text: '正常弹幕', timeSeconds: 5),
          VideoDanmakuItem(messageId: '2', text: '前方剧透预警', timeSeconds: 10),
          VideoDanmakuItem(messageId: '3', text: '新增弹幕', timeSeconds: 15),
        ]);
        itemsNotifier.value = updatedItems;
        await tester.pump();
        expect(updatedItems.whereCalls, 1);
        expect(find.text('共 2 条'), findsOneWidget);
        expect(find.text('已屏蔽 1 条'), findsOneWidget);
      },
    );

    testWidgets(
      'DanmakuControlPill narrow-width layout renders without overflow and triggers onOpenList',
      (tester) async {
        var listOpened = 0;

        for (final width in [220.0, 150.0, 110.0, 80.0]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    child: DanmakuControlPill(
                      enabled: true,
                      onToggle: () {},
                      onCompose: () {},
                      onOpenList: () => listOpened++,
                      onSettings: () {},
                      listKey: const ValueKey('narrow-danmaku-list'),
                      settingsKey: const ValueKey('narrow-danmaku-settings'),
                      composeMinWidth: 92,
                      composeMaxWidth: 136,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        // Portrait 320px row with TabBar + DanmakuControlPill does not overflow.
        await tester.pumpWidget(
          MaterialApp(
            home: DefaultTabController(
              length: 2,
              child: Scaffold(
                body: SizedBox(
                  width: 320,
                  child: Row(
                    children: [
                      const Expanded(
                        child: TabBar(
                          isScrollable: true,
                          tabAlignment: TabAlignment.start,
                          tabs: [
                            Tab(text: '简介'),
                            Tab(text: '评论 128'),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: DanmakuControlPill(
                          enabled: true,
                          onToggle: () {},
                          onCompose: () {},
                          onOpenList: () => listOpened++,
                          onSettings: () {},
                          listKey: const ValueKey('tabbar-danmaku-list'),
                          settingsKey: const ValueKey(
                            'tabbar-danmaku-settings',
                          ),
                          composeMinWidth: 92,
                          composeMaxWidth: 136,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('tabbar-danmaku-list')));
        await tester.pump();
        expect(listOpened, 1);
      },
    );

    testWidgets('PlayerPanel forwards fullscreen danmaku list button tap', (
      tester,
    ) async {
      final player = _PlaybackTestAdapter(
        playing: false,
        duration: const Duration(minutes: 2),
      );
      addTearDown(() {
        if (!player.disposed) player.dispose();
      });
      var listOpened = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 450,
              child: PlayerPanel(
                player: player,
                source: 'ep1',
                danmakuEnabled: true,
                onToggleDanmaku: () {},
                onComposeDanmaku: () {},
                onOpenDanmakuList: () => listOpened++,
                onOpenDanmakuSettings: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();

      final fsListButton = find.byKey(
        const ValueKey('fullscreen-danmaku-list'),
      );
      expect(fsListButton, findsOneWidget);
      await tester.tap(fsListButton);
      await tester.pump();
      expect(listOpened, 1);

      // Exit fullscreen cleanly.
      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();
    });
  });
}
