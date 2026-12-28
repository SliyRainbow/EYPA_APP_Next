import 'package:eypa/core/utils/clipboard_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('copyToClipboard', () {
    String? copiedText;
    bool shouldFail = false;

    setUp(() {
      copiedText = null;
      shouldFail = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              if (shouldFail) {
                throw PlatformException(code: 'COPY_FAILED');
              }
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('copies text without SnackBar when feedback is omitted', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => copyToClipboard('https://example.test'),
                child: const Text('Copy'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(copiedText, 'https://example.test');
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('copies text and shows SnackBar when feedback is provided', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => copyToClipboard(
                  'abc123',
                  context: context,
                  feedbackMessage: '已复制提取码',
                ),
                child: const Text('Copy Code'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Copy Code'));
      await tester.pumpAndSettle();

      expect(copiedText, 'abc123');
      expect(find.text('已复制提取码'), findsOneWidget);
    });

    testWidgets('propagates clipboard errors to caller', (tester) async {
      shouldFail = true;
      await expectLater(
        copyToClipboard('fail'),
        throwsA(isA<PlatformException>()),
      );
    });
  });
}
