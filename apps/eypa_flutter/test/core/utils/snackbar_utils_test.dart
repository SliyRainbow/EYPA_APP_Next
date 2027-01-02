import 'package:eypa/core/utils/snackbar_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('showAppSnackBar', () {
    testWidgets('displays a SnackBar with the given message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppSnackBar(context, '操作成功'),
                child: const Text('Show'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('操作成功'), findsOneWidget);
    });

    testWidgets('is a no-op when message is empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppSnackBar(context, ''),
                child: const Text('Show Empty'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show Empty'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('is a no-op when context is unmounted', (tester) async {
      BuildContext? capturedContext;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(capturedContext, isNotNull);
      expect(capturedContext!.mounted, isTrue);

      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      expect(capturedContext!.mounted, isFalse);

      expect(() => showAppSnackBar(capturedContext!, '不会显示'), returnsNormally);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('replaces current SnackBar when replaceCurrent is true', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showAppSnackBar(context, '第一条提示'),
                    child: const Text('First'),
                  ),
                  TextButton(
                    onPressed: () =>
                        showAppSnackBar(context, '第二条提示', replaceCurrent: true),
                    child: const Text('Second'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      expect(find.text('第一条提示'), findsOneWidget);

      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();

      expect(find.text('第一条提示'), findsNothing);
      expect(find.text('第二条提示'), findsOneWidget);
    });

    testWidgets('renders optional action and invokes its callback on tap', (
      tester,
    ) async {
      var actionPressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppSnackBar(
                  context,
                  '已加入购物车',
                  action: SnackBarAction(
                    label: '去购物车',
                    onPressed: () => actionPressed = true,
                  ),
                ),
                child: const Text('Show With Action'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show With Action'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('已加入购物车'), findsOneWidget);
      expect(find.text('去购物车'), findsOneWidget);

      await tester.tap(find.text('去购物车'));
      await tester.pumpAndSettle();

      expect(actionPressed, isTrue);
    });

    testWidgets('replaces current SnackBar and renders action when both set', (
      tester,
    ) async {
      var undone = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showAppSnackBar(context, '旧提示'),
                    child: const Text('First'),
                  ),
                  TextButton(
                    onPressed: () => showAppSnackBar(
                      context,
                      '已移除商品',
                      replaceCurrent: true,
                      action: SnackBarAction(
                        label: '撤销',
                        onPressed: () => undone = true,
                      ),
                    ),
                    child: const Text('Second'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      expect(find.text('旧提示'), findsOneWidget);

      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();

      expect(find.text('旧提示'), findsNothing);
      expect(find.text('已移除商品'), findsOneWidget);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();

      expect(undone, isTrue);
    });

    testWidgets('is a no-op when no ScaffoldMessenger is in scope', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) => GestureDetector(
              onTap: () => showAppSnackBar(context, '无容器提示'),
              child: const Text('Tap'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Tap'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
