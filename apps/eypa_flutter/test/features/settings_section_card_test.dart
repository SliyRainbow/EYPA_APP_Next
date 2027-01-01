import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/settings/open_source_licenses_screen.dart';
import 'package:eypa/features/settings/settings_screen.dart';
import 'package:eypa/features/settings/settings_screen_helpers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SettingsSectionCard', () {
    testWidgets('uses default radius 20 and omits explicit clipBehavior', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: SettingsSectionCard(child: Text('Section')),
          ),
        ),
      );

      final decoratedBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(SettingsSectionCard),
          matching: find.byType(DecoratedBox),
        ),
      );
      final decoration = decoratedBox.decoration as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(20));
      expect(decoration.boxShadow, isNotEmpty);

      final card = tester.widget<Card>(
        find.descendant(
          of: find.byType(SettingsSectionCard),
          matching: find.byType(Card),
        ),
      );
      expect(card.clipBehavior, isNull);
      expect(
        card.shape,
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      );
    });

    testWidgets('forwards custom radius and clipBehavior to inner Card', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: SettingsSectionCard(
              radius: 18,
              clipBehavior: Clip.antiAlias,
              child: Text('Clipped'),
            ),
          ),
        ),
      );

      final decoratedBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(SettingsSectionCard),
          matching: find.byType(DecoratedBox),
        ),
      );
      final decoration = decoratedBox.decoration as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(18));

      final card = tester.widget<Card>(
        find.descendant(
          of: find.byType(SettingsSectionCard),
          matching: find.byType(Card),
        ),
      );
      expect(card.clipBehavior, Clip.antiAlias);
      expect(
        card.shape,
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      );
    });
  });

  testWidgets('SettingsScreen wraps sections in SettingsSectionCard', (
    tester,
  ) async {
    final changes = ChangeNotifier();
    addTearDown(changes.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: SettingsScreen(
          themeMode: () => ThemeMode.system,
          onThemeChanged: (_) {},
          changes: changes,
        ),
      ),
    );

    final cards = tester
        .widgetList<SettingsSectionCard>(find.byType(SettingsSectionCard))
        .toList();
    expect(cards, isNotEmpty);
    for (final card in cards) {
      expect(card.radius, 18);
      expect(card.clipBehavior, Clip.antiAlias);
    }
  });

  testWidgets(
    'OpenSourceLicensesScreen uses SettingsSectionCard for header and detail',
    (tester) async {
      LicenseRegistry.addLicense(
        () => Stream<LicenseEntry>.value(
          const LicenseEntryWithLineBreaks(<String>[
            'eypa_test_pkg',
          ], 'Test license paragraph.'),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const OpenSourceLicensesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final headerCard = tester.widget<SettingsSectionCard>(
        find.byType(SettingsSectionCard),
      );
      expect(headerCard.radius, 18);
      expect(headerCard.clipBehavior, isNull);

      await tester.enterText(find.byType(TextField), 'eypa_test_pkg');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'eypa_test_pkg'));
      await tester.pumpAndSettle();

      final detailCard = tester.widget<SettingsSectionCard>(
        find.byType(SettingsSectionCard),
      );
      expect(detailCard.radius, 16);
      expect(detailCard.clipBehavior, isNull);
    },
  );
}
