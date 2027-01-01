import 'package:eypa/data/next/next_response.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('nullableMoney', () {
    test('returns null for null, empty, whitespace, and literal null', () {
      expect(nullableMoney(null), isNull);
      expect(nullableMoney(''), isNull);
      expect(nullableMoney('   '), isNull);
      expect(nullableMoney('\t\n '), isNull);
      expect(nullableMoney('null'), isNull);
      expect(nullableMoney('  null  '), isNull);
    });

    test('formats finite numeric values to two decimal places', () {
      expect(nullableMoney(0), '0.00');
      expect(nullableMoney('0'), '0.00');
      expect(nullableMoney(12), '12.00');
      expect(nullableMoney(12.5), '12.50');
      expect(nullableMoney(12.346), '12.35');
      expect(nullableMoney('  99.9  '), '99.90');
      expect(nullableMoney(-5), '-5.00');
      expect(nullableMoney('-3.1'), '-3.10');
    });

    test(
      'returns trimmed text for non-finite doubles and non-numeric text',
      () {
        expect(nullableMoney(double.nan), 'NaN');
        expect(nullableMoney(double.infinity), 'Infinity');
        expect(nullableMoney(double.negativeInfinity), '-Infinity');
        expect(nullableMoney('  NaN  '), 'NaN');
        expect(nullableMoney(' Infinity '), 'Infinity');
        expect(nullableMoney(' -Infinity '), '-Infinity');
        expect(nullableMoney('  free  '), 'free');
      },
    );
  });

  group('nullableInt', () {
    test('returns null for null, blank, literal null, decimals, and text', () {
      expect(nullableInt(null), isNull);
      expect(nullableInt(''), isNull);
      expect(nullableInt('   '), isNull);
      expect(nullableInt('null'), isNull);
      expect(nullableInt(12.5), isNull);
      expect(nullableInt('12.5'), isNull);
      expect(nullableInt(double.nan), isNull);
      expect(nullableInt(double.infinity), isNull);
      expect(nullableInt('abc'), isNull);
    });

    test('parses negative, zero, and positive integers with whitespace', () {
      expect(nullableInt(-42), -42);
      expect(nullableInt('-42'), -42);
      expect(nullableInt('  -7  '), -7);
      expect(nullableInt(0), 0);
      expect(nullableInt('0'), 0);
      expect(nullableInt('  0  '), 0);
      expect(nullableInt(123), 123);
      expect(nullableInt('123'), 123);
      expect(nullableInt('  456  '), 456);
    });
  });

  group('positiveIntOrNull', () {
    test('returns null for null, blank, non-integers, zero, and negatives', () {
      expect(positiveIntOrNull(null), isNull);
      expect(positiveIntOrNull(''), isNull);
      expect(positiveIntOrNull('   '), isNull);
      expect(positiveIntOrNull('null'), isNull);
      expect(positiveIntOrNull('1.5'), isNull);
      expect(positiveIntOrNull(double.nan), isNull);
      expect(positiveIntOrNull(double.infinity), isNull);
      expect(positiveIntOrNull(0), isNull);
      expect(positiveIntOrNull('0'), isNull);
      expect(positiveIntOrNull('  0  '), isNull);
      expect(positiveIntOrNull(-1), isNull);
      expect(positiveIntOrNull('-10'), isNull);
      expect(positiveIntOrNull('  -10  '), isNull);
    });

    test('returns positive integers including trimmed strings', () {
      expect(positiveIntOrNull(1), 1);
      expect(positiveIntOrNull('1'), 1);
      expect(positiveIntOrNull(42), 42);
      expect(positiveIntOrNull('  99  '), 99);
    });
  });
}
