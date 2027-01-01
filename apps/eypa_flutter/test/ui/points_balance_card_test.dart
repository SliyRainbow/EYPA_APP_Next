import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/points_balance_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'renders points balance, custom keys, and triggers earn points CTA',
    (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PointsBalanceCard(
              points: ' 250 ',
              onEarnPointsPressed: () => tapped++,
              balanceKey: const ValueKey('test-points-balance'),
              earnPointsCtaKey: const ValueKey('test-earn-points-cta'),
            ),
          ),
        ),
      );

      expect(find.text('当前可用积分'), findsOneWidget);
      expect(find.byKey(const ValueKey('test-points-balance')), findsOneWidget);
      expect(find.text('250 积分'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('test-earn-points-cta')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('test-earn-points-cta')));
      await tester.pump();
      expect(tapped, 1);
    },
  );

  testWidgets(
    'normalizes null, empty, and whitespace points to 0 and omits CTA when callback is null',
    (tester) async {
      for (final rawPoints in <String?>[null, '', '   ']) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(body: PointsBalanceCard(points: rawPoints)),
          ),
        );

        expect(find.text('0 积分'), findsOneWidget);
        expect(find.text('去签到赚积分'), findsNothing);
      }
    },
  );

  testWidgets(
    'renders large point balances on a narrow viewport without horizontal overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: PointsBalanceCard(
                points: '999999999999',
                onEarnPointsPressed: () {},
                padding: const EdgeInsets.all(16),
                borderRadius: 20,
                iconSize: 44,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('999999999999 积分'), findsOneWidget);
      expect(find.text('去签到赚积分'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
