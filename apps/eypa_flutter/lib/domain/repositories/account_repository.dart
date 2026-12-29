import 'package:eypa/domain/models/user_profile.dart';

abstract interface class AccountRepository {
  Future<AuthenticatedUser> authorize({AuthMode authMode = AuthMode.login});
  Future<UserProfile> restore(String credential);
  Future<void> openWebPage(AccountWebPage page);
  void cancelAuthorization();
}

abstract interface class RenewableAccountRepository
    implements AccountRepository {
  bool needsRenewal(String credential);
  Future<String> renew(String credential);
  Future<void> revoke(String credential);
}
