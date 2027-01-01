import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_router.dart';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/repositories/comment_repository.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_sheet.dart';
import 'package:eypa/features/literature/literature_chapter_tile.dart';
import 'package:eypa/features/literature/literature_reader_screen.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/literature_fixture.dart';
import '../support/ui_dependencies.dart';

class _RecordingCommentRepository extends DemoCommentRepository {
  final requestedWorkIds = <int>[];

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async {
    requestedWorkIds.add(id);
    if (page > 1) return PageSlice(const [], false);
    return PageSlice([
      Comment(101, '读者甲', '', '这一章写得太精彩了！', '刚刚', authorId: 21),
    ], false);
  }
}

Future<AppDependencies> openBook(
  WidgetTester tester,
  Resource book,
  LiteratureFixture chapters, {
  double scale = 1,
  Session? session,
  AppSettings? settings,
  CommentRepository? comments,
}) async {
  final deps = testDependencies(
    resources: LiteratureResources(book),
    literature: chapters,
    sessionOverride: session,
    settings: settings,
    comments: comments,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    deps.dispose();
  });
  final router = AppRouter(deps);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => router.resource(context, book),
              child: const Text('打开作品'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开作品'));
  await tester.pumpAndSettle();
  return deps;
}

void main() {
  testWidgets(
    'a single-chapter work with no introduction displays the actual chapter body',
    (tester) async {
      final source = LiteratureFixture();
      await openBook(tester, literatureBook(single: true, intro: ''), source);
      expect(
        find.textContaining('第一章的独立正文', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('暂无介绍'), findsNothing);
      expect(find.text('开始阅读'), findsNothing);
      expect(source.reads, [11]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'multi-chapter works show a directory and navigate bodies without stacking readers',
    (tester) async {
      final source = LiteratureFixture();
      await openBook(tester, literatureBook(), source);
      expect(find.text('目录 · 2 章'), findsOneWidget);
      expect(source.reads, isEmpty);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();
      expect(find.byType(LiteratureReaderScreen), findsOneWidget);
      expect(
        find.textContaining('第一章的独立正文', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('下一章'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('第二章的独立正文', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('第一章的独立正文', findRichText: true), findsNothing);
      await tester.tap(find.text('上一章'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('目录'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(LiteratureChapterTile, '第二章'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('第二章的独立正文', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(LiteratureReaderScreen), findsOneWidget);
      expect(source.reads, [11, 12, 11, 12]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed chapter leaves no old body and can be retried without reloading the work',
    (tester) async {
      var fail = true;
      final source = LiteratureFixture()
        ..handler = (_, id) async {
          if (id == 12 && fail) throw const ApiException('服务暂不可用，请稍后重试');
          return literatureChapter(id);
        };
      await openBook(tester, literatureBook(), source);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下一章'));
      await tester.pumpAndSettle();
      expect(find.text('服务暂不可用，请稍后重试'), findsOneWidget);
      expect(find.textContaining('第一章的独立正文', findRichText: true), findsNothing);
      fail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('第二章的独立正文', findRichText: true),
        findsOneWidget,
      );
      expect(source.reads, [11, 12, 12]);
    },
  );

  testWidgets(
    'directory and reader fit narrow large-text and short landscape views',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openBook(tester, literatureBook(), LiteratureFixture(), scale: 2);
      await tester.ensureVisible(find.text('开始阅读'));
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('目录'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(LiteratureChapterTile, '第二章'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('works without chapters show an explicit empty state', (
    tester,
  ) async {
    await openBook(
      tester,
      literatureBook(empty: true, intro: ''),
      LiteratureFixture(),
    );
    expect(find.text('暂无章节'), findsOneWidget);
    expect(find.text('开始阅读'), findsNothing);
  });

  testWidgets(
    'signed-in detail shows resume action for chapter 1 mid-chapter progress and restores scroll ratio',
    (tester) async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('reader', 'fixture');
      final longBody = List.generate(
        60,
        (i) => '<p>第 $i 段很长的正文内容，用于验证垂直滚动位置恢复功能。</p>',
      ).join();
      final source = LiteratureFixture()
        ..savedProgress = LiteratureReadingProgress(
          articleId: 9,
          chapterId: 11,
          scrollRatio: 0.5,
          updatedAt: DateTime.utc(2026, 9, 27, 12),
        )
        ..handler = (_, id) async => literatureChapter(id, body: longBody);

      await openBook(tester, literatureBook(), source, session: session);
      expect(
        find.byKey(const ValueKey('literature-resume-button')),
        findsOneWidget,
      );
      expect(find.textContaining('继续阅读 · 第 1 章 (50%)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('literature-resume-button')));
      await tester.pumpAndSettle();

      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView).last,
      );
      final controller = scrollView.controller!;
      expect(controller.position.maxScrollExtent, greaterThan(0));
      final restoredRatio =
          controller.offset / controller.position.maxScrollExtent;
      expect(restoredRatio, closeTo(0.5, 0.05));

      // Navigating manually to another chapter jumps to 0.
      await tester.tap(find.text('下一章'));
      await tester.pumpAndSettle();
      expect(controller.offset, 0.0);
    },
  );

  testWidgets(
    'guest saves scroll progress locally, sees resume action on return, and makes zero progress API calls',
    (tester) async {
      final settings = AppSettings(store: MemoryPreferencesStore());
      final longBody = List.generate(
        60,
        (i) => '<p>游客第 $i 段很长的正文内容，用于验证本地断点续读。</p>',
      ).join();
      final source = LiteratureFixture()
        ..handler = (_, id) async => literatureChapter(id, body: longBody);

      await openBook(tester, literatureBook(), source, settings: settings);
      expect(find.text('开始阅读'), findsOneWidget);

      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView).last,
      );
      final controller = scrollView.controller!;
      final targetOffset = controller.position.maxScrollExtent * 0.6;
      controller.jumpTo(targetOffset);
      await tester.pump();

      // Pop back to detail screen -> flushes local progress.
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(source.progressFetches, isEmpty);
      expect(source.progressSaves, isEmpty);
      expect(
        find.byKey(const ValueKey('literature-resume-button')),
        findsOneWidget,
      );
      expect(find.textContaining('继续阅读 · 第 1 章 (60%)'), findsOneWidget);
    },
  );

  testWidgets(
    'reader bottom bar comments button opens modal CommentsPanel for the work and preserves chapter and scroll position on close',
    (tester) async {
      final commentsRepo = _RecordingCommentRepository();
      final longBody = List.generate(
        60,
        (i) => '<p>第 $i 段正文，用于验证打开与关闭评论弹窗后保持阅读进度。</p>',
      ).join();
      final source = LiteratureFixture()
        ..handler = (_, id) async => literatureChapter(id, body: longBody);

      await openBook(tester, literatureBook(), source, comments: commentsRepo);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      // Switch to chapter 2 and scroll to mid-chapter.
      await tester.tap(find.text('下一章'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('literature-chapter-title')),
        findsOneWidget,
      );
      expect(find.text('第二章'), findsOneWidget);

      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView).last,
      );
      final controller = scrollView.controller!;
      expect(controller.position.maxScrollExtent, greaterThan(0));
      final savedOffset = controller.position.maxScrollExtent * 0.45;
      controller.jumpTo(savedOffset);
      await tester.pump();
      final readsBeforeComments = List<int>.from(source.reads);

      // Open comments from reader bottom bar.
      await tester.tap(
        find.byKey(const ValueKey('literature-toolbar-comments-button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(find.byType(CommentsPanel), findsOneWidget);
      expect(commentsRepo.requestedWorkIds, contains(9));
      expect(
        find.textContaining('这一章写得太精彩了！', findRichText: true),
        findsOneWidget,
      );

      // Close comments sheet and verify chapter + scroll position are preserved.
      await tester.tap(find.byTooltip('关闭评论'));
      await tester.pumpAndSettle();

      expect(find.byType(CommentsSheet), findsNothing);
      expect(find.byType(LiteratureReaderScreen), findsOneWidget);
      final reader = tester.widget<LiteratureReaderScreen>(
        find.byType(LiteratureReaderScreen),
      );
      expect(reader.model.chapterId, 12);
      expect(reader.model.chapter?.title, '第二章');
      expect(source.reads, readsBeforeComments);
      expect(controller.offset, closeTo(savedOffset, 1.0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'chapter-end footer comments button opens modal CommentsPanel for the work and preserves chapter and scroll position on close',
    (tester) async {
      final commentsRepo = _RecordingCommentRepository();
      final longBody = List.generate(
        40,
        (i) => '<p>第 $i 段正文，用于验证章末评论按钮打开弹窗并保持滚动位置。</p>',
      ).join();
      final source = LiteratureFixture()
        ..handler = (_, id) async => literatureChapter(id, body: longBody);

      await openBook(tester, literatureBook(), source, comments: commentsRepo);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView).last,
      );
      final controller = scrollView.controller!;
      expect(controller.position.maxScrollExtent, greaterThan(0));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();

      final savedOffset = controller.offset;
      final readsBeforeComments = List<int>.from(source.reads);

      final footerButton = find.byKey(
        const ValueKey('literature-footer-comments-button'),
      );
      expect(footerButton, findsOneWidget);
      await tester.tap(footerButton);
      await tester.pumpAndSettle();

      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(find.byType(CommentsPanel), findsOneWidget);
      expect(commentsRepo.requestedWorkIds, contains(9));
      expect(
        find.textContaining('这一章写得太精彩了！', findRichText: true),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('关闭评论'));
      await tester.pumpAndSettle();

      expect(find.byType(CommentsSheet), findsNothing);
      expect(find.byType(LiteratureReaderScreen), findsOneWidget);
      final reader = tester.widget<LiteratureReaderScreen>(
        find.byType(LiteratureReaderScreen),
      );
      expect(reader.model.chapterId, 11);
      expect(reader.model.chapter?.title, '第一章');
      expect(source.reads, readsBeforeComments);
      expect(controller.offset, closeTo(savedOffset, 1.0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selecting nightDark reader paper applies dark palette under light ThemeMode',
    (tester) async {
      final settings = AppSettings(store: MemoryPreferencesStore());
      settings.setThemeMode(ThemeMode.light);
      final source = LiteratureFixture();

      await openBook(tester, literatureBook(), source, settings: settings);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('阅读设置'));
      await tester.pumpAndSettle();

      expect(find.text('夜间深色'), findsOneWidget);
      await tester.tap(find.text('夜间深色'));
      await tester.pumpAndSettle();

      expect(settings.readerPaper, ReaderPaperPreset.nightDark);

      Navigator.of(tester.element(find.text('阅读排版设置'))).pop();
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(
        find.descendant(
          of: find.byType(LiteratureReaderScreen),
          matching: find.byType(Scaffold),
        ),
      );
      expect(scaffold.backgroundColor, const Color(0xFF181A1F));

      final appBar = tester.widget<AppBar>(
        find.descendant(
          of: find.byType(LiteratureReaderScreen),
          matching: find.byType(AppBar),
        ),
      );
      expect(appBar.backgroundColor, const Color(0xFF111318));
      expect(appBar.foregroundColor, const Color(0xFFE4E6EB));

      final chapterTitle = tester.widget<Text>(
        find.byKey(const ValueKey('literature-chapter-title')),
      );
      expect(chapterTitle.style?.color, const Color(0xFFE4E6EB));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TOC sort toggle reverses chapter order while preserving original chapter numbers',
    (tester) async {
      final source = LiteratureFixture();
      await openBook(tester, literatureBook(), source);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('目录'));
      await tester.pumpAndSettle();

      List<LiteratureChapterTile> visibleTiles() => tester
          .widgetList<LiteratureChapterTile>(find.byType(LiteratureChapterTile))
          .toList();

      final initialTiles = visibleTiles();
      expect(initialTiles.map((t) => t.chapter.id), [11, 12]);
      expect(initialTiles.map((t) => t.number), [1, 2]);

      await tester.tap(
        find.byKey(const ValueKey('literature-toc-sort-button')),
      );
      await tester.pumpAndSettle();

      final reversedTiles = visibleTiles();
      expect(reversedTiles.map((t) => t.chapter.id), [12, 11]);
      expect(reversedTiles.map((t) => t.number), [2, 1]);

      // Tapping again restores ascending order.
      await tester.tap(
        find.byKey(const ValueKey('literature-toc-sort-button')),
      );
      await tester.pumpAndSettle();

      final restoredTiles = visibleTiles();
      expect(restoredTiles.map((t) => t.chapter.id), [11, 12]);
      expect(restoredTiles.map((t) => t.number), [1, 2]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opening TOC on a later chapter auto-scrolls to the active chapter and keeps it visible after reversing',
    (tester) async {
      const totalChapters = 30;
      const activeChapterIndex = 23; // 1-based chapter 24
      const activeChapterId = 100 + activeChapterIndex;
      final chapters = List.generate(
        totalChapters,
        (i) => LiteratureChapterSummary(
          id: 100 + i,
          position: i,
          title: '第 ${i + 1} 章标题',
          wordCount: 1000,
        ),
      );
      final longBook = Resource(
        id: 9,
        title: '长篇示例作品',
        cover: '',
        author: '本地作者',
        authorId: 7,
        avatar: '',
        kind: ResourceKind.article,
        body: '<p>简介</p>',
        publicUrl: Uri.parse('https://next.example/literature/9'),
        literature: Literature(
          wordCount: totalChapters * 1000,
          readingMinutes: 60,
          chapters: chapters,
        ),
      );
      final source = LiteratureFixture()
        ..handler = (_, id) async {
          final index = id - 100;
          return LiteratureChapter(
            id: id,
            articleId: 9,
            position: index,
            title: '第 ${index + 1} 章标题',
            body: '<p>第 ${index + 1} 章正文。</p>',
            wordCount: 1000,
            previousId: index > 0 ? id - 1 : null,
            nextId: index < totalChapters - 1 ? id + 1 : null,
          );
        };
      final settings = AppSettings(store: MemoryPreferencesStore());
      settings.saveReadingProgress(
        LiteratureReadingProgress(
          articleId: 9,
          chapterId: activeChapterId,
          scrollRatio: 0.2,
          updatedAt: DateTime.utc(2026, 10, 1),
        ),
      );

      await openBook(tester, longBook, source, settings: settings);
      await tester.tap(find.byKey(const ValueKey('literature-resume-button')));
      await tester.pumpAndSettle();
      expect(find.text('第 24 章标题'), findsOneWidget);

      // Open TOC: active chapter 24 should be auto-scrolled into view.
      await tester.tap(find.byTooltip('目录'));
      await tester.pumpAndSettle();

      final activeTileFinder = find.widgetWithText(
        LiteratureChapterTile,
        '第 24 章标题',
      );
      expect(activeTileFinder, findsOneWidget);
      final activeTile = tester.widget<LiteratureChapterTile>(activeTileFinder);
      expect(activeTile.selected, isTrue);
      expect(activeTile.number, 24);

      final tocListView = tester.widget<ListView>(find.byType(ListView).last);
      expect(tocListView.controller?.offset ?? 0, greaterThan(0));

      // Toggle reverse order: active chapter 24 should still be visible with number 24.
      await tester.tap(
        find.byKey(const ValueKey('literature-toc-sort-button')),
      );
      await tester.pumpAndSettle();

      expect(activeTileFinder, findsOneWidget);
      final reversedActiveTile = tester.widget<LiteratureChapterTile>(
        activeTileFinder,
      );
      expect(reversedActiveTile.selected, isTrue);
      expect(reversedActiveTile.number, 24);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'typography and paper changes preserve ResourceBody state identity while updating style',
    (tester) async {
      final settings = AppSettings(store: MemoryPreferencesStore());
      final source = LiteratureFixture();

      await openBook(tester, literatureBook(), source, settings: settings);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      final bodyFinder = find.descendant(
        of: find.byType(LiteratureReaderScreen),
        matching: find.byType(ResourceBody),
      );
      expect(bodyFinder, findsOneWidget);
      expect(tester.widget<ResourceBody>(bodyFinder).key, const ValueKey(11));
      final initialState = tester.state(bodyFinder);

      settings.setReaderFontSize(22);
      await tester.pump();
      expect(identical(tester.state(bodyFinder), initialState), isTrue);
      expect(tester.widget<ResourceBody>(bodyFinder).textStyle?.fontSize, 22);

      settings.setReaderLineHeight(2.0);
      await tester.pump();
      expect(identical(tester.state(bodyFinder), initialState), isTrue);
      expect(tester.widget<ResourceBody>(bodyFinder).textStyle?.height, 2.0);

      settings.setReaderPaper(ReaderPaperPreset.warmPaper);
      await tester.pump();
      expect(identical(tester.state(bodyFinder), initialState), isTrue);
      expect(
        tester.widget<ResourceBody>(bodyFinder).textStyle?.color,
        const Color(0xFF2D2318),
      );

      // Navigating to another chapter creates a fresh ResourceBody state keyed by chapter ID.
      await tester.tap(find.text('下一章'));
      await tester.pumpAndSettle();
      expect(tester.widget<ResourceBody>(bodyFinder).key, const ValueKey(12));
      expect(identical(tester.state(bodyFinder), initialState), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unrelated AppSettings mutations trigger zero LiteratureReaderScreen rebuilds',
    (tester) async {
      final settings = AppSettings(store: MemoryPreferencesStore());
      final source = LiteratureFixture();

      await openBook(tester, literatureBook(), source, settings: settings);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();

      final rebuiltWidgets = <Widget>[];
      final previousCallback = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        rebuiltWidgets.add(element.widget);
        previousCallback?.call(element, builtOnce);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previousCallback);

      rebuiltWidgets.clear();

      settings.setDefaultDanmakuEnabled(false);
      settings.setAutoPlayVideo(true);
      settings.setAutoPlayNextEpisode(true);
      settings.setMusicRepeatMode(MusicRepeatMode.all);
      settings.setMusicShuffleEnabled(true);
      settings.recordRecentSearch('unrelated query');
      await tester.pump();

      expect(rebuiltWidgets, isEmpty);

      // Confirm reader preference updates still trigger a reader rebuild.
      settings.setReaderFontSize(20);
      await tester.pump();

      expect(rebuiltWidgets, isNotEmpty);
      expect(
        tester
            .widget<ResourceBody>(
              find.descendant(
                of: find.byType(LiteratureReaderScreen),
                matching: find.byType(ResourceBody),
              ),
            )
            .textStyle
            ?.fontSize,
        20,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
