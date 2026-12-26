import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/resources/resource_card.dart';
import 'package:eypa/design_system/components/user_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'search expands from the right before focusing and collapses on cancel',
    (tester) async {
      final deps = AppDependencies.create(demo: true);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('搜索'));
      await tester.pump();
      final reveal = find.byKey(const ValueKey('discover-search-reveal'));
      final initial = tester.getRect(reveal);
      final field = tester.widget<SearchBar>(find.byType(SearchBar));
      expect(field.focusNode!.hasFocus, isFalse);
      await tester.pump(const Duration(milliseconds: 100));
      final middle = tester.getRect(reveal);
      expect(middle.width, greaterThan(initial.width));
      expect(middle.left, lessThan(initial.left));
      expect(field.focusNode!.hasFocus, isFalse);
      await tester.pumpAndSettle();
      final expanded = tester.getRect(reveal);
      expect(expanded.width, greaterThan(middle.width));
      expect(field.focusNode!.hasFocus, isTrue);
      await tester.tap(find.text('取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getSize(reveal).width, lessThan(expanded.width));
      expect(field.focusNode!.hasFocus, isFalse);
      await tester.pumpAndSettle();
      expect(find.byType(SearchBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('leaving during search expansion cannot reopen the keyboard', (
    tester,
  ) async {
    final deps = AppDependencies.create(demo: true);
    addTearDown(deps.dispose);
    await tester.pumpWidget(EypaApp(dependencies: deps, restoreSession: false));
    await tester.pumpAndSettle();
    final firstCard = find.byType(ResourceCard).first;
    expect(
      find.descendant(of: firstCard, matching: find.byType(UserAvatar)),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final field = tester.widget<SearchBar>(find.byType(SearchBar));
    await tester.tap(find.text('社区').last);
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'inline search focuses, filters and restores category at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final deps = AppDependencies.create(demo: true);
        addTearDown(deps.dispose);
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SearchBar), findsNothing);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is AssetImage &&
                (widget.image as AssetImage).assetName ==
                    'assets/brand/eypa-logo.webp',
          ),
          findsNothing,
        );
        expect(tester.getCenter(find.byTooltip('搜索')).dx, greaterThan(300));
        final music = find.widgetWithText(Tab, '音乐');
        await tester.ensureVisible(music);
        await tester.tap(music);
        await tester.pumpAndSettle();
        expect(find.byType(ResourceCard), findsOneWidget);
        expect(find.text('Winter Wrap Up'), findsOneWidget);
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<SearchBar>(find.byType(SearchBar)).focusNode!.hasFocus,
          isTrue,
        );
        // Opening search stays in the existing toolbar and root route.
        expect(tester.getTopLeft(find.byType(SearchBar)).dy, lessThan(60));
        await tester.tap(find.byTooltip('搜索类型'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<int>, '视频'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Snowdrop');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.text('Snowdrop · 雪花莲'), findsOneWidget);
        expect(find.text('Winter Wrap Up'), findsNothing);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SearchBar>(find.byType(SearchBar)).focusNode!.hasFocus,
          isFalse,
        );
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(SearchBar), findsNothing);
        expect(find.text('Winter Wrap Up'), findsOneWidget);
        expect(find.text('Snowdrop · 雪花莲'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'search back handling and focus only apply to the visible destination',
    (tester) async {
      final deps = AppDependencies.create(demo: true);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      final field = tester.widget<SearchBar>(find.byType(SearchBar));
      await tester.tap(find.text('社区').last);
      await tester.pumpAndSettle();
      expect(field.focusNode!.hasFocus, isFalse);
      final route = ModalRoute.of(tester.element(find.byType(NavigationBar)))!;
      expect(route.popDisposition, RoutePopDisposition.bubble);
      await tester.tap(find.text('首页').last);
      await tester.pumpAndSettle();
      expect(route.popDisposition, RoutePopDisposition.doNotPop);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SearchBar), findsNothing);
      await tester.longPress(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.text('搜索'), findsOneWidget);
      await tester.tap(find.text('社区').last);
      await tester.pumpAndSettle();
      expect(find.text('搜索'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('standard navigation opens community and retains home feed', (
    tester,
  ) async {
    final deps = AppDependencies.create(demo: true);
    addTearDown(deps.dispose);
    await tester.pumpWidget(EypaApp(dependencies: deps, restoreSession: false));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.text('社区').last);
    await tester.pumpAndSettle();
    expect(find.text('最近看了哪些喜欢的作品？'), findsOneWidget);
    await tester.tap(find.text('首页').last);
    await tester.pumpAndSettle();
    expect(find.text('小马驹和朋友：梦游之行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('video detail places player above title and episodes', (
    tester,
  ) async {
    final deps = AppDependencies.create(demo: true);
    addTearDown(deps.dispose);
    await tester.pumpWidget(EypaApp(dependencies: deps, restoreSession: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小马驹和朋友：梦游之行'));
    await tester.pumpAndSettle();
    final player = tester.getTopLeft(find.byType(PlayerPanel));
    final title = tester.getTopLeft(find.text('小马驹和朋友：梦游之行').last);
    expect(player.dy, lessThan(title.dy));
    final overview = find.byKey(const PageStorageKey('resource-overview'));
    await tester.drag(overview, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('1/2 · 第一集'));
    await tester.pumpAndSettle();
    expect(find.text('第一集'), findsOneWidget);
    expect(find.text('第二集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final size in [
    const Size(360, 800),
    const Size(900, 600),
    const Size(1280, 900),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('responsive navigation and feed: $size text scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final deps = AppDependencies.create(demo: true);
        addTearDown(deps.dispose);
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(size.width >= 840 ? NavigationRail : NavigationBar),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -700),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('dark theme retains material color contrast and navigation', (
    tester,
  ) async {
    final deps = AppDependencies.create(demo: true);
    addTearDown(deps.dispose);
    await tester.pumpWidget(
      EypaApp(
        dependencies: deps,
        restoreSession: false,
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(NavigationBar));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(tester.takeException(), isNull);
  });
}
