import 'dart:math';

final Random _secureRandom = Random.secure();

/// Generates [length] cryptographically secure random bytes in `0..255`.
List<int> randomSecureBytes(int length) {
  RangeError.checkNotNegative(length, 'length');
  return List<int>.generate(
    length,
    (_) => _secureRandom.nextInt(256),
    growable: false,
  );
}

/// Formats `bytes[start..end)` as a lowercase zero-padded hexadecimal string.
String bytesToHex(List<int> bytes, [int start = 0, int? end]) {
  final resolvedEnd = RangeError.checkValidRange(start, end, bytes.length);
  final buffer = StringBuffer();
  for (var i = start; i < resolvedEnd; i++) {
    buffer.write((bytes[i] & 0xff).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Generates a lowercase hexadecimal token from [byteLength] secure random bytes.
String randomHexToken(int byteLength) =>
    bytesToHex(randomSecureBytes(byteLength));
