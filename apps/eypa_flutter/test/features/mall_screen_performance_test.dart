import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/features/mall/mall_screen.dart';
import 'package:eypa/features/mall/storefront_catalog_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _SuggestionsAndCategoriesCommerceRepository
    extends DemoCommerceRepository {
  Map<String, List<String>> suggestionsByQuery = {
    '徽': ['徽章周边', '金属徽章', '限定徽章'],
    '立': ['亚克力立牌', '双面立牌'],
  };

  Completer<List<String>>? suggestionsGate;

  @override
  Future<List<ProductCategory>> categories() async => const [
    ProductCategory(id: 1, slug: 'badges', displayName: '徽章'),
    ProductCategory(id: 2, slug: 'figures', displayName: '手办'),
    ProductCategory(
      id: 11,
      parentId: 1,
      slug: 'metal-badges',
      displayName: '金属徽章',
    ),
    ProductCategory(
      id: 12,
      parentId: 1,
      slug: 'acrylic-badges',
      displayName: '亚克力徽章',
    ),
    ProductCategory(
      id: 21,
      parentId: 2,
      slug: 'scale-figures',
      displayName: '比例手办',
    ),
  ];

  @override
  Future<List<String>> searchSuggestions(String keyword) async {
    final gate = suggestionsGate;
    if (gate != null) {
      return gate.future;
    }
    return suggestionsByQuery[keyword] ?? const [];
  }
}

void main() {
  group('MallViewModel performance caching & scoped suggestions', () {
    test(
      'updateSuggestions notifies suggestionsListenable without notifying MallViewModel listeners',
      () async {
        final repo = _SuggestionsAndCategoriesCommerceRepository();
        final model = MallViewModel(repo);
        addTearDown(model.dispose);

        var modelNotifications = 0;
        var suggestionNotifications = 0;
        model.addListener(() => modelNotifications++);
        model.suggestionsListenable.addListener(
          () => suggestionNotifications++,
        );

        await model.updateSuggestions('徽');
        expect(model.suggestions, ['徽章周边', '金属徽章', '限定徽章']);
        expect(model.suggestionsListenable.value, model.suggestions);
        expect(suggestionNotifications, 1);
        expect(modelNotifications, 0);

        await model.updateSuggestions('立');
        expect(model.suggestions, ['亚克力立牌', '双面立牌']);
        expect(suggestionNotifications, 2);
        expect(modelNotifications, 0);

        await model.updateSuggestions('   ');
        expect(model.suggestions, isEmpty);
        expect(suggestionNotifications, 3);
        expect(modelNotifications, 0);

        // Clearing when already empty does not notify either listenable.
        await model.updateSuggestions('');
        expect(suggestionNotifications, 3);
        expect(modelNotifications, 0);
      },
    );

    test(
      'rootCategories and activeChildCategories return stable cached instances across accesses',
      () async {
        final repo = _SuggestionsAndCategoriesCommerceRepository();
        final model = MallViewModel(repo);
        addTearDown(model.dispose);

        // Initial empty getters are stable.
        expect(identical(model.rootCategories, model.rootCategories), isTrue);
        expect(
          identical(model.activeChildCategories, model.activeChildCategories),
          isTrue,
        );

        await model.loadMetadata();
        final rootsAfterLoad = model.rootCategories;
        expect(rootsAfterLoad.map((c) => c.id), [1, 2]);
        expect(identical(model.rootCategories, rootsAfterLoad), isTrue);
        expect(model.activeChildCategories, isEmpty);

        // Selecting a root category recomputes activeChildCategories but keeps rootCategories stable.
        await model.selectRootCategory(1);
        final childrenForRoot1 = model.activeChildCategories;
        expect(childrenForRoot1.map((c) => c.id), [11, 12]);
        expect(identical(model.rootCategories, rootsAfterLoad), isTrue);
        expect(
          identical(model.activeChildCategories, childrenForRoot1),
          isTrue,
        );

        // Selecting a child category or re-selecting the same root keeps both cached lists identical.
        await model.selectChildCategory(11);
        expect(identical(model.rootCategories, rootsAfterLoad), isTrue);
        expect(
          identical(model.activeChildCategories, childrenForRoot1),
          isTrue,
        );

        await model.selectRootCategory(1);
        expect(identical(model.rootCategories, rootsAfterLoad), isTrue);
        expect(
          identical(model.activeChildCategories, childrenForRoot1),
          isTrue,
        );

        // Switching to a different root recomputes activeChildCategories only.
        await model.selectRootCategory(2);
        final childrenForRoot2 = model.activeChildCategories;
        expect(childrenForRoot2.map((c) => c.id), [21]);
        expect(identical(childrenForRoot2, childrenForRoot1), isFalse);
        expect(identical(model.rootCategories, rootsAfterLoad), isTrue);
        expect(
          identical(model.activeChildCategories, childrenForRoot2),
          isTrue,
        );

        // Clearing root resets activeChildCategories to empty while preserving rootCategories.
        await model.selectRootCategory(null);
        expect(model.activeChildCategories, isEmpty);
        expect(identical(model.rootCategories, rootsAfterLoad), isTrue);
      },
    );

    test(
      'in-flight updateSuggestions ignores completion after dispose',
      () async {
        final repo = _SuggestionsAndCategoriesCommerceRepository()
          ..suggestionsGate = Completer<List<String>>();
        final model = MallViewModel(repo);

        final pending = model.updateSuggestions('徽');
        model.dispose();
        repo.suggestionsGate!.complete(['徽章周边']);

        await expectLater(pending, completes);
      },
    );
  });

  group('MallScreen scoped search suggestion rebuilds', () {
    testWidgets(
      'updateSuggestions updates suggestion chips with zero catalog grid or SearchBar rebuilds',
      (tester) async {
        final repo = _SuggestionsAndCategoriesCommerceRepository();
        final deps = testDependencies(commerce: repo);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        final model = MallViewModel(repo, session: deps.session);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MallScreen(
              model: model,
              images: deps.images,
              onOpenProduct: (_) {},
              onOpenCart: () {},
              onOpenOrders: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter search mode.
        await tester.tap(find.byKey(const ValueKey('mall-search-trigger')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mall-search-bar')), findsOneWidget);
        expect(find.byType(ActionChip), findsNothing);

        var modelNotifications = 0;
        model.addListener(() => modelNotifications++);

        final refreshBefore = tester.widget<RefreshIndicator>(
          find.byType(RefreshIndicator),
        );
        final sortControlsBefore = tester.widget<StorefrontSortControls>(
          find.byType(StorefrontSortControls),
        );
        final searchBarBefore = tester.widget<SearchBar>(
          find.byKey(const ValueKey('mall-search-bar')),
        );

        // Populate suggestions -> chips render, catalog ListenableBuilder & SearchBar do NOT rebuild.
        await model.updateSuggestions('徽');
        await tester.pump();

        expect(find.byType(ActionChip), findsNWidgets(3));
        expect(find.text('徽章周边'), findsOneWidget);
        expect(find.text('金属徽章'), findsOneWidget);
        expect(find.text('限定徽章'), findsOneWidget);
        expect(modelNotifications, 0);
        expect(
          identical(
            tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)),
            refreshBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontSortControls>(
              find.byType(StorefrontSortControls),
            ),
            sortControlsBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<SearchBar>(
              find.byKey(const ValueKey('mall-search-bar')),
            ),
            searchBarBefore,
          ),
          isTrue,
        );

        final gridWhileVisible = tester.widget<StorefrontCatalogGridSliver>(
          find.byType(StorefrontCatalogGridSliver),
        );

        // Update suggestions again -> chips update with zero catalog grid or toolbar rebuilds.
        await model.updateSuggestions('立');
        await tester.pump();

        expect(find.byType(ActionChip), findsNWidgets(2));
        expect(find.text('亚克力立牌'), findsOneWidget);
        expect(find.text('徽章周边'), findsNothing);
        expect(modelNotifications, 0);
        expect(
          identical(
            tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)),
            refreshBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<StorefrontCatalogGridSliver>(
              find.byType(StorefrontCatalogGridSliver),
            ),
            gridWhileVisible,
          ),
          isTrue,
        );

        // Clearing suggestions hides chips with zero catalog ListenableBuilder rebuilds.
        await model.updateSuggestions('');
        await tester.pump();
        expect(find.byType(ActionChip), findsNothing);
        expect(modelNotifications, 0);
        expect(
          identical(
            tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)),
            refreshBefore,
          ),
          isTrue,
        );

        // Repopulate and tap a suggestion chip -> applies keyword to the model.
        await model.updateSuggestions('立');
        await tester.pump();
        await tester.tap(find.text('亚克力立牌'));
        await tester.pumpAndSettle();
        expect(model.keyword, '亚克力立牌');
      },
    );
  });
}
