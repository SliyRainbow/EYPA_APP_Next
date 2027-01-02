import 'package:eypa/features/resources/resource_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('ResourceActionButton', () {
    testWidgets('formats counts using formatCompactNumber in horizontal mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Row(
            children: [
              ResourceActionButton(
                icon: Icons.thumb_up_outlined,
                label: '点赞',
                count: 0,
                onPressed: () {},
              ),
              ResourceActionButton(
                icon: Icons.thumb_up_outlined,
                label: '点赞',
                count: 9999,
                onPressed: () {},
              ),
              ResourceActionButton(
                icon: Icons.thumb_up_outlined,
                label: '点赞',
                count: 10000,
                onPressed: () {},
              ),
              ResourceActionButton(
                icon: Icons.thumb_up_outlined,
                label: '点赞',
                count: 12500,
                onPressed: () {},
              ),
            ],
          ),
        ),
      );

      expect(find.text('0'), findsNothing);
      expect(find.text('9999'), findsOneWidget);
      expect(find.text('1.0万'), findsOneWidget);
      expect(find.text('1.3万'), findsOneWidget);
    });

    testWidgets('formats counts using formatCompactNumber in vertical mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Row(
            children: [
              ResourceActionButton(
                icon: Icons.star_outline,
                label: '收藏',
                count: 0,
                vertical: true,
                onPressed: () {},
              ),
              ResourceActionButton(
                icon: Icons.star_outline,
                label: '收藏',
                count: 123456,
                vertical: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
      );

      expect(find.text('收藏'), findsOneWidget);
      expect(find.text('12.3万'), findsOneWidget);
    });
  });
}
