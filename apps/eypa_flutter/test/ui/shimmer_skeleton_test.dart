import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eypa/core/paging/paged_list_view_model.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/paged_list.dart';
import 'package:eypa/design_system/components/shimmer_skeleton.dart';
import 'package:eypa/domain/models/page_slice.dart';

void main() {
  testWidgets(
    'PagedList renders default ShimmerSweep skeleton blocks when skeletonBuilder is omitted',
    (tester) async {
      final firstPage = Completer<PageSlice<String>>();
      final model = PagedListViewModel<String>(
        (_) => firstPage.future,
        (item) => item,
      );
      addTearDown(model.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PagedList<String>(
              model: model,
              itemBuilder: (_, item) => ListTile(title: Text(item)),
            ),
          ),
        ),
      );
      // Allow post-frame initial load callback to start loading.
      await tester.pump();

      expect(find.byType(ShimmerSweep), findsOneWidget);
      expect(find.byType(AvatarRowSkeleton), findsNWidgets(4));
      expect(find.byType(SkeletonBlock), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ShaderMask), findsNothing);

      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(listView.physics, isA<NeverScrollableScrollPhysics>());

      // Complete first page and verify pagination footer still uses CircularProgressIndicator.
      final secondPage = Completer<PageSlice<String>>();
      var pageCalls = 0;
      final pagedModel = PagedListViewModel<String>((page) {
        pageCalls++;
        if (pageCalls == 1) {
          return Future.value(
            PageSlice<String>(const ['Item 1', 'Item 2'], true),
          );
        }
        return secondPage.future;
      }, (item) => item);
      addTearDown(pagedModel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PagedList<String>(
              model: pagedModel,
              itemBuilder: (_, item) => ListTile(title: Text(item)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Item 1'), findsOneWidget);
      expect(find.byType(ShimmerSweep), findsNothing);

      // Trigger loading next page -> footer spinner should appear, not full-screen shimmer.
      unawaited(pagedModel.loadNext());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(ShimmerSweep), findsNothing);

      firstPage.complete(PageSlice<String>(const [], false));
      secondPage.complete(PageSlice<String>(const [], false));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Reduced-motion mode renders static SkeletonBlock surfaces without starting an animation controller',
    (tester) async {
      Animation<double>? observedPulse;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: ShimmerSweep(
                child: Builder(
                  builder: (context) {
                    observedPulse = ShimmerSweep.maybeOf(context);
                    return const Column(
                      children: [
                        AvatarRowSkeleton(),
                        SizedBox(height: 12),
                        SkeletonBlock(width: 120, height: 14),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(observedPulse, isNull);
      expect(find.byType(SkeletonBlock), findsWidgets);
      expect(find.byType(ShaderMask), findsNothing);
      // No AnimatedBuilder is mounted by SkeletonBlock in reduced-motion mode,
      // and no active Ticker transient frame callbacks are scheduled.
      expect(
        find.descendant(
          of: find.byType(SkeletonBlock),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'All reusable skeleton templates render cleanly without ShaderMask',
    (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: ShimmerSweep(
                child: ListView(
                  children: const [
                    AvatarRowSkeleton(showTrailingPill: true),
                    SizedBox(height: 12),
                    ProductCardSkeleton(
                      showLeadingCheckbox: true,
                      showTrailingPill: true,
                    ),
                    SizedBox(height: 12),
                    OrderCardSkeleton(showChipRow: true),
                    SizedBox(height: 12),
                    DetailSectionSkeleton(lineCount: 3, showDivider: true),
                    SizedBox(height: 12),
                    SettingsGroupSkeleton(rowCount: 3),
                    SizedBox(height: 12),
                    SizedBox(height: 280, child: ChatThreadSkeleton()),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        expect(find.byType(SkeletonBlock), findsWidgets);
        expect(find.byType(ShaderMask), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
