import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// RFC 7636 PKCE (`S256`) challenge generator for public OAuth 2.0 clients.
class NextPkce {
  const NextPkce({
    required this.verifier,
    required this.challenge,
    required this.state,
  });

  final String verifier;
  final String challenge;
  final String state;

  factory NextPkce.generate({Random? random}) {
    final rng = random ?? Random.secure();
    final verifier = _base64UrlNoPad(_randomBytes(rng, 32));
    final state = _base64UrlNoPad(_randomBytes(rng, 24));
    return NextPkce(
      verifier: verifier,
      challenge: challengeOf(verifier),
      state: state,
    );
  }

  static String challengeOf(String verifier) =>
      _base64UrlNoPad(sha256.convert(ascii.encode(verifier)).bytes);

  static Uint8List _randomBytes(Random rng, int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = rng.nextInt(256);
    }
    return bytes;
  }

  static String _base64UrlNoPad(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');
}
