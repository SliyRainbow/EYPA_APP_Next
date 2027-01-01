import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _CountingPreferencesStore implements PreferencesStore {
  String? _value;
  int writeCount = 0;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String json) async {
    writeCount++;
    _value = json;
  }
}

void main() {
  testWidgets(
    'saveReadingProgress and clearReadingProgress do not rebuild EypaApp or MaterialApp',
    (tester) async {
      final store = _CountingPreferencesStore();
      final deps = AppDependencies.create(demo: true, preferencesStore: store);
      addTearDown(deps.dispose);

      var globalSettingsNotifications = 0;
      var themeNotifications = 0;
      var readingProgressNotifications = 0;
      deps.settings.addListener(() => globalSettingsNotifications++);
      deps.settings.themeModeListenable.addListener(() => themeNotifications++);
      deps.settings.readingProgressListenable.addListener(
        () => readingProgressNotifications++,
      );

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      final initialMaterialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );

      deps.settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 42,
          chapterId: 101,
          scrollRatio: 0.35,
          updatedAt: DateTime.utc(2026, 10, 1, 12, 0),
        ),
      );
      await tester.pump();

      final afterSaveMaterialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(identical(afterSaveMaterialApp, initialMaterialApp), isTrue);
      expect(globalSettingsNotifications, 0);
      expect(themeNotifications, 0);
      expect(readingProgressNotifications, 1);

      deps.settings.clearReadingProgress(42);
      await tester.pump();

      final afterClearMaterialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(identical(afterClearMaterialApp, initialMaterialApp), isTrue);
      expect(globalSettingsNotifications, 0);
      expect(themeNotifications, 0);
      expect(readingProgressNotifications, 2);

      // Flush pending debounce timer before test completes.
      await deps.settings.flushPersistence();
      expect(store.writeCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'changing themeMode rebuilds MaterialApp immediately using cached ThemeData instances',
    (tester) async {
      final deps = AppDependencies.create(demo: true);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      final initialMaterialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(initialMaterialApp.themeMode, ThemeMode.system);

      deps.settings.setThemeMode(ThemeMode.dark);
      await tester.pump();

      final darkMaterialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(identical(darkMaterialApp, initialMaterialApp), isFalse);
      expect(darkMaterialApp.themeMode, ThemeMode.dark);
      expect(
        identical(darkMaterialApp.theme, initialMaterialApp.theme),
        isTrue,
      );
      expect(
        identical(darkMaterialApp.darkTheme, initialMaterialApp.darkTheme),
        isTrue,
      );

      deps.settings.setThemeMode(ThemeMode.light);
      await tester.pump();

      final lightMaterialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(lightMaterialApp.themeMode, ThemeMode.light);
      expect(
        identical(lightMaterialApp.theme, initialMaterialApp.theme),
        isTrue,
      );
      expect(
        identical(lightMaterialApp.darkTheme, initialMaterialApp.darkTheme),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'reading progress persistence is debounced and persists after debounce or explicit flush',
    () async {
      final store = _CountingPreferencesStore();
      final settings = AppSettings(
        store: store,
        persistDebounce: const Duration(milliseconds: 80),
      );
      addTearDown(settings.dispose);

      settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 7,
          chapterId: 10,
          scrollRatio: 0.25,
          updatedAt: DateTime.utc(2026, 10, 1, 10, 0),
        ),
      );
      settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 7,
          chapterId: 10,
          scrollRatio: 0.55,
          updatedAt: DateTime.utc(2026, 10, 1, 10, 1),
        ),
      );

      // Writes are debounced — nothing written synchronously yet.
      expect(store.writeCount, 0);
      expect(await store.read(), isNull);

      // Wait for debounce timer to fire.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(store.writeCount, 1);

      final restoredAfterDebounce = AppSettings(store: store);
      addTearDown(restoredAfterDebounce.dispose);
      await restoredAfterDebounce.restore();
      expect(restoredAfterDebounce.readingProgressFor(7)?.scrollRatio, 0.55);

      // Explicit flush persists immediately without waiting for debounce.
      settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 7,
          chapterId: 11,
          scrollRatio: 0.80,
          updatedAt: DateTime.utc(2026, 10, 1, 10, 2),
        ),
      );
      expect(store.writeCount, 1);
      await settings.flushPersistence();
      expect(store.writeCount, 2);

      final restoredAfterFlush = AppSettings(store: store);
      addTearDown(restoredAfterFlush.dispose);
      await restoredAfterFlush.restore();
      expect(restoredAfterFlush.readingProgressFor(7)?.chapterId, 11);
      expect(restoredAfterFlush.readingProgressFor(7)?.scrollRatio, 0.80);
    },
  );

  test(
    'disposing AppSettings immediately flushes pending reading progress',
    () async {
      final store = _CountingPreferencesStore();
      final settings = AppSettings(
        store: store,
        persistDebounce: const Duration(seconds: 10),
      );

      settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 99,
          chapterId: 200,
          scrollRatio: 0.72,
          updatedAt: DateTime.utc(2026, 10, 1, 11, 0),
        ),
      );
      expect(store.writeCount, 0);

      settings.dispose();
      expect(store.writeCount, 1);

      final restored = AppSettings(store: store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.readingProgressFor(99)?.chapterId, 200);
      expect(restored.readingProgressFor(99)?.scrollRatio, 0.72);
    },
  );

  testWidgets(
    'app lifecycle pause flushes pending reading progress to PreferencesStore',
    (tester) async {
      final store = _CountingPreferencesStore();
      final deps = AppDependencies.create(demo: true, preferencesStore: store);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      deps.settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 15,
          chapterId: 30,
          scrollRatio: 0.64,
          updatedAt: DateTime.utc(2026, 10, 1, 13, 0),
        ),
      );
      expect(store.writeCount, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(store.writeCount, 1);

      final restored = AppSettings(store: store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.readingProgressFor(15)?.chapterId, 30);
      expect(restored.readingProgressFor(15)?.scrollRatio, 0.64);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'app lifecycle pause and exit flush pending playback resume position to PreferencesStore',
    (tester) async {
      final store = _CountingPreferencesStore();
      final deps = AppDependencies.create(demo: true, preferencesStore: store);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      deps.settings.saveResumePosition(
        'ep:lifecycle',
        const Duration(seconds: 75),
        duration: const Duration(minutes: 5),
      );
      expect(store.writeCount, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(store.writeCount, 1);

      final restoredAfterPause = AppSettings(store: store);
      addTearDown(restoredAfterPause.dispose);
      await restoredAfterPause.restore();
      expect(
        restoredAfterPause.resumePositionFor(
          'ep:lifecycle',
          duration: const Duration(minutes: 5),
        ),
        const Duration(seconds: 75),
      );

      // Resume, record a new resume position, and verify detached flushes it.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      deps.settings.saveResumePosition(
        'ep:lifecycle',
        const Duration(seconds: 120),
        duration: const Duration(minutes: 5),
      );
      expect(store.writeCount, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
      await tester.pump();
      expect(store.writeCount, 2);

      // Resume, record another resume position, and verify EypaApp.dispose flushes it.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      deps.settings.saveResumePosition(
        'ep:lifecycle',
        const Duration(seconds: 180),
        duration: const Duration(minutes: 5),
      );
      expect(store.writeCount, 2);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(store.writeCount, 3);

      final restoredAfterExit = AppSettings(store: store);
      addTearDown(restoredAfterExit.dispose);
      await restoredAfterExit.restore();
      expect(
        restoredAfterExit.resumePositionFor(
          'ep:lifecycle',
          duration: const Duration(minutes: 5),
        ),
        const Duration(seconds: 180),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
