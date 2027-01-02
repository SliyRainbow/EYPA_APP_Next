import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpDialogHost(
    WidgetTester tester, {
    required Future<bool> Function(BuildContext context) show,
    required ValueChanged<bool> onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  final result = await show(context);
                  onResult(result);
                },
                child: const Text('打开弹窗'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('showConfirmDialog', () {
    testWidgets('renders labels and returns true when confirm is tapped', (
      tester,
    ) async {
      bool? result;
      await pumpDialogHost(
        tester,
        show: (context) => showConfirmDialog(
          context,
          title: '删除内容',
          content: '确定要删除这条内容吗？',
          confirmLabel: '确认删除',
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('删除内容'), findsOneWidget);
      expect(find.text('确定要删除这条内容吗？'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '确认删除'), findsOneWidget);

      final confirmButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '确认删除'),
      );
      expect(confirmButton.style, isNull);

      await tester.tap(find.widgetWithText(FilledButton, '确认删除'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(result, isTrue);
    });

    testWidgets('returns false when cancel is tapped', (tester) async {
      bool? result;
      await pumpDialogHost(
        tester,
        show: (context) => showConfirmDialog(
          context,
          title: '撤回申请',
          content: '确定撤回吗？',
          confirmLabel: '确认撤回',
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(result, isFalse);
    });

    testWidgets('returns false when dismissed via barrier tap', (tester) async {
      bool? result;
      await pumpDialogHost(
        tester,
        show: (context) => showConfirmDialog(
          context,
          title: '清空历史',
          content: '确定清空吗？',
          confirmLabel: '清空',
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(result, isFalse);
    });

    testWidgets('returns false when dismissed via back button', (tester) async {
      bool? result;
      await pumpDialogHost(
        tester,
        show: (context) => showConfirmDialog(
          context,
          title: '放弃修改',
          content: '内容尚未保存。',
          confirmLabel: '放弃',
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(result, isFalse);
    });

    testWidgets('supports custom cancelLabel and confirmButtonKey', (
      tester,
    ) async {
      const confirmKey = ValueKey('confirm-custom-action');
      bool? result;
      await pumpDialogHost(
        tester,
        show: (context) => showConfirmDialog(
          context,
          title: '删除收藏夹',
          content: '确定删除该收藏夹吗？',
          cancelLabel: '保留',
          confirmLabel: '删除',
          confirmButtonKey: confirmKey,
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextButton, '保留'), findsOneWidget);
      expect(find.byKey(confirmKey), findsOneWidget);

      await tester.tap(find.byKey(confirmKey));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });

    testWidgets('applies error colors when destructive is true', (
      tester,
    ) async {
      bool? result;
      await pumpDialogHost(
        tester,
        show: (context) => showConfirmDialog(
          context,
          title: '移除商品',
          content: '移除后无法撤销。',
          confirmLabel: '移除',
          destructive: true,
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();

      final confirmFinder = find.widgetWithText(FilledButton, '移除');
      final confirmButton = tester.widget<FilledButton>(confirmFinder);
      final scheme = Theme.of(tester.element(confirmFinder)).colorScheme;

      expect(confirmButton.style?.backgroundColor?.resolve({}), scheme.error);
      expect(confirmButton.style?.foregroundColor?.resolve({}), scheme.onError);

      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });
  });
}
