import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/repositories/account_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';

class RenewableFixture extends AccountFixture
    implements RenewableAccountRepository {
  bool expiring = false;
  int refreshes = 0;
  Completer<String>? pending;
  final revoked = <String>[];
  @override
  bool needsRenewal(String credential) => expiring;
  @override
  Future<String> renew(String credential) async {
    refreshes++;
    final value = await pending!.future;
    expiring = false;
    return value;
  }

  @override
  Future<void> revoke(String credential) async {
    revoked.add(credential);
  }
}

class RenewalStore extends MemoryTokenStore {
  bool failing = false;
  @override
  Future<void> write(String token) async {
    if (failing) throw StateError('secure store unavailable');
    await super.write(token);
  }
}

void main() {
  test(
    'uncertain restore rotation is never retried using saved refresh credentials',
    () async {
      final accounts = RenewableFixture()..expiring = true;
      accounts.pending = Completer<String>();
      final store = RenewalStore();
      await store.write('saved.credential');
      final session = Session(accounts, store);
      addTearDown(session.dispose);
      final restoring = session.restore();
      await pumpEventQueue();
      accounts.pending!.completeError(
        const ApiException('network interruption'),
      );
      await restoring;
      expect(session.isLoggedIn, isFalse);
      expect(await store.read(), isNull);
      await session.restore();
      expect(accounts.refreshes, 1);
    },
  );
  test(
    'refresh rotation coalesces and persists before returning credentials',
    () async {
      final accounts = RenewableFixture(), store = RenewalStore();
      final session = Session(accounts, store);
      addTearDown(session.dispose);
      await session.login('first', 'password');
      accounts.expiring = true;
      accounts.pending = Completer<String>();
      final requests = List.generate(20, (_) => session.readyCredential());
      accounts.pending!.complete('rotated.credential');
      expect((await Future.wait(requests)).toSet(), {'rotated.credential'});
      expect(accounts.refreshes, 1);
      expect(await store.read(), 'rotated.credential');
      expect(session.generation, 1);
    },
  );
  test(
    'refresh secure-write failure clears local identity and old storage',
    () async {
      final accounts = RenewableFixture(), store = RenewalStore();
      final session = Session(accounts, store);
      addTearDown(session.dispose);
      await session.login('first', 'password');
      accounts.expiring = true;
      store.failing = true;
      accounts.pending = Completer<String>()..complete('rotated.credential');
      await expectLater(
        session.readyCredential(),
        throwsA(isA<ApiException>()),
      );
      expect(session.isLoggedIn, isFalse);
      expect(await store.read(), isNull);
    },
  );
  test(
    'a late refresh cannot replace a newer account or clear its credentials',
    () async {
      final accounts = RenewableFixture(), store = RenewalStore();
      final session = Session(accounts, store);
      addTearDown(session.dispose);
      await session.login('first', 'password');
      accounts.expiring = true;
      accounts.pending = Completer<String>();
      final renewing = session.readyCredential();
      final checked = expectLater(renewing, throwsA(isA<ApiException>()));
      await session.login('second', 'password');
      accounts.pending!.complete('old.rotation');
      await checked;
      expect(session.profile!.id, 2);
      expect(await store.read(), 'opaque.second.credential');
    },
  );
  test(
    'logout revokes only the captured account and refresh cannot restore it',
    () async {
      final accounts = RenewableFixture(), store = RenewalStore();
      final session = Session(accounts, store);
      addTearDown(session.dispose);
      await session.login('first', 'password');
      accounts.expiring = true;
      accounts.pending = Completer<String>();
      final checked = expectLater(
        session.readyCredential(),
        throwsA(isA<ApiException>()),
      );
      await session.logout();
      accounts.pending!.complete('old.rotation');
      await checked;
      expect(session.isLoggedIn, isFalse);
      expect(await store.read(), isNull);
      expect(accounts.revoked, ['opaque.first.credential']);
    },
  );
}
