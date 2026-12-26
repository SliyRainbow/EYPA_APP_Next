import 'dart:convert';
import 'token_store.dart';

/// Keep credentials bound to their backend/environment even if an installed
/// development app is rebuilt with a different API origin.
class ScopedTokenStore implements TokenStore {
  ScopedTokenStore(this.store, this.namespace);
  final TokenStore store;
  final String namespace;
  @override
  Future<String?> read() async {
    final record = await store.read();
    if (record == null) return null;
    try {
      final value = jsonDecode(record);
      if (value is! Map ||
          value['namespace'] != namespace ||
          value['credential'] is! String) {
        return null;
      }
      return value['credential'] as String;
    } on FormatException {
      // Legacy unscoped credentials require a fresh login; never send them to
      // a backend whose ownership cannot be established.
      return null;
    }
  }

  @override
  Future<void> write(String token) =>
      store.write(jsonEncode({'namespace': namespace, 'credential': token}));
  @override
  Future<void> clear() => store.clear();
}
