import 'package:eypa/features/resources/retained_media_stage_pager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'restores stored page index using storageKeyPrefix and updates counter pill',
    (tester) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      const sources = ['a', 'b', 'c'];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (context, show, _) => show
                  ? RetainedMediaStagePager(
                      storageKeyPrefix: 'custom-stage-',
                      sources: sources,
                      aspectRatio: 16 / 10,
                      itemBuilder: (context, index, isActive) => Center(
                        child: Text(
                          'slide-$index-${isActive ? 'active' : 'idle'}',
                        ),
                      ),
                      footerBuilder: (context, currentIndex, onSelectPage) => Row(
                        children: [
                          for (var i = 0; i < sources.length; i++)
                            TextButton(
                              key: ValueKey('select-$i'),
                              onPressed: () => onSelectPage(i),
                              child: Text(
                                'btn-$i-${i == currentIndex ? 'sel' : 'unsel'}',
                              ),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('slide-0-active'), findsOneWidget);
      expect(find.text('btn-0-sel'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('select-2')));
      await tester.pumpAndSettle();

      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('slide-2-active'), findsOneWidget);
      expect(find.text('btn-2-sel'), findsOneWidget);

      visible.value = false;
      await tester.pump();
      visible.value = true;
      await tester.pumpAndSettle();

      expect(find.text('3/3'), findsOneWidget);
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        2,
      );
    },
  );

  testWidgets(
    'clamps stage height between 160 and 500 and hides pill for one item',
    (tester) async {
      Widget buildAtWidth(double width, List<String> sources) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: RetainedMediaStagePager(
                storageKeyPrefix: 'clamp-stage-',
                sources: sources,
                aspectRatio: 1,
                itemBuilder: (_, index, _) => Text('item-$index'),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildAtWidth(100, const ['only']));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PageView)).height, 160.0);
      expect(find.text('1/1'), findsNothing);

      await tester.pumpWidget(buildAtWidth(800, const ['a', 'b']));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PageView)).height, 500.0);
      expect(find.text('1/2'), findsOneWidget);
    },
  );

  testWidgets(
    'retains selected source across reorders and handles empty list',
    (tester) async {
      Widget buildWith(List<String> sources) => MaterialApp(
        home: Scaffold(
          body: RetainedMediaStagePager(
            storageKeyPrefix: 'reorder-stage-',
            sources: sources,
            aspectRatio: 16 / 10,
            itemBuilder: (_, index, _) => Text('src-${sources[index]}'),
          ),
        ),
      );

      await tester.pumpWidget(buildWith(const ['a', 'b', 'c']));
      await tester.pumpAndSettle();

      tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(1);
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
      expect(find.text('src-b'), findsOneWidget);

      await tester.pumpWidget(buildWith(const ['c', 'a', 'b']));
      await tester.pumpAndSettle();
      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('src-b'), findsOneWidget);

      await tester.pumpWidget(buildWith(const []));
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
