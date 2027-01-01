import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/discard_changes_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestGuardHost extends StatefulWidget {
  const _TestGuardHost({
    required this.controller,
    this.extraController,
    this.blockPop = false,
    this.forceAllowPop = false,
    this.onBeforeDiscard,
    this.title,
    this.content,
    this.keepLabel,
    this.discardLabel,
  });

  final TextEditingController controller;
  final TextEditingController? extraController;
  final bool blockPop;
  final bool forceAllowPop;
  final bool Function()? onBeforeDiscard;
  final String? title;
  final String? content;
  final String? keepLabel;
  final String? discardLabel;

  @override
  State<_TestGuardHost> createState() => _TestGuardHostState();
}

class _TestGuardHostState extends State<_TestGuardHost> {
  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[
      widget.controller,
      if (widget.extraController != null) widget.extraController!,
    ];
    return DiscardChangesGuard(
      isDirty: () =>
          widget.controller.text.isNotEmpty ||
          (widget.extraController?.text.isNotEmpty ?? false),
      listenables: listenables,
      blockPop: widget.blockPop,
      forceAllowPop: widget.forceAllowPop,
      onBeforeDiscard: widget.onBeforeDiscard,
      title: widget.title ?? '放弃未保存的修改？',
      content: widget.content ?? '当前表单内容尚未保存，离开后将丢失已填写的内容。',
      keepLabel: widget.keepLabel ?? '继续编辑',
      discardLabel: widget.discardLabel ?? '放弃',
      child: Scaffold(
        appBar: AppBar(title: const Text('测试编辑器')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                key: const ValueKey('primary-input'),
                controller: widget.controller,
              ),
              if (widget.extraController != null)
                TextField(
                  key: const ValueKey('extra-input'),
                  controller: widget.extraController,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

void main() {
  group('DiscardChangesGuard', () {
    testWidgets('pops immediately when clean without showing dialog', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _TestGuardHost(controller: controller),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('测试编辑器'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的修改？'), findsNothing);
      expect(find.text('测试编辑器'), findsNothing);
    });

    testWidgets(
      'tracks listenable dirty transitions, keeps on cancel, and pops on discard with custom copy',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _TestGuardHost(
                        controller: controller,
                        title: '自定义标题',
                        content: '自定义提示内容',
                        keepLabel: '留在这里',
                        discardLabel: '确认离开',
                      ),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();

        // Typing flips dirty -> true via listenable subscription.
        await tester.enterText(
          find.byKey(const ValueKey('primary-input')),
          '草稿内容',
        );
        await tester.pump();

        // Clearing reverts dirty -> false so pop succeeds immediately.
        await tester.enterText(find.byKey(const ValueKey('primary-input')), '');
        await tester.pump();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('自定义标题'), findsNothing);
        expect(find.text('测试编辑器'), findsNothing);

        // Re-open, make dirty, test keep then discard.
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('primary-input')),
          '未保存草稿',
        );
        await tester.pump();

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('自定义标题'), findsOneWidget);
        expect(find.text('自定义提示内容'), findsOneWidget);

        await tester.tap(find.text('留在这里'));
        await tester.pumpAndSettle();
        expect(find.text('测试编辑器'), findsOneWidget);
        expect(find.text('未保存草稿'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认离开'));
        await tester.pumpAndSettle();
        expect(find.text('测试编辑器'), findsNothing);
      },
    );

    testWidgets(
      'guards against rapid double-back so only one confirmation dialog opens',
      (tester) async {
        final controller = TextEditingController(text: '已修改');
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _TestGuardHost(controller: controller),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();

        // Trigger two back events before pumping animations to simulate rapid double-back.
        final popScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(popScope.canPop, isFalse);
        popScope.onPopInvokedWithResult?.call(false, null);
        popScope.onPopInvokedWithResult?.call(false, null);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.text('测试编辑器'), findsNothing);
      },
    );

    testWidgets('blockPop blocks dismissal without showing discard dialog', (
      tester,
    ) async {
      final controller = TextEditingController(text: '已修改');
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        _TestGuardHost(controller: controller, blockPop: true),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('测试编辑器'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets(
      'forceAllowPop allows immediate dismissal even when dirty and blockPop is true',
      (tester) async {
        final controller = TextEditingController(text: '已修改');
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _TestGuardHost(
                        controller: controller,
                        blockPop: true,
                        forceAllowPop: true,
                      ),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('测试编辑器'), findsNothing);
      },
    );

    testWidgets('onBeforeDiscard intercepts back before checking dirty state', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var panelOpen = true;
      var interceptedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => StatefulBuilder(
                      builder: (context, setState) => _TestGuardHost(
                        controller: controller,
                        onBeforeDiscard: panelOpen
                            ? () {
                                interceptedCount++;
                                setState(() => panelOpen = false);
                                return true;
                              }
                            : null,
                      ),
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // First back closes panel without popping or prompting.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(interceptedCount, 1);
      expect(panelOpen, isFalse);
      expect(find.text('测试编辑器'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      // Second back pops immediately since form is clean.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('测试编辑器'), findsNothing);
    });

    testWidgets(
      'updates listenable subscriptions in didUpdateWidget and unsubscribes on dispose',
      (tester) async {
        final primary = TextEditingController();
        final extra = TextEditingController();
        addTearDown(primary.dispose);
        addTearDown(extra.dispose);

        var includeExtra = false;
        late StateSetter outerSetState;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => StatefulBuilder(
                        builder: (context, setState) {
                          outerSetState = setState;
                          return _TestGuardHost(
                            controller: primary,
                            extraController: includeExtra ? extra : null,
                          );
                        },
                      ),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();

        // Add extra controller dynamically via didUpdateWidget.
        outerSetState(() => includeExtra = true);
        await tester.pump();
        await tester.enterText(find.byKey(const ValueKey('extra-input')), '新增');
        await tester.pump();

        expect(
          tester
              .widget<PopScope<Object?>>(
                find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
              )
              .canPop,
          isFalse,
        );

        // Remove extra controller dynamically and verify guard reverts to clean.
        outerSetState(() => includeExtra = false);
        await tester.pump();
        expect(
          tester
              .widget<PopScope<Object?>>(
                find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
              )
              .canPop,
          isTrue,
        );

        // Pop cleanly and verify mutating controllers after dispose does not throw.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('测试编辑器'), findsNothing);

        primary.text = 'after-dispose';
        extra.text = 'after-dispose';
      },
    );
  });
}
