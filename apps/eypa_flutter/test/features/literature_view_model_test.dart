import 'dart:async';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/features/literature/literature_reader_view_model.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';
import '../support/literature_fixture.dart';

void main() {
  late Session session;
  late LiteratureFixture source;
  setUp(() {
    session = Session(AccountFixture(), MemoryTokenStore());
    source = LiteratureFixture();
  });
  tearDown(() {
    source.clear();
    session.dispose();
  });
  test(
    'a single chapter is fetched and displayed separately, with an independent retry',
    () async {
      var fail = true;
      source.handler = (_, id) async {
        if (fail) throw const ApiException('服务暂不可用');
        return literatureChapter(id);
      };
      final book = literatureBook(single: true);
      final model = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
      );
      addTearDown(model.dispose);
      await model.load();
      await Future<void>.delayed(Duration.zero);
      expect(model.error, isNull);
      expect(model.chapterError, '服务暂不可用');
      expect(model.resource.body, contains('作品简介'));
      fail = false;
      await model.loadInlineChapter();
      expect(model.inlineChapter!.body, contains('第一章的独立正文'));
      expect(model.chapterError, isNull);
    },
  );
  test(
    'multi-chapter detail does not download chapter bodies ahead of reading',
    () async {
      final book = literatureBook();
      final model = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
      );
      addTearDown(model.dispose);
      await model.load();
      expect(source.reads, isEmpty);
      expect(model.inlineChapter, isNull);
    },
  );
  test(
    'chapter changes discard old HTML immediately and ignore out-of-order responses',
    () async {
      final first = Completer<LiteratureChapter>(),
          second = Completer<LiteratureChapter>();
      source.handler = (_, id) => id == 11 ? first.future : second.future;
      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
      );
      addTearDown(model.dispose);
      final load = model.load();
      expect(identical(load, model.load()), isTrue);
      final newer = model.load(12);
      expect(model.chapter, isNull);
      second.complete(literatureChapter(12));
      await newer;
      first.complete(literatureChapter(11));
      await load;
      expect(model.chapter!.id, 12);
      expect(source.reads, [11, 12]);
    },
  );
  test(
    'failed navigation removes the preceding chapter, and retry reads only the selected chapter',
    () async {
      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
      );
      addTearDown(model.dispose);
      await model.load();
      source.handler = (_, _) async => throw const ApiException(
        '此内容受分级限制',
        statusCode: 403,
        businessCode: 40331,
      );
      await model.load(12);
      expect(model.chapter, isNull);
      expect(model.error, contains('分级限制'));
      source.handler = null;
      await model.load();
      expect(model.chapter!.id, 12);
      expect(source.reads, [11, 12, 12]);
    },
  );
  test(
    'an identity transition clears both inline and reader content before old requests complete',
    () async {
      await session.login('first', 'fixture');
      final gate = Completer<LiteratureChapter>();
      source.handler = (_, _) => gate.future;
      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
      );
      addTearDown(model.dispose);
      final loading = model.load();
      final book = literatureBook(single: true);
      final detail = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
      );
      addTearDown(detail.dispose);
      await detail.load();
      await session.logout();
      expect(model.chapter, isNull);
      expect(model.identityInvalid, isTrue);
      expect(detail.inlineChapter, isNull);
      gate.complete(literatureChapter(11));
      await loading;
      await Future<void>.delayed(Duration.zero);
      expect(model.chapter, isNull);
    },
  );

  test('scroll ratio clamping and timestamp merge resolve edge cases', () {
    expect(clampReadingScrollRatio(-0.5), 0.0);
    expect(clampReadingScrollRatio(-0.0), 0.0);
    expect(clampReadingScrollRatio(double.nan), 0.0);
    expect(clampReadingScrollRatio(double.infinity), 0.0);
    expect(clampReadingScrollRatio(double.negativeInfinity), 0.0);
    expect(clampReadingScrollRatio(1.75), 1.0);
    expect(clampReadingScrollRatio(0.42), 0.42);

    final older = LiteratureReadingProgress(
      articleId: 9,
      chapterId: 11,
      scrollRatio: 0.3,
      updatedAt: DateTime.utc(2026, 9, 27, 10),
    );
    final newer = LiteratureReadingProgress(
      articleId: 9,
      chapterId: 12,
      scrollRatio: 0.7,
      updatedAt: DateTime.utc(2026, 9, 27, 11),
    );
    expect(
      LiteratureReadingProgress.mergeLatest(local: newer, remote: older),
      newer,
    );
    expect(
      LiteratureReadingProgress.mergeLatest(local: older, remote: newer),
      newer,
    );
    expect(
      LiteratureReadingProgress.mergeLatest(local: older, remote: null),
      older,
    );
    expect(
      LiteratureReadingProgress.mergeLatest(local: null, remote: newer),
      newer,
    );
  });

  test(
    'AppSettings persists local reading progress and stays within 16 KB budget',
    () async {
      final store = MemoryPreferencesStore();
      final settings = AppSettings(store: store);
      addTearDown(settings.dispose);

      for (var i = 1; i <= 150; i++) {
        settings.saveReadingProgress(
          LiteratureReadingProgress(
            articleId: i,
            chapterId: i * 10,
            scrollRatio: 0.45,
            updatedAt: DateTime.utc(2026, 9, 27, 0, i),
          ),
        );
      }
      await settings.flushPersistence();
      final raw = await store.read();
      expect(raw, isNotNull);
      expect(raw!.length, lessThanOrEqualTo(16384));

      final restored = AppSettings(store: store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.readingProgressFor(150)?.chapterId, 1500);
      expect(restored.readingProgressFor(150)?.scrollRatio, 0.45);
      // Oldest entries beyond the 80-entry cap are evicted.
      expect(restored.readingProgressFor(1), isNull);
    },
  );

  test(
    'signed-in reader merges newer local progress and pushes it to server, or adopts newer remote progress',
    () async {
      await session.login('reader', 'fixture');
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);

      // Case 1: Local is newer than remote -> local wins and pushes to server.
      final localNewer = LiteratureReadingProgress(
        articleId: 9,
        chapterId: 12,
        scrollRatio: 0.62,
        updatedAt: DateTime.utc(2026, 9, 27, 12, 5),
      );
      settings.saveReadingProgress(localNewer);
      source.savedProgress = LiteratureReadingProgress(
        articleId: 9,
        chapterId: 11,
        scrollRatio: 0.2,
        updatedAt: DateTime.utc(2026, 9, 27, 12, 0),
      );

      final model1 = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
        settings: settings,
        restoreSavedProgress: true,
      );
      addTearDown(model1.dispose);
      await model1.load();
      await Future<void>.delayed(Duration.zero);

      expect(model1.chapter?.id, 12);
      expect(model1.pendingScrollRatio, 0.62);
      expect(source.progressFetches, [9]);
      expect(source.progressSaves.last.chapterId, 12);
      expect(source.progressSaves.last.scrollRatio, 0.62);

      // Case 2: Remote is newer than local -> remote wins and updates local.
      final remoteNewer = LiteratureReadingProgress(
        articleId: 9,
        chapterId: 11,
        scrollRatio: 0.88,
        updatedAt: DateTime.utc(2026, 9, 27, 13, 0),
      );
      source.savedProgress = remoteNewer;

      final model2 = LiteratureReaderViewModel(
        source,
        literatureBook(),
        12,
        session,
        settings: settings,
        restoreSavedProgress: true,
      );
      addTearDown(model2.dispose);
      await model2.load();
      expect(model2.chapter?.id, 11);
      expect(model2.pendingScrollRatio, 0.88);
      expect(settings.readingProgressFor(9), remoteNewer);
    },
  );

  test(
    'scroll updates are throttled, flushed on dispose, and silent on background errors',
    () async {
      await session.login('reader', 'fixture');
      source.saveHandler = (_) async => throw const ApiException('网络抖动');
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      var clock = DateTime.utc(2026, 9, 27, 12, 0, 0);

      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
        settings: settings,
        now: () => clock,
        syncThrottle: const Duration(seconds: 3),
      );
      await model.load();
      expect(model.error, isNull);
      final initialSaves = source.progressSaves.length;

      // Rapid scroll within throttle window does not immediately spam server.
      clock = clock.add(const Duration(seconds: 1));
      model.recordScrollRatio(0.25);
      model.recordScrollRatio(0.40);
      expect(source.progressSaves.length, initialSaves);

      // Dispose flushes the latest scroll ratio silently.
      clock = clock.add(const Duration(seconds: 1));
      model.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(source.progressSaves.length, initialSaves + 1);
      expect(source.progressSaves.last.scrollRatio, 0.40);
      expect(settings.readingProgressFor(9)?.scrollRatio, 0.40);
    },
  );

  test(
    'deleted saved chapter falls back cleanly to the first published chapter',
    () async {
      await session.login('reader', 'fixture');
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      source.savedProgress = LiteratureReadingProgress(
        articleId: 9,
        chapterId: 999, // Removed by author
        scrollRatio: 0.75,
        updatedAt: DateTime.utc(2026, 9, 27, 12),
      );

      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        999,
        session,
        settings: settings,
        restoreSavedProgress: true,
      );
      addTearDown(model.dispose);
      await model.load();
      expect(model.error, isNull);
      expect(model.chapter?.id, 11);
      expect(model.pendingScrollRatio, 0.0);
    },
  );

  test(
    'guest reading persists locally with zero unauthenticated API calls',
    () async {
      expect(session.isLoggedIn, isFalse);
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      var clock = DateTime.utc(2026, 9, 27, 12, 0);

      final reader = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
        settings: settings,
        now: () => clock,
      );
      await reader.load();
      clock = clock.add(const Duration(seconds: 5));
      reader.recordScrollRatio(0.55);
      reader.dispose();

      expect(source.progressFetches, isEmpty);
      expect(source.progressSaves, isEmpty);
      expect(settings.readingProgressFor(9)?.chapterId, 11);
      expect(settings.readingProgressFor(9)?.scrollRatio, 0.55);

      // Detail view model reads local progress with zero remote calls.
      final book = literatureBook();
      final detail = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
        settings: settings,
      );
      addTearDown(detail.dispose);
      await detail.load();
      await Future<void>.delayed(Duration.zero);
      expect(detail.readingProgress?.chapterId, 11);
      expect(detail.readingProgress?.scrollRatio, 0.55);
      expect(source.progressFetches, isEmpty);
      expect(source.progressSaves, isEmpty);
    },
  );

  test(
    'explicit chapter open calls readChapter immediately without waiting for remote reading progress',
    () async {
      await session.login('reader', 'fixture');
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      final blockedFetch = Completer<LiteratureReadingProgress?>();
      source.fetchHandler = (_) => blockedFetch.future;

      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        12,
        session,
        settings: settings,
        initialScrollRatio: 0.35,
        restoreSavedProgress: false,
      );
      addTearDown(model.dispose);

      await model.load();
      expect(source.progressFetches, isEmpty);
      expect(source.reads, [12]);
      expect(model.chapter?.id, 12);
      expect(model.pendingScrollRatio, 0.35);
      expect(model.error, isNull);
    },
  );

  test(
    'explicit chapter open with missing selected chapter falls back to first chapter without remote fetch',
    () async {
      await session.login('reader', 'fixture');
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      final blockedFetch = Completer<LiteratureReadingProgress?>();
      source.fetchHandler = (_) => blockedFetch.future;

      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        999,
        session,
        settings: settings,
        initialScrollRatio: 0.5,
        restoreSavedProgress: false,
      );
      addTearDown(model.dispose);

      await model.load();
      expect(source.progressFetches, isEmpty);
      expect(source.reads, [11]);
      expect(model.chapter?.id, 11);
      expect(model.pendingScrollRatio, 0.0);
      expect(model.error, isNull);
    },
  );

  test(
    'resume mode awaits remote progress fetch and merges before calling readChapter',
    () async {
      await session.login('reader', 'fixture');
      final settings = AppSettings(store: MemoryPreferencesStore());
      addTearDown(settings.dispose);
      settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 9,
          chapterId: 11,
          scrollRatio: 0.15,
          updatedAt: DateTime.utc(2026, 9, 27, 10, 0),
        ),
      );
      final remoteGate = Completer<LiteratureReadingProgress?>();
      source.fetchHandler = (_) => remoteGate.future;

      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
        settings: settings,
        restoreSavedProgress: true,
      );
      addTearDown(model.dispose);

      final loading = model.load();
      await Future<void>.delayed(Duration.zero);
      expect(source.progressFetches, [9]);
      expect(source.reads, isEmpty);

      remoteGate.complete(
        LiteratureReadingProgress(
          articleId: 9,
          chapterId: 12,
          scrollRatio: 0.72,
          updatedAt: DateTime.utc(2026, 9, 27, 11, 0),
        ),
      );
      await loading;
      expect(source.reads, [12]);
      expect(model.chapter?.id, 12);
      expect(model.pendingScrollRatio, 0.72);
    },
  );
}
