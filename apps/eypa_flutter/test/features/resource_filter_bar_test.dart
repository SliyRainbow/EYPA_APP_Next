import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/resources/resource_filter_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeResourceFilterKeyword', () {
    test('returns null for null, empty, and whitespace-only input', () {
      expect(normalizeResourceFilterKeyword(null), isNull);
      expect(normalizeResourceFilterKeyword(''), isNull);
      expect(normalizeResourceFilterKeyword('   '), isNull);
      expect(normalizeResourceFilterKeyword('\t\n  \r'), isNull);
    });

    test('trims surrounding whitespace and preserves inner text', () {
      expect(normalizeResourceFilterKeyword('  暮光  '), '暮光');
      expect(
        normalizeResourceFilterKeyword('\tstarlight glimmer\n'),
        'starlight glimmer',
      );
      expect(normalizeResourceFilterKeyword('video'), 'video');
    });

    test('is unbounded by default when maxLength is omitted', () {
      final longKeyword = 'a' * (kMaxResourceFilterKeywordLength + 25);
      expect(normalizeResourceFilterKeyword('  $longKeyword  '), longKeyword);
    });

    test('clamps trimmed keyword when maxLength is provided', () {
      final exactKeyword = 'a' * kMaxResourceFilterKeywordLength;
      final overLimitKeyword =
          '  ${'b' * kMaxResourceFilterKeywordLength}extra  ';

      expect(
        normalizeResourceFilterKeyword(
          null,
          maxLength: kMaxResourceFilterKeywordLength,
        ),
        isNull,
      );
      expect(
        normalizeResourceFilterKeyword(
          '   ',
          maxLength: kMaxResourceFilterKeywordLength,
        ),
        isNull,
      );
      expect(
        normalizeResourceFilterKeyword(
          '  short  ',
          maxLength: kMaxResourceFilterKeywordLength,
        ),
        'short',
      );
      expect(
        normalizeResourceFilterKeyword(
          '  $exactKeyword  ',
          maxLength: kMaxResourceFilterKeywordLength,
        ),
        exactKeyword,
      );
      expect(
        normalizeResourceFilterKeyword(
          overLimitKeyword,
          maxLength: kMaxResourceFilterKeywordLength,
        ),
        'b' * kMaxResourceFilterKeywordLength,
      );
      expect(
        normalizeResourceFilterKeyword('  abcdefg  ', maxLength: 5),
        'abcde',
      );
    });

    test('exports 100-character max keyword length constant', () {
      expect(kMaxResourceFilterKeywordLength, 100);
    });
  });

  group('ResourceFilterBar', () {
    testWidgets(
      'handles search input, max length, submit, and clear button visibility',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final changed = <String>[];
        final submitted = <String>[];
        var clearCalls = 0;

        Widget buildBar() {
          return MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => ResourceFilterBar(
                  controller: controller,
                  hintText: '搜索作品…',
                  showClear:
                      normalizeResourceFilterKeyword(controller.text) != null,
                  selectedType: null,
                  searchFieldKey: const ValueKey('test-search-field'),
                  onChanged: (value) {
                    changed.add(value);
                    setState(() {});
                  },
                  onSubmitted: submitted.add,
                  onClear: () {
                    clearCalls++;
                    controller.clear();
                    setState(() {});
                  },
                  onSelectType: (_) {},
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildBar());

        expect(find.text('搜索作品…'), findsOneWidget);
        expect(find.byTooltip('清除搜索'), findsNothing);

        final searchField = find.byKey(const ValueKey('test-search-field'));

        // Whitespace-only input normalizes to null and keeps clear button hidden.
        await tester.enterText(searchField, '   ');
        await tester.pump();
        expect(changed.last, '   ');
        expect(find.byTooltip('清除搜索'), findsNothing);

        // Non-empty query shows clear button and forwards submit.
        await tester.enterText(searchField, '  暮光  ');
        await tester.pump();
        expect(find.byTooltip('清除搜索'), findsOneWidget);

        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pump();
        expect(submitted, ['  暮光  ']);

        // Tapping clear invokes callback and hides clear button.
        await tester.tap(find.byTooltip('清除搜索'));
        await tester.pump();
        expect(clearCalls, 1);
        expect(controller.text, isEmpty);
        expect(find.byTooltip('清除搜索'), findsNothing);

        // Enforces 100-character max length.
        await tester.enterText(searchField, 'a' * 120);
        await tester.pump();
        expect(controller.text.length, kMaxResourceFilterKeywordLength);
      },
    );

    testWidgets(
      'renders custom chip ordering, optional keys, divider, background color, and selection callbacks',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final selectedEvents = <ResourceKind?>[];
        ResourceKind? selectedType = ResourceKind.article;
        const customOrder = [
          ResourceKind.video,
          ResourceKind.music,
          ResourceKind.article,
          ResourceKind.gallery,
          ResourceKind.game,
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => ResourceFilterBar(
                  controller: controller,
                  hintText: '搜索…',
                  showClear: false,
                  selectedType: selectedType,
                  kinds: customOrder,
                  allChipKey: const ValueKey('custom-chip-all'),
                  kindChipKeyBuilder: (kind) =>
                      ValueKey('custom-chip-${kind.name}'),
                  showDivider: true,
                  backgroundColor: Colors.white,
                  onChanged: (_) {},
                  onSubmitted: (_) {},
                  onClear: () {},
                  onSelectType: (kind) {
                    selectedEvents.add(kind);
                    setState(() => selectedType = kind);
                  },
                ),
              ),
            ),
          ),
        );

        expect(find.byType(Divider), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) => widget is Material && widget.color == Colors.white,
          ),
          findsOneWidget,
        );

        // Verify chip order matches customOrder after '全部'.
        final chips = tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .toList();
        expect(chips.length, 1 + customOrder.length);
        expect((chips.first.label as Text).data, '全部');
        for (var i = 0; i < customOrder.length; i++) {
          expect((chips[i + 1].label as Text).data, customOrder[i].label);
        }

        // Initial selected state reflects ResourceKind.article.
        final articleChip = tester.widget<ChoiceChip>(
          find.byKey(const ValueKey('custom-chip-article')),
        );
        expect(articleChip.selected, isTrue);

        // Tap video chip -> callback receives ResourceKind.video.
        await tester.tap(find.byKey(const ValueKey('custom-chip-video')));
        await tester.pump();
        expect(selectedEvents, [ResourceKind.video]);
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('custom-chip-video')),
              )
              .selected,
          isTrue,
        );

        // Tap '全部' chip -> callback receives null.
        await tester.tap(find.byKey(const ValueKey('custom-chip-all')));
        await tester.pump();
        expect(selectedEvents, [ResourceKind.video, null]);
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const ValueKey('custom-chip-all')))
              .selected,
          isTrue,
        );
      },
    );

    testWidgets(
      'toggles clear icon reactively from controller without rebuilding parent or sibling widgets',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        var parentBuilds = 0;
        var clearCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  parentBuilds++;
                  return Column(
                    children: [
                      ResourceFilterBar(
                        controller: controller,
                        hintText: '搜索作品…',
                        showClear: false,
                        selectedType: null,
                        searchFieldKey: const ValueKey('reactive-search-field'),
                        onChanged: (_) {},
                        onSubmitted: (_) {},
                        onClear: () {
                          clearCalls++;
                          controller.clear();
                        },
                        onSelectType: (_) {},
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );

        expect(parentBuilds, 1);
        expect(find.byTooltip('清除搜索'), findsNothing);

        final searchField = find.byKey(const ValueKey('reactive-search-field'));

        // Whitespace-only input keeps clear button hidden without parent rebuild.
        await tester.enterText(searchField, '   ');
        await tester.pump();
        expect(find.byTooltip('清除搜索'), findsNothing);
        expect(parentBuilds, 1);

        // Typing characters shows clear button immediately without parent rebuild.
        await tester.enterText(searchField, '暮');
        await tester.pump();
        expect(find.byTooltip('清除搜索'), findsOneWidget);
        expect(parentBuilds, 1);

        await tester.enterText(searchField, '暮光');
        await tester.pump();
        expect(find.byTooltip('清除搜索'), findsOneWidget);
        expect(parentBuilds, 1);

        // Tapping clear hides clear button immediately without parent rebuild.
        await tester.tap(find.byTooltip('清除搜索'));
        await tester.pump();
        expect(clearCalls, 1);
        expect(controller.text, isEmpty);
        expect(find.byTooltip('清除搜索'), findsNothing);
        expect(parentBuilds, 1);
      },
    );

    testWidgets(
      'keeps clear icon visible when showClear is true even if controller text is empty',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ResourceFilterBar(
                controller: controller,
                hintText: '搜索作品…',
                showClear: true,
                selectedType: null,
                onChanged: (_) {},
                onSubmitted: (_) {},
                onClear: () {},
                onSelectType: (_) {},
              ),
            ),
          ),
        );

        expect(find.byTooltip('清除搜索'), findsOneWidget);
      },
    );
  });
}
