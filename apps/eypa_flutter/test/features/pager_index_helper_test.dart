import 'package:eypa/features/resources/pager_index_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveRetainedPageIndex', () {
    test('retains matching source when its position shifts', () {
      expect(
        resolveRetainedPageIndex(
          const ['a', 'b', 'c'],
          const ['x', 'c', 'b', 'a'],
          1,
        ),
        2,
      );
    });

    test('resets to 0 when the current source is removed', () {
      expect(
        resolveRetainedPageIndex(const ['a', 'b', 'c'], const ['a', 'c'], 1),
        0,
      );
    });

    test('returns 0 when old or new sources are empty', () {
      expect(resolveRetainedPageIndex(const [], const ['a', 'b'], 0), 0);
      expect(resolveRetainedPageIndex(const ['a', 'b'], const [], 1), 0);
    });

    test('returns 0 when currentIndex is negative or out of bounds', () {
      expect(
        resolveRetainedPageIndex(const ['a', 'b'], const ['a', 'b'], -1),
        0,
      );
      expect(
        resolveRetainedPageIndex(const ['a', 'b'], const ['a', 'b'], 5),
        0,
      );
    });
  });

  group('restoreStoredPagerController', () {
    testWidgets('restores and clamps stored page index', (tester) async {
      final bucket = PageStorageBucket();
      const storageId = 'pager-helper-test-id';
      PageController? restoredController;
      int? restoredIndex;

      Future<void> pumpHarness(int itemCount) async {
        restoredController?.dispose();
        restoredController = null;
        await tester.pumpWidget(
          MaterialApp(
            home: PageStorage(
              bucket: bucket,
              child: Builder(
                builder: (context) {
                  final restored = restoreStoredPagerController(
                    context,
                    storageId: storageId,
                    itemCount: itemCount,
                  );
                  restoredIndex = restored.index;
                  restoredController = restored.controller;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
      }

      addTearDown(() => restoredController?.dispose());

      // No saved state defaults to 0.
      await pumpHarness(5);
      expect(restoredIndex, 0);
      expect(restoredController!.initialPage, 0);
      expect(restoredController!.keepPage, isFalse);

      // Saved state within range is restored directly.
      bucket.writeState(
        tester.element(find.byType(SizedBox)),
        3,
        identifier: storageId,
      );
      await pumpHarness(5);
      expect(restoredIndex, 3);
      expect(restoredController!.initialPage, 3);

      // Saved state above itemCount - 1 is clamped.
      await pumpHarness(2);
      expect(restoredIndex, 1);
      expect(restoredController!.initialPage, 1);

      // Negative saved state is clamped to 0.
      bucket.writeState(
        tester.element(find.byType(SizedBox)),
        -4,
        identifier: storageId,
      );
      await pumpHarness(4);
      expect(restoredIndex, 0);
      expect(restoredController!.initialPage, 0);

      // Empty list always resolves to 0.
      bucket.writeState(
        tester.element(find.byType(SizedBox)),
        2,
        identifier: storageId,
      );
      await pumpHarness(0);
      expect(restoredIndex, 0);
      expect(restoredController!.initialPage, 0);
    });
  });

  group('scheduleRetainedPageJump', () {
    testWidgets('jumps post-frame only when active and attached', (
      tester,
    ) async {
      final controller = PageController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: PageView.builder(
            controller: controller,
            itemCount: 4,
            itemBuilder: (_, index) => Text('Page $index'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Superseded / inactive revision does not jump.
      scheduleRetainedPageJump(
        targetPage: 3,
        isActive: () => false,
        controller: () => controller,
      );
      WidgetsBinding.instance.scheduleFrame();
      await tester.pump();
      expect(controller.page, 0);

      // Active revision jumps attached controller.
      scheduleRetainedPageJump(
        targetPage: 2,
        isActive: () => true,
        controller: () => controller,
      );
      WidgetsBinding.instance.scheduleFrame();
      await tester.pump();
      expect(controller.page, 2);

      // Detached or null controller is safely ignored.
      final detached = PageController();
      addTearDown(detached.dispose);
      scheduleRetainedPageJump(
        targetPage: 1,
        isActive: () => true,
        controller: () => detached,
      );
      scheduleRetainedPageJump(
        targetPage: 1,
        isActive: () => true,
        controller: () => null,
      );
      WidgetsBinding.instance.scheduleFrame();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
