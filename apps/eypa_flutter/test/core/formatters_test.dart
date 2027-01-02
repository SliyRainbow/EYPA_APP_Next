import 'package:eypa/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatDurationMs', () {
    test('returns null for null or non-positive durations', () {
      expect(formatDurationMs(null), isNull);
      expect(formatDurationMs(0), isNull);
      expect(formatDurationMs(-1000), isNull);
    });

    test('formats sub-hour durations with zero-padded minutes by default', () {
      expect(formatDurationMs(100), '00:00');
      expect(formatDurationMs(500), '00:01');
      expect(formatDurationMs(45000), '00:45');
      expect(formatDurationMs(571000), '09:31');
      expect(formatDurationMs(3599400), '59:59');
    });

    test('formats hour-long durations as H:MM:SS by default', () {
      expect(formatDurationMs(3600000), '1:00:00');
      expect(formatDurationMs(3661000), '1:01:01');
      expect(formatDurationMs(36000000), '10:00:00');
    });

    test('supports compact M:SS mode used by episode picker', () {
      expect(
        formatDurationMs(null, padMinutes: false, includeHours: false),
        isNull,
      );
      expect(
        formatDurationMs(0, padMinutes: false, includeHours: false),
        isNull,
      );
      expect(
        formatDurationMs(45000, padMinutes: false, includeHours: false),
        '0:45',
      );
      expect(
        formatDurationMs(571000, padMinutes: false, includeHours: false),
        '9:31',
      );
      expect(
        formatDurationMs(3661000, padMinutes: false, includeHours: false),
        '61:01',
      );
    });
  });

  group('formatCompactNumber', () {
    test('keeps numbers below 10000 as plain integers', () {
      expect(formatCompactNumber(0), '0');
      expect(formatCompactNumber(42), '42');
      expect(formatCompactNumber(9999), '9999');
    });

    test('formats numbers at or above 10000 with 万 suffix', () {
      expect(formatCompactNumber(10000), '1.0万');
      expect(formatCompactNumber(12500), '1.3万');
      expect(formatCompactNumber(123456), '12.3万');
    });
  });

  group('formatBalance', () {
    test('returns 0 for empty, blank, non-numeric, or non-finite values', () {
      expect(formatBalance(''), '0');
      expect(formatBalance('   '), '0');
      expect(formatBalance('abc'), '0');
      expect(formatBalance('NaN'), '0');
      expect(formatBalance('Infinity'), '0');
      expect(formatBalance('-Infinity'), '0');
    });

    test('omits decimals for whole numbers and trims whitespace', () {
      expect(formatBalance('0'), '0');
      expect(formatBalance('0.00'), '0');
      expect(formatBalance(' 120 '), '120');
      expect(formatBalance('42.0'), '42');
    });

    test('formats fractional values to two decimal places', () {
      expect(formatBalance('12.5'), '12.50');
      expect(formatBalance(' 9.996 '), '10.00');
      expect(formatBalance('3.14159'), '3.14');
      expect(formatBalance('-5.5'), '-5.50');
    });
  });

  group('formatMoneyCents', () {
    test(
      'formats zero, positive, and negative cents without currency symbol',
      () {
        expect(formatMoneyCents(0), '0.00');
        expect(formatMoneyCents(5), '0.05');
        expect(formatMoneyCents(100), '1.00');
        expect(formatMoneyCents(10790), '107.90');
        expect(formatMoneyCents(-5), '-0.05');
        expect(formatMoneyCents(-505), '-5.05');
      },
    );
  });

  group('formatDualCurrency', () {
    test('formats cash-only quotes and orders', () {
      expect(
        formatDualCurrency(
          amount: '150.00',
          points: 0,
          cashPayable: true,
          pointsPayable: false,
        ),
        '¥150.00',
      );
      expect(formatDualCurrency(amount: '68', points: 0), '¥68.00');
    });

    test('omits ¥0.00 on points-only quotes and orders', () {
      expect(
        formatDualCurrency(
          amount: '0.00',
          points: 340,
          cashPayable: false,
          pointsPayable: true,
        ),
        '340 积分',
      );
      expect(formatDualCurrency(amount: '0.00', points: 340), '340 积分');
      expect(formatDualCurrency(amount: null, points: 120), '120 积分');
    });

    test('formats dual-payable cash and points values together', () {
      expect(
        formatDualCurrency(
          amount: '50.00',
          points: 500,
          cashPayable: true,
          pointsPayable: true,
        ),
        '¥50.00 / 500 积分',
      );
      expect(
        formatDualCurrency(amount: '19.9', points: 200),
        '¥19.90 / 200 积分',
      );
    });
  });

  group('formatShippingFee', () {
    test('formats cash and points shipping fees without ¥0.00 leak', () {
      expect(
        formatShippingFee(
          amount: '0.00',
          points: 0,
          cashPayable: true,
          pointsPayable: false,
        ),
        '包邮 (¥0.00)',
      );
      expect(
        formatShippingFee(
          amount: '0.00',
          points: 0,
          cashPayable: false,
          pointsPayable: true,
        ),
        '包邮',
      );
      expect(
        formatShippingFee(
          amount: '0.00',
          points: 20,
          cashPayable: false,
          pointsPayable: true,
        ),
        '20 积分',
      );
      expect(
        formatShippingFee(
          amount: '8.00',
          points: 0,
          cashPayable: true,
          pointsPayable: false,
        ),
        '¥8.00',
      );
      expect(
        formatShippingFee(
          amount: '8.00',
          points: 20,
          cashPayable: true,
          pointsPayable: true,
        ),
        '¥8.00 / 20 积分',
      );
    });
  });

  group('parsePointsBalance', () {
    test('parses integer and decimal points strings safely', () {
      expect(parsePointsBalance('120'), 120);
      expect(parsePointsBalance(' 350.00 '), 350);
      expect(parsePointsBalance(''), isNull);
      expect(parsePointsBalance(null), isNull);
      expect(parsePointsBalance('abc'), isNull);
    });
  });
}
