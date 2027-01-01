import 'dart:async';
import 'dart:convert';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _CountingPreferencesStore implements PreferencesStore {
  String? _value;
  int writeCount = 0;
  final Completer<void> _firstWrite = Completer<void>();

  Future<void> get onFirstWrite => _firstWrite.future;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String json) async {
    writeCount++;
    _value = json;
    if (!_firstWrite.isCompleted) {
      _firstWrite.complete();
    }
  }
}

void main() {
  group('AppSettings debounced resume persistence', () {
    test(
      'repeated saveResumePosition calls coalesce into a single debounced write',
      () async {
        final store = _CountingPreferencesStore();
        final settings = AppSettings(
          store: store,
          persistDebounce: const Duration(milliseconds: 60),
        );
        addTearDown(settings.dispose);

        settings.saveResumePosition(
          'ep:1',
          const Duration(seconds: 15),
          duration: const Duration(seconds: 300),
        );
        settings.saveResumePosition(
          'ep:1',
          const Duration(seconds: 20),
          duration: const Duration(seconds: 300),
        );
        settings.saveResumePosition(
          'ep:1',
          const Duration(seconds: 25),
          duration: const Duration(seconds: 300),
        );

        // No synchronous disk write yet while debounce timer is pending.
        expect(store.writeCount, 0);
        expect(await store.read(), isNull);
        // In-memory state reflects the latest update immediately.
        expect(
          settings.resumePositionFor(
            'ep:1',
            duration: const Duration(seconds: 300),
          ),
          const Duration(seconds: 25),
        );

        await store.onFirstWrite.timeout(const Duration(seconds: 5));
        expect(store.writeCount, 1);

        final restored = AppSettings(store: store);
        addTearDown(restored.dispose);
        await restored.restore();
        expect(
          restored.resumePositionFor(
            'ep:1',
            duration: const Duration(seconds: 300),
          ),
          const Duration(seconds: 25),
        );
      },
    );

    test(
      'clearResumePosition is debounced and persists removal after debounce or flush',
      () async {
        final store = _CountingPreferencesStore();
        final settings = AppSettings(
          store: store,
          persistDebounce: const Duration(milliseconds: 60),
        );
        addTearDown(settings.dispose);

        settings.saveResumePosition(
          'ep:2',
          const Duration(seconds: 40),
          duration: const Duration(seconds: 300),
          immediate: true,
        );
        expect(store.writeCount, 1);

        settings.clearResumePosition('ep:2');
        expect(store.writeCount, 1);
        expect(
          settings.resumePositionFor(
            'ep:2',
            duration: const Duration(seconds: 300),
          ),
          isNull,
        );

        await settings.flushPersistence();
        expect(store.writeCount, 2);

        final restored = AppSettings(store: store);
        addTearDown(restored.dispose);
        await restored.restore();
        expect(
          restored.resumePositionFor(
            'ep:2',
            duration: const Duration(seconds: 300),
          ),
          isNull,
        );
      },
    );

    test(
      'flushPersistence immediately writes pending resume updates without waiting for debounce',
      () async {
        final store = _CountingPreferencesStore();
        final settings = AppSettings(
          store: store,
          persistDebounce: const Duration(seconds: 10),
        );
        addTearDown(settings.dispose);

        settings.saveResumePosition(
          'ep:3',
          const Duration(seconds: 90),
          duration: const Duration(seconds: 400),
        );
        expect(store.writeCount, 0);

        await settings.flushPersistence();
        expect(store.writeCount, 1);

        // Calling flushPersistence again when clean is a no-op.
        await settings.flushPersistence();
        expect(store.writeCount, 1);

        final restored = AppSettings(store: store);
        addTearDown(restored.dispose);
        await restored.restore();
        expect(
          restored.resumePositionFor(
            'ep:3',
            duration: const Duration(seconds: 400),
          ),
          const Duration(seconds: 90),
        );
      },
    );

    test(
      'dispose immediately flushes pending resume updates without waiting for debounce',
      () async {
        final store = _CountingPreferencesStore();
        final settings = AppSettings(
          store: store,
          persistDebounce: const Duration(seconds: 10),
        );

        settings.saveResumePosition(
          'ep:4',
          const Duration(seconds: 120),
          duration: const Duration(seconds: 500),
        );
        expect(store.writeCount, 0);

        settings.dispose();
        expect(store.writeCount, 1);

        final restored = AppSettings(store: store);
        addTearDown(restored.dispose);
        await restored.restore();
        expect(
          restored.resumePositionFor(
            'ep:4',
            duration: const Duration(seconds: 500),
          ),
          const Duration(seconds: 120),
        );
      },
    );

    test(
      '16KB payload cap evicts oldest entries cleanly and keeps reading progress order consistent across encodes',
      () async {
        final store = _CountingPreferencesStore();
        final settings = AppSettings(
          store: store,
          persistDebounce: const Duration(seconds: 10),
        );
        addTearDown(settings.dispose);

        // Populate 80 reading progress entries in non-chronological insertion order.
        for (var i = 1; i <= AppSettings.maxLocalReadingProgressEntries; i++) {
          final minuteOffset = i.isEven ? i * 2 : i;
          settings.saveReadingProgress(
            LiteratureReadingProgress(
              articleId: i,
              chapterId: 1000 + i,
              scrollRatio: 0.5,
              updatedAt: DateTime.utc(
                2026,
                1,
                1,
              ).add(Duration(minutes: minuteOffset)),
            ),
          );
        }

        // Populate many long-keyed resume entries to exceed the 16 KB cap.
        for (var i = 0; i < 180; i++) {
          final key = 'resource:very-long-episode-key-${'x' * 70}-$i';
          settings.saveResumePosition(
            key,
            Duration(seconds: 30 + i),
            duration: const Duration(seconds: 600),
          );
        }

        await settings.flushPersistence();
        final firstRaw = await store.read();
        expect(firstRaw, isNotNull);
        expect(firstRaw!.length, lessThanOrEqualTo(16000));

        final firstDecoded = jsonDecode(firstRaw) as Map<String, dynamic>;
        final firstResume =
            firstDecoded['playbackResume'] as Map<String, dynamic>;
        // Newest resume entry is retained while oldest entries were evicted.
        final newestResumeKey =
            'resource:very-long-episode-key-${'x' * 70}-179';
        final oldestResumeKey = 'resource:very-long-episode-key-${'x' * 70}-0';
        expect(firstResume.containsKey(newestResumeKey), isTrue);
        expect(firstResume.containsKey(oldestResumeKey), isFalse);

        // Verify reading progress entries are serialized in descending updatedAt order.
        final firstProgress =
            firstDecoded['literatureReadingProgress'] as Map<String, dynamic>;
        final timestamps = firstProgress.values
            .map(
              (entry) => DateTime.parse(
                (entry as Map<String, dynamic>)['updatedAt'] as String,
              ),
            )
            .toList();
        for (var i = 1; i < timestamps.length; i++) {
          expect(
            timestamps[i - 1].isBefore(timestamps[i]),
            isFalse,
            reason: 'reading progress should remain sorted newest-first',
          );
        }

        // Subsequent playback ticks reuse cached sorted reading progress cleanly.
        settings.saveResumePosition(
          newestResumeKey,
          const Duration(seconds: 250),
          duration: const Duration(seconds: 600),
        );
        await settings.flushPersistence();

        final secondRaw = await store.read();
        expect(secondRaw, isNotNull);
        expect(secondRaw!.length, lessThanOrEqualTo(16000));

        final restored = AppSettings(store: store);
        addTearDown(restored.dispose);
        await restored.restore();
        expect(
          restored.resumePositionFor(
            newestResumeKey,
            duration: const Duration(seconds: 600),
          ),
          const Duration(seconds: 250),
        );
        // Most recent reading progress entry (articleId 80, minuteOffset 160) survives.
        expect(restored.readingProgressFor(80)?.chapterId, 1080);
      },
    );
  });
}
