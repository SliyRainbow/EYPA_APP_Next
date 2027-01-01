import 'dart:io';

import 'package:eypa/core/utils/debouncer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Debouncer', () {
    testWidgets('fires action once after delay elapses', (tester) async {
      final debouncer = Debouncer(delay: const Duration(milliseconds: 300));
      var calls = 0;

      expect(debouncer.isActive, isFalse);

      debouncer.run(() => calls++);
      expect(debouncer.isActive, isTrue);
      expect(calls, 0);

      await tester.pump(const Duration(milliseconds: 299));
      expect(calls, 0);
      expect(debouncer.isActive, isTrue);

      await tester.pump(const Duration(milliseconds: 1));
      expect(calls, 1);
      expect(debouncer.isActive, isFalse);
    });

    testWidgets('reschedules and only runs the latest action on rapid calls', (
      tester,
    ) async {
      final debouncer = Debouncer(delay: const Duration(milliseconds: 300));
      final executed = <String>[];

      debouncer.run(() => executed.add('first'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(executed, isEmpty);

      debouncer.run(() => executed.add('second'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(executed, isEmpty);
      expect(debouncer.isActive, isTrue);

      debouncer.run(() => executed.add('third'));
      await tester.pump(const Duration(milliseconds: 299));
      expect(executed, isEmpty);

      await tester.pump(const Duration(milliseconds: 1));
      expect(executed, ['third']);
      expect(debouncer.isActive, isFalse);
    });

    testWidgets('cancel prevents pending action but allows future runs', (
      tester,
    ) async {
      final debouncer = Debouncer(delay: const Duration(milliseconds: 250));
      final executed = <String>[];

      debouncer.run(() => executed.add('cancelled'));
      expect(debouncer.isActive, isTrue);

      await tester.pump(const Duration(milliseconds: 100));
      debouncer.cancel();
      expect(debouncer.isActive, isFalse);

      await tester.pump(const Duration(milliseconds: 300));
      expect(executed, isEmpty);

      debouncer.run(() => executed.add('after-cancel'));
      expect(debouncer.isActive, isTrue);

      await tester.pump(const Duration(milliseconds: 250));
      expect(executed, ['after-cancel']);
      expect(debouncer.isActive, isFalse);
    });

    testWidgets('dispose cancels pending action and ignores future runs', (
      tester,
    ) async {
      final debouncer = Debouncer(delay: const Duration(milliseconds: 200));
      var calls = 0;

      debouncer.run(() => calls++);
      expect(debouncer.isActive, isTrue);

      debouncer.dispose();
      expect(debouncer.isActive, isFalse);

      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 0);

      debouncer.run(() => calls++);
      expect(debouncer.isActive, isFalse);

      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 0);
    });

    testWidgets('supports rescheduling from inside a firing callback', (
      tester,
    ) async {
      final debouncer = Debouncer(delay: const Duration(milliseconds: 100));
      final executed = <String>[];

      debouncer.run(() {
        executed.add('first');
        debouncer.run(() => executed.add('second'));
      });

      await tester.pump(const Duration(milliseconds: 100));
      expect(executed, ['first']);
      expect(debouncer.isActive, isTrue);

      await tester.pump(const Duration(milliseconds: 100));
      expect(executed, ['first', 'second']);
      expect(debouncer.isActive, isFalse);
    });

    test('has no package:flutter imports', () {
      final source = File('lib/core/utils/debouncer.dart').readAsStringSync();
      expect(source, isNot(contains('package:flutter/')));
    });
  });
}
