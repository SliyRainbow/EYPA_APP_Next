import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_router.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/next_literature_repository.dart';
import 'package:eypa/data/next/resource_mapper.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/literature/literature_chapter_tile.dart';
import 'package:eypa/features/literature/literature_reader_screen.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import '../test/support/next_fixture.dart';
import '../test/support/ui_dependencies.dart';
import 'support/oled_test_stage.dart';
import 'support/public_literature.dart';

Future<void> showLibrary(
  WidgetTester tester,
  AppDependencies deps,
  List<Resource> books,
) async {
  final router = AppRouter(deps);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark().copyWith(scaffoldBackgroundColor: Colors.black),
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final book in books)
                  FilledButton(
                    onPressed: () => router.resource(context, book),
                    child: Text('打开 ${book.title}'),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'device: single-chapter HTML, multi-chapter directory, paging and navigation',
    (tester) async {
      Map<String, dynamic> bookJson(int id) => {
        ...nextCard(id, type: 'LITERATURE'),
        'cover': null,
        'title': id == 1 ? '本机单章作品' : '本机多章作品',
        'bodyHtml': '',
        'content': {
          'kind': 'LITERATURE',
          'wordCount': 200,
          'readingMinutes': 1,
          'chapters': [
            {
              'id': '${id * 10 + 1}',
              'position': 0,
              'title': '第一章',
              'wordCount': 100,
            },
            if (id == 2)
              {'id': '22', 'position': 1, 'title': '第二章', 'wordCount': 100},
          ],
        },
      };
      final chapterReads = <int>[];
      final fixture = NextFixture((request) {
        final parts = request.url.pathSegments;
        if (parts.contains('chapters')) {
          final chapter = int.parse(parts.last), article = int.parse(parts[4]);
          chapterReads.add(chapter);
          return {
            'id': '$chapter',
            'articleId': '$article',
            'position': chapter == 22 ? 1 : 0,
            'title': chapter == 22 ? '第二章' : '第一章',
            'wordCount': 100,
            'bodyHtml':
                '<h2>本机正文段落</h2><p>${article == 1
                    ? '单章正文已经显示。'
                    : chapter == 21
                    ? '多章的首章正文。'
                    : '多章的第二章正文。'}</p>',
            'previousChapterId': chapter == 22 ? '21' : null,
            'nextChapterId': chapter == 21 ? '22' : null,
          };
        }
        if (parts.length == 5 && parts[3] == 'articles') {
          return bookJson(int.parse(parts.last));
        }
        return <Object>[];
      });
      final literature = NextLiteratureRepository(fixture.client);
      final deps = testDependencies(
        resources: NextResourceRepository(fixture.client),
        literature: literature,
        sessionOverride: fixture.session,
      );
      final books = [
        for (final id in [1, 2])
          decodeResource(bookJson(id), fixture.api.baseUri),
      ];
      try {
        await showLibrary(tester, deps, books);
        await tester.tap(find.text('打开 本机单章作品'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('单章正文已经显示', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('暂无介绍'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开 本机多章作品'));
        await tester.pumpAndSettle();
        expect(chapterReads, [11]);
        await tester.tap(find.text('开始阅读'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('多章的首章正文', findRichText: true),
          findsOneWidget,
        );
        await tester.tap(find.text('下一章'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('多章的第二章正文', findRichText: true),
          findsOneWidget,
        );
        await tester.tap(find.text('上一章'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('目录'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(LiteratureChapterTile, '第二章'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('多章的第二章正文', findRichText: true),
          findsOneWidget,
        );
        expect(find.byType(LiteratureReaderScreen), findsOneWidget);
        expect(chapterReads, [11, 21, 22, 21, 22]);
        expect(tester.takeException(), isNull);
      } finally {
        await clearToOledBlack(tester);
        deps.dispose();
        fixture.api.close();
      }
    },
  );

  testWidgets(
    'device: anonymous public literature body renders with the actual NEXT chapter API',
    (tester) async {
      // No restore/login: platform credentials are never read by this opt-in test.
      final oled = OledStageController('拉取线上公开文学章节');
      final deps = AppDependencies.create();
      try {
        final sample = await pumpWithOledGuard(
          tester,
          oled,
          '拉取线上公开文学章节',
          () => publicLiterature(deps.resources, deps.literature!),
        );
        await showLibrary(tester, deps, [sample.book]);
        await tester.tap(find.text('打开 ${sample.book.title}'));
        final end = DateTime.now().add(const Duration(seconds: 60));
        while (true) {
          await tester.pump(const Duration(milliseconds: 100));
          final screen = tester.widget<ResourceDetailScreen>(
            find.byType(ResourceDetailScreen),
          );
          if (!screen.model.loading && !screen.model.chapterLoading) {
            expect(screen.model.error, isNull);
            expect(screen.model.chapterError, isNull);
            break;
          }
          if (DateTime.now().isAfter(end)) {
            throw StateError('Public literature detail timed out');
          }
        }
        if (sample.book.literature!.chapters.length == 1) {
          final screen = tester.widget<ResourceDetailScreen>(
            find.byType(ResourceDetailScreen),
          );
          expect(screen.model.inlineChapter!.body, isNotEmpty);
          final target = find.byKey(
            ValueKey('inline-chapter-${sample.chapter.id}'),
          );
          if (target.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              target,
              400,
              scrollable: find.byType(Scrollable).first,
              maxScrolls: 60,
            );
          }
          await tester.ensureVisible(target);
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.widget<ResourceBody>(target).content, isNotEmpty);
          expect(
            tester
                .widgetList<RichText>(
                  find.descendant(
                    of: target,
                    matching: find.byWidgetPredicate(
                      (widget) => widget is RichText,
                    ),
                  ),
                )
                .any((widget) => widget.text.toPlainText().trim().isNotEmpty),
            isTrue,
          );
        } else {
          final start = find.text('开始阅读');
          if (start.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              start,
              400,
              scrollable: find.byType(Scrollable).first,
              maxScrolls: 60,
            );
          }
          await tester.ensureVisible(start);
          await tester.tap(start);
          while (find.byType(LiteratureReaderScreen).evaluate().isEmpty ||
              tester
                  .widget<LiteratureReaderScreen>(
                    find.byType(LiteratureReaderScreen),
                  )
                  .model
                  .loading) {
            if (DateTime.now().isAfter(end)) {
              throw StateError('Public literature chapter timed out');
            }
            await tester.pump(const Duration(milliseconds: 100));
          }
          final model = tester
              .widget<LiteratureReaderScreen>(
                find.byType(LiteratureReaderScreen),
              )
              .model;
          expect(model.error, isNull);
          expect(model.chapter!.body, isNotEmpty);
        }
        expect(tester.takeException(), isNull);
      } finally {
        await clearToOledBlack(tester);
        oled.dispose();
        deps.dispose();
      }
    },
    skip: !const bool.fromEnvironment('EYPA_LIVE_LITERATURE'),
  );
}
