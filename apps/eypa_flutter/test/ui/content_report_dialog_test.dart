import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/design_system/components/content_report_dialog.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> openReportDialog(
    WidgetTester tester, {
    required Future<void> Function(String reason, String detail) onSubmit,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showContentReportDialog(
                  context,
                  kind: ReportTargetKind.article,
                  currentIdentityGeneration: () => 1,
                  onSubmit: onSubmit,
                );
              },
              child: const Text('打开举报'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开举报'));
    await tester.pumpAndSettle();
  }

  group('ContentReportDialog error formatting', () {
    testWidgets(
      'displays friendly Chinese fallback instead of TimeoutException text',
      (tester) async {
        await openReportDialog(
          tester,
          onSubmit: (_, _) => Future<void>.error(
            TimeoutException('report submission timed out'),
          ),
        );

        await tester.tap(find.text('提交'));
        await tester.pumpAndSettle();

        expect(find.text('举报提交失败，请稍后重试'), findsOneWidget);
        expect(find.textContaining('TimeoutException'), findsNothing);
      },
    );

    testWidgets(
      'displays friendly Chinese fallback instead of FormatException text',
      (tester) async {
        await openReportDialog(
          tester,
          onSubmit: (_, _) =>
              Future<void>.error(const FormatException('Unexpected token')),
        );

        await tester.tap(find.text('提交'));
        await tester.pumpAndSettle();

        expect(find.text('举报提交失败，请稍后重试'), findsOneWidget);
        expect(find.textContaining('FormatException'), findsNothing);
      },
    );

    testWidgets('preserves localized ApiException message', (tester) async {
      await openReportDialog(
        tester,
        onSubmit: (_, _) => Future<void>.error(const ApiException('您已举报过该内容')),
      );

      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();

      expect(find.text('您已举报过该内容'), findsOneWidget);
      expect(find.text('举报提交失败，请稍后重试'), findsNothing);
    });
  });
}
