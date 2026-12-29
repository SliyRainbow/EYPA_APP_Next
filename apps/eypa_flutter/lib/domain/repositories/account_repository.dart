import 'package:eypa/domain/models/active_session.dart';
import 'package:eypa/domain/models/user_profile.dart';

abstract interface class AccountRepository {
  Future<AuthenticatedUser> authorize({AuthMode authMode = AuthMode.login});
  Future<UserProfile> restore(String credential);
  Future<void> openWebPage(AccountWebPage page);
  void cancelAuthorization();
  Future<List<ActiveSession>> listActiveSessions();
  Future<void> revokeSession(String sessionId);
  Future<void> revokeOtherSessions();
}

abstract interface class RenewableAccountRepository
    implements AccountRepository {
  bool needsRenewal(String credential);
  Future<String> renew(String credential);
  Future<void> revoke(String credential);
}
