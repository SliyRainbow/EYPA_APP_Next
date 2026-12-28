import 'dart:ui';
import 'package:eypa/core/utils/color_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseHexColor', () {
    test('parses valid 6-digit hex strings with or without #', () {
      expect(parseHexColor('#FF6B81'), const Color(0xFFFF6B81));
      expect(parseHexColor('ff6b81'), const Color(0xFFFF6B81));
      expect(parseHexColor('  #00AA55  '), const Color(0xFF00AA55));
      expect(parseHexColor('#000000'), const Color(0xFF000000));
    });

    test('returns default white fallback for invalid inputs', () {
      expect(parseHexColor(''), const Color(0xFFFFFFFF));
      expect(parseHexColor('#FFF'), const Color(0xFFFFFFFF));
      expect(parseHexColor('#12345678'), const Color(0xFFFFFFFF));
      expect(parseHexColor('#GGGGGG'), const Color(0xFFFFFFFF));
      expect(parseHexColor('not-a-color'), const Color(0xFFFFFFFF));
      expect(parseHexColor('#-12345'), const Color(0xFFFFFFFF));
    });

    test('returns custom fallback for invalid inputs', () {
      const fallback = Color(0xFF6750A4);
      expect(parseHexColor('', fallback: fallback), fallback);
      expect(parseHexColor('#XYZ123', fallback: fallback), fallback);
      expect(parseHexColor('12345', fallback: fallback), fallback);
    });
  });
}
