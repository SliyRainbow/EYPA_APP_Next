import 'package:eypa/core/utils/random_hex.dart';
import 'package:eypa/data/next/next_response.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('randomSecureBytes', () {
    test('returns requested number of bytes within 0..255', () {
      final bytes = randomSecureBytes(32);
      expect(bytes, hasLength(32));
      for (final byte in bytes) {
        expect(byte, inInclusiveRange(0, 255));
      }
    });

    test('returns empty list for zero length', () {
      expect(randomSecureBytes(0), isEmpty);
    });

    test('returns mutable fixed-length list for in-place bit masking', () {
      final bytes = randomSecureBytes(16);
      bytes[6] = (bytes[6] & 0x0f) | 0x40;
      expect(bytes[6] & 0xf0, 0x40);
    });

    test('throws RangeError for negative length', () {
      expect(() => randomSecureBytes(-1), throwsRangeError);
    });
  });

  group('bytesToHex', () {
    test('encodes bytes as lowercase zero-padded hex', () {
      expect(
        bytesToHex([0x00, 0x01, 0x0a, 0x0f, 0x10, 0xab, 0xff]),
        '00010a0f10abff',
      );
    });

    test('supports optional start and end slice bounds', () {
      const sample = [0x01, 0x23, 0x45, 0x67, 0x89, 0xab];
      expect(bytesToHex(sample, 1), '23456789ab');
      expect(bytesToHex(sample, 1, 4), '234567');
      expect(bytesToHex(sample, 3, 3), '');
      expect(bytesToHex(sample, 6, 6), '');
    });

    test('returns empty string for empty list', () {
      expect(bytesToHex(const []), '');
    });

    test('throws RangeError for invalid slice bounds', () {
      const sample = [0x01, 0x02, 0x03];
      expect(() => bytesToHex(sample, -1), throwsRangeError);
      expect(() => bytesToHex(sample, 0, 4), throwsRangeError);
      expect(() => bytesToHex(sample, 3, 2), throwsRangeError);
    });
  });

  group('randomHexToken', () {
    test('generates lowercase hex string of length byteLength * 2', () {
      final token = randomHexToken(12);
      expect(token, hasLength(24));
      expect(token, matches(RegExp(r'^[0-9a-f]{24}$')));
    });

    test('returns empty string for zero byteLength', () {
      expect(randomHexToken(0), '');
    });

    test('throws RangeError for negative byteLength', () {
      expect(() => randomHexToken(-1), throwsRangeError);
    });

    test('produces distinct tokens across calls', () {
      final tokens = List<String>.generate(8, (_) => randomHexToken(16));
      expect(tokens.toSet(), hasLength(tokens.length));
    });
  });

  group('nextUuidV4', () {
    test('formats valid RFC 4122 version 4 UUIDs', () {
      final uuidPattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      final generated = List<String>.generate(16, (_) => nextUuidV4());
      for (final id in generated) {
        expect(id, matches(uuidPattern));
      }
      expect(generated.toSet(), hasLength(generated.length));
    });
  });
}
