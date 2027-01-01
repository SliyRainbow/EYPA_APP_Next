import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/mode_toggle_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders defaults without icon and invokes onTap', (
    tester,
  ) async {
    var tapped = 0;
    final theme = AppTheme.light();

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: ModeToggleChip(
            label: '封面',
            selected: false,
            onTap: () => tapped++,
          ),
        ),
      ),
    );

    expect(find.text('封面'), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Row), findsNothing);

    final detector = tester.widget<GestureDetector>(
      find.byType(GestureDetector),
    );
    expect(detector.behavior, HitTestBehavior.opaque);

    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    expect(container.duration, const Duration(milliseconds: 180));
    expect(
      container.padding,
      const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
    );
    final decoration = container.decoration! as BoxDecoration;
    expect(decoration.color, Colors.transparent);
    expect(decoration.borderRadius, BorderRadius.circular(999));

    final text = tester.widget<Text>(find.text('封面'));
    expect(text.style?.fontSize, 11.5);
    expect(text.style?.fontWeight, FontWeight.w700);
    expect(text.style?.color, theme.colorScheme.onSurfaceVariant);

    await tester.tap(find.text('封面'));
    await tester.pump();
    expect(tapped, 1);
  });

  testWidgets(
    'renders leading icon, custom styling, and selected/unselected colors',
    (tester) async {
      final theme = AppTheme.light();

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Row(
              children: [
                ModeToggleChip(
                  label: '视频',
                  icon: Icons.play_arrow_rounded,
                  selected: true,
                  onTap: () {},
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  fontWeight: FontWeight.w600,
                  unselectedForegroundColor: theme.colorScheme.onSurface,
                ),
                ModeToggleChip(
                  label: '图册',
                  icon: Icons.photo_library_outlined,
                  selected: false,
                  onTap: () {},
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  fontWeight: FontWeight.w600,
                  unselectedForegroundColor: theme.colorScheme.onSurface,
                ),
              ],
            ),
          ),
        ),
      );

      final selectedIcon = tester.widget<Icon>(
        find.byIcon(Icons.play_arrow_rounded),
      );
      expect(selectedIcon.size, 13);
      expect(selectedIcon.color, theme.colorScheme.onPrimary);

      final selectedText = tester.widget<Text>(find.text('视频'));
      expect(selectedText.style?.fontWeight, FontWeight.w600);
      expect(selectedText.style?.color, theme.colorScheme.onPrimary);

      final selectedContainer = tester.widget<AnimatedContainer>(
        find.ancestor(
          of: find.text('视频'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(
        selectedContainer.padding,
        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      );
      expect(
        (selectedContainer.decoration! as BoxDecoration).color,
        theme.colorScheme.primary,
      );

      final unselectedIcon = tester.widget<Icon>(
        find.byIcon(Icons.photo_library_outlined),
      );
      expect(unselectedIcon.size, 13);
      expect(unselectedIcon.color, theme.colorScheme.onSurface);

      final unselectedText = tester.widget<Text>(find.text('图册'));
      expect(unselectedText.style?.color, theme.colorScheme.onSurface);

      final row = tester.widget<Row>(
        find.descendant(
          of: find.ancestor(
            of: find.text('视频'),
            matching: find.byType(ModeToggleChip),
          ),
          matching: find.byType(Row),
        ),
      );
      expect(row.mainAxisSize, MainAxisSize.min);
      expect(row.children, hasLength(3));
      expect(row.children[1], isA<SizedBox>());
      expect((row.children[1] as SizedBox).width, 3);
    },
  );
}
