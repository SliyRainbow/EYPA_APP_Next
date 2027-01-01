import 'package:eypa/features/profile/block_user_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpDialogTrigger(
    WidgetTester tester, {
    required String displayName,
    String? description,
    required ValueChanged<bool> onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showConfirmBlockUserDialog(
                  context,
                  displayName: displayName,
                  description: description,
                );
                onResult(result);
              },
              child: const Text('打开弹窗'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();
  }

  testWidgets('returns true when user confirms blocking', (tester) async {
    bool? result;
    await pumpDialogTrigger(
      tester,
      displayName: '星野',
      onResult: (value) => result = value,
    );

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('拉黑用户'), findsOneWidget);
    expect(
      find.text(
        '拉黑 星野 后，双方将无法互相发送私信、关注、评论或提及对方，且会自动解除互相关注关系。你可以随时在聊天页、用户主页或隐私设置中解除拉黑。',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('确认拉黑'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('returns false when user cancels blocking', (tester) async {
    bool? result;
    await pumpDialogTrigger(
      tester,
      displayName: '星野',
      onResult: (value) => result = value,
    );

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('returns false when dialog is dismissed via barrier', (
    tester,
  ) async {
    bool? result;
    await pumpDialogTrigger(
      tester,
      displayName: '星野',
      onResult: (value) => result = value,
    );

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('falls back to 该用户 when displayName is blank', (tester) async {
    bool? result;
    await pumpDialogTrigger(
      tester,
      displayName: '   ',
      onResult: (value) => result = value,
    );

    expect(find.textContaining('拉黑 该用户 后'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('renders custom description when provided', (tester) async {
    bool? result;
    await pumpDialogTrigger(
      tester,
      displayName: '星野',
      description: '自定义拉黑提示文案',
      onResult: (value) => result = value,
    );

    expect(find.text('自定义拉黑提示文案'), findsOneWidget);

    await tester.tap(find.text('确认拉黑'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
