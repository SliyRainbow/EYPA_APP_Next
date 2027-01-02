import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/settings/open_source_licenses_screen.dart';
import 'package:eypa/features/settings/settings_screen_helpers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestLicenseEntry extends LicenseEntry {
  const _TestLicenseEntry(this.packages, this.paragraphs);

  @override
  final Iterable<String> packages;

  @override
  final Iterable<LicenseParagraph> paragraphs;
}

void main() {
  var collectorCalls = 0;
  var activeEntries = const <LicenseEntry>[];

  setUpAll(() {
    LicenseRegistry.addLicense(() {
      collectorCalls++;
      return Stream<LicenseEntry>.fromIterable(activeEntries);
    });
  });

  setUp(() {
    OpenSourceLicensesScreen.resetLicenseCacheForTesting();
    collectorCalls = 0;
    activeEntries = const <LicenseEntry>[];
  });

  tearDown(() {
    OpenSourceLicensesScreen.resetLicenseCacheForTesting();
  });

  testWidgets('caches LicenseRegistry snapshot across mounts until reset', (
    tester,
  ) async {
    activeEntries = const [
      LicenseEntryWithLineBreaks(['alpha_pkg'], 'Alpha license text.'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const OpenSourceLicensesScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(collectorCalls, 1);
    expect(find.text('alpha_pkg'), findsOneWidget);

    // Unmount and mount a fresh instance; cache should be reused without
    // re-collecting from LicenseRegistry.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const OpenSourceLicensesScreen(),
      ),
    );
    await tester.pump();

    expect(collectorCalls, 1);
    expect(find.text('alpha_pkg'), findsOneWidget);

    // Resetting the cache forces a fresh collection on the next mount.
    OpenSourceLicensesScreen.resetLicenseCacheForTesting();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const OpenSourceLicensesScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(collectorCalls, 2);
    expect(find.text('alpha_pkg'), findsOneWidget);
  });

  testWidgets(
    'scopes search updates without rebuilding header or TextField and sorts case-insensitively',
    (tester) async {
      activeEntries = const [
        LicenseEntryWithLineBreaks(['_internal_pkg'], 'Internal license.'),
        LicenseEntryWithLineBreaks(['ZetaPkg'], 'Zeta license.'),
        LicenseEntryWithLineBreaks(['alpha_pkg'], 'Alpha license.'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const OpenSourceLicensesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify sort order: alpha_pkg < ZetaPkg < _internal_pkg
      final alphaY = tester.getTopLeft(find.text('alpha_pkg')).dy;
      final zetaY = tester.getTopLeft(find.text('ZetaPkg')).dy;
      final internalY = tester.getTopLeft(find.text('_internal_pkg')).dy;
      expect(alphaY, lessThan(zetaY));
      expect(zetaY, lessThan(internalY));

      // Capture non-const widgets built by _OpenSourceLicensesScreenState.build.
      final headerBefore = tester.widget<SettingsSectionCard>(
        find.byType(SettingsSectionCard),
      );
      final textFieldBefore = tester.widget<TextField>(find.byType(TextField));

      expect(find.byTooltip('清除搜索'), findsNothing);

      await tester.enterText(find.byType(TextField), 'ZETA');
      await tester.pump();

      // Header card and TextField must remain the exact same widget instances,
      // proving _OpenSourceLicensesScreenState.build was not re-invoked.
      final headerAfter = tester.widget<SettingsSectionCard>(
        find.byType(SettingsSectionCard),
      );
      final textFieldAfter = tester.widget<TextField>(find.byType(TextField));
      expect(identical(headerBefore, headerAfter), isTrue);
      expect(identical(textFieldBefore, textFieldAfter), isTrue);

      expect(find.text('ZetaPkg'), findsOneWidget);
      expect(find.text('alpha_pkg'), findsNothing);
      expect(find.byTooltip('清除搜索'), findsOneWidget);

      // Search with no matches shows empty state.
      await tester.enterText(find.byType(TextField), 'nonexistent_pkg_xyz');
      await tester.pump();
      expect(find.text('没有匹配的开源组件'), findsOneWidget);

      // Tapping clear button restores the full list without rebuilding header.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pump();

      final headerAfterClear = tester.widget<SettingsSectionCard>(
        find.byType(SettingsSectionCard),
      );
      expect(identical(headerBefore, headerAfterClear), isTrue);
      expect(find.text('alpha_pkg'), findsOneWidget);
      expect(find.text('ZetaPkg'), findsOneWidget);
      expect(find.byTooltip('清除搜索'), findsNothing);
    },
  );

  testWidgets(
    'virtualizes 200+ license paragraphs lazily inside a single SelectionArea',
    (tester) async {
      const totalParagraphs = 220;
      final paragraphs = List<LicenseParagraph>.generate(
        totalParagraphs,
        (i) => LicenseParagraph(
          'Virtualized paragraph #$i: sample license clause text.',
          i == 0 ? LicenseParagraph.centeredIndent : (i % 3),
        ),
        growable: false,
      );

      activeEntries = [
        _TestLicenseEntry(const ['mega_license_pkg'], paragraphs),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const OpenSourceLicensesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'mega_license_pkg');
      await tester.pump();
      await tester.tap(find.widgetWithText(InkWell, 'mega_license_pkg'));
      await tester.pumpAndSettle();

      // Single SelectionArea wrapping the virtualized ListView.
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);

      // First paragraph is rendered immediately, while far-off paragraph is not.
      expect(
        find.text('Virtualized paragraph #0: sample license clause text.'),
        findsOneWidget,
      );
      expect(
        find.text('Virtualized paragraph #210: sample license clause text.'),
        findsNothing,
      );

      // Scrolling brings the distant paragraph lazily into view.
      await tester.scrollUntilVisible(
        find.text('Virtualized paragraph #210: sample license clause text.'),
        600,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        find.text('Virtualized paragraph #210: sample license clause text.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('renders entry headers for multi-entry packages', (tester) async {
    activeEntries = const [
      LicenseEntryWithLineBreaks(['multi_entry_pkg'], 'First entry body.'),
      LicenseEntryWithLineBreaks(['multi_entry_pkg'], 'Second entry body.'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const OpenSourceLicensesScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'multi_entry_pkg');
    await tester.pump();
    await tester.tap(find.widgetWithText(InkWell, 'multi_entry_pkg'));
    await tester.pumpAndSettle();

    expect(find.byType(SelectionArea), findsOneWidget);
    expect(find.text('许可 1'), findsOneWidget);
    expect(find.text('First entry body.'), findsOneWidget);
    expect(find.text('许可 2'), findsOneWidget);
    expect(find.text('Second entry body.'), findsOneWidget);
  });
}
