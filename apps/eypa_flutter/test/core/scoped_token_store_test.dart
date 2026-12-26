import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/platform/credentials/scoped_token_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a credential never crosses a backend or environment boundary',
    () async {
      final secure = MemoryTokenStore();
      final production = ScopedTokenStore(secure, 'next:https://site.example');
      final preview = ScopedTokenStore(secure, 'next:https://preview.example');
      final replacement = ScopedTokenStore(
        secure,
        'spring:https://site.example',
      );
      await production.write('opaque.credential');
      expect(await production.read(), 'opaque.credential');
      expect(await preview.read(), isNull);
      expect(await replacement.read(), isNull);
      await production.clear();
      expect(await production.read(), isNull);
    },
  );
  test('unscoped or corrupted old credentials require a fresh login', () async {
    final secure = MemoryTokenStore();
    final store = ScopedTokenStore(secure, 'next:https://site.example');
    for (final legacy in [
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      '{invalid',
      '42',
      'null',
    ]) {
      await secure.write(legacy);
      expect(await store.read(), isNull);
    }
  });
}
