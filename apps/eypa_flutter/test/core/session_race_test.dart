import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';

class LateRestore extends AccountFixture {
  final restored = Completer<UserProfile>(), entered = Completer<void>();
  @override
  Future<UserProfile> restore(String credential) {
    entered.complete();
    return restored.future;
  }
}

void main() {
  test(
    'a late unauthorized restore never logs out a newer authenticated account',
    () async {
      final accounts = LateRestore(), store = MemoryTokenStore();
      await store.write('old');
      final session = Session(accounts, store);
      addTearDown(session.dispose);
      final restoring = session.restore();
      await accounts.entered.future;
      await session.login('second', 'password');
      accounts.restored.completeError(
        const ApiException('expired', statusCode: 401),
      );
      await restoring;
      expect(session.profile!.id, 2);
      expect(session.token, 'opaque.second.credential');
      expect(await store.read(), session.token);
    },
  );
}
