import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_router.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/literature/literature_chapter_tile.dart';
import 'package:eypa/features/literature/literature_reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/literature_fixture.dart';
import '../support/ui_dependencies.dart';

Future<AppDependencies> openBook(
  WidgetTester tester,
  Resource book,
  LiteratureFixture chapters, {
  double scale = 1,
}) async {
  final deps = testDependencies(
    resources: LiteratureResources(book),
    literature: chapters,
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
}
