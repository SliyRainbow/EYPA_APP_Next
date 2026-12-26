import '../support/account_fixture.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'dart:async';

import 'package:eypa/core/auth/session.dart';

import 'package:flutter_test/flutter_test.dart';

class FailingStore extends MemoryTokenStore {
  @override
  Future<void> write(String token) async =>
      throw StateError('Storage unavailable');
}

class GatedStore extends MemoryTokenStore {
  final entered = Completer<void>(), release = Completer<void>();
  bool gate = true;
  @override
  Future<void> write(String token) async {
    if (gate) {
      gate = false;
      entered.complete();
      await release.future;
    }
    await super.write(token);
  }
}

void main() {
  test('secure persistence failure cannot activate a login', () async {
    final session = Session(AccountFixture(), FailingStore());
    addTearDown(() {
      session.dispose();
    });
    await expectLater(session.login('first', 'password'), throwsStateError);
    expect(session.isLoggedIn, isFalse);
    expect(session.generation, 0);
  });
  test(
    'logout during persistence clears stored token and never restores old identity',
    () async {
      final store = GatedStore();
      final session = Session(AccountFixture(), store);
      addTearDown(() {
        session.dispose();
      });
      final login = session.login('first', 'password');
      await store.entered.future;
      final logout = session.logout();
      store.release.complete();
      await login;
      await logout;
      expect(session.isLoggedIn, isFalse);
      expect(await store.read(), isNull);
    },
  );
  test(
    'a newer login cannot be erased by completion of an older write',
    () async {
      final store = GatedStore();
      final session = Session(AccountFixture(), store);
      addTearDown(() {
        session.dispose();
      });
      final first = session.login('first', 'password');
      await store.entered.future;
      final second = session.login('second', 'password');
      store.release.complete();
      await first;
      await second;
      expect(session.token, 'opaque.second.credential');
      expect(await store.read(), session.token);
    },
  );
  test(
    'restore changes the identity namespace before exposing private content',
    () async {
      final store = MemoryTokenStore();
      await store.write('opaque.first.credential');
      final restored = Session(AccountFixture(), store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.generation, 1);
      expect(restored.isLoggedIn, isTrue);
    },
  );
}
