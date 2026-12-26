import 'dart:async';

/// System-browser OAuth 2.0 navigation and custom-scheme callback bridge.
///
/// Keeping authorization inside the user's system browser prevents the native
/// application from ever touching account passwords or first-party web cookies.
abstract interface class OAuthLauncher {
  /// Returns the exact redirect URI registered by the running host package
  /// (for example `eypa://oauth/callback` or `eypa-dev://oauth/callback`).
  Future<Uri> callbackUri();

  /// Opens an HTTPS web page (authorization consent, registration, or password
  /// recovery) in the user's system browser.
  Future<void> openBrowser(Uri url);

  /// Emits validated callback URIs delivered to the host process, including a
  /// buffered cold-start callback if the OS recreated the process on return.
  Stream<Uri> get callbacks;

  void dispose();
}

class UnsupportedOAuthLauncher implements OAuthLauncher {
  const UnsupportedOAuthLauncher();

  @override
  Future<Uri> callbackUri() async => Uri.parse('eypa://oauth/callback');

  @override
  Future<void> openBrowser(Uri url) =>
      Future.error(StateError('当前平台不支持打开系统浏览器进行授权'));

  @override
  Stream<Uri> get callbacks => const Stream<Uri>.empty();

  @override
  void dispose() {}
}
