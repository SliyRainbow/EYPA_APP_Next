import 'dart:async';
import 'dart:math' as math;
import 'package:eypa/design_system/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives a zero-burn-in pure-black (`#000000`) stage with an orbiting
/// low-luminance status indicator during on-device integration tests.
///
/// Updates are driven explicitly by test `pump` loops rather than an infinite
/// `Ticker`, keeping `WidgetTester.pumpAndSettle` deterministic.
class OledStageController extends ChangeNotifier {
  OledStageController([this._label = '准备测试环境']);

  String _label;
  int _ticks = 0;

  String get label => _label;
  int get ticks => _ticks;

  Alignment get alignment {
    final angle = _ticks * 0.23;
    return Alignment(
      0.72 * math.sin(angle),
      0.74 * math.cos(angle * 1.31 + 0.6),
    );
  }

  void step([String? nextLabel]) {
    if (nextLabel != null && nextLabel.isNotEmpty) {
      _label = nextLabel;
    }
    _ticks++;
    notifyListeners();
  }
}

class OledTestStage extends StatelessWidget {
  const OledTestStage({super.key, required this.controller, this.child});

  final OledStageController controller;
  final Widget? child;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark().copyWith(scaffoldBackgroundColor: Colors.black),
    home: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              if (child != null) Center(child: child),
              IgnorePointer(
                child: Align(
                  alignment: controller.alignment,
                  child: Container(
                    margin: const EdgeInsets.all(20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC121212),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0x33D4B572)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: controller.ticks.isEven
                                ? const Color(0x99D4B572)
                                : const Color(0x44D4B572),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'OLED 护屏 · ${controller.label}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0x99CFC8B8),
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Awaits [action] while periodically orbiting the low-luminance badge across
/// a pure-black `#000000` OLED canvas so pixels never remain static.
Future<T> pumpWithOledGuard<T>(
  WidgetTester tester,
  OledStageController controller,
  String label,
  Future<T> Function() action, {
  bool mountStage = true,
}) async {
  controller.step(label);
  if (mountStage) {
    await tester.pumpWidget(OledTestStage(controller: controller));
  }
  await tester.pump();
  var finished = false;
  Object? failure;
  StackTrace? trace;
  T? value;
  unawaited(
    action().then(
      (result) {
        value = result;
        finished = true;
      },
      onError: (Object error, StackTrace stack) {
        failure = error;
        trace = stack;
        finished = true;
      },
    ),
  );
  while (!finished) {
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (finished) break;
    controller.step();
    await tester.pump();
  }
  if (failure != null) {
    Error.throwWithStackTrace(failure!, trace!);
  }
  return value as T;
}

/// Leaves the OLED panel completely black (`#000000`, subpixels off) on teardown.
Future<void> clearToOledBlack(WidgetTester tester) async {
  await tester.pumpWidget(const ColoredBox(color: Colors.black));
  await tester.pump();
}
