import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/platform/oauth/oauth_launcher.dart';

class AccountFixture extends DemoAccountRepository {
  String nextUsername = 'first';
  final openedPages = <AccountWebPage>[];
  final requestedAuthModes = <AuthMode>[];

  @override
  Future<AuthenticatedUser> authorize({
    AuthMode authMode = AuthMode.login,
  }) async {
    requestedAuthModes.add(authMode);
    final username = nextUsername;
    return AuthenticatedUser(
      UserProfile(username == 'second' ? 2 : 1, username, '', '', ''),
      'opaque.$username.credential',
    );
  }

  @override
  Future<UserProfile> restore(String credential) async =>
      const UserProfile(1, 'first', '', '', '');

  @override
  Future<void> openWebPage(AccountWebPage page) async {
    openedPages.add(page);
  }
}

extension SessionFixtureLogin on Session {
  Future<void> login(String username, [String _ = '']) {
    final repository = accounts;
    if (repository is AccountFixture) {
      repository.nextUsername = username;
    }
    return authorize();
  }
}

class FakeOAuthLauncher implements OAuthLauncher {
  FakeOAuthLauncher({Uri? redirectUri, this.onAuthorizeOpened})
    : _redirectUri = redirectUri ?? Uri.parse('eypa://oauth/callback');

  final Uri _redirectUri;
  final void Function(Uri authorizeUrl, FakeOAuthLauncher launcher)?
  onAuthorizeOpened;
  final openedUrls = <Uri>[];
  final _callbacks = StreamController<Uri>.broadcast();
  final _paymentCallbacks = StreamController<Uri>.broadcast();
  bool disposed = false;

  @override
  Future<Uri> callbackUri() async => _redirectUri;

  @override
  Future<Uri> paymentReturnUri() async =>
      Uri(scheme: _redirectUri.scheme, host: 'payment', path: '/return');

  @override
  Future<void> openBrowser(Uri url) async {
    openedUrls.add(url);
    if (url.path == '/oauth/authorize') {
      onAuthorizeOpened?.call(url, this);
    }
  }

  void emitCallback(Uri callback) {
    if (!disposed) _callbacks.add(callback);
  }

  void emitPaymentCallback(Uri callback) {
    if (!disposed) _paymentCallbacks.add(callback);
  }

  @override
  Stream<Uri> get callbacks => _callbacks.stream;

  @override
  Stream<Uri> get paymentCallbacks => _paymentCallbacks.stream;

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    unawaited(_callbacks.close());
    unawaited(_paymentCallbacks.close());
  }
}
