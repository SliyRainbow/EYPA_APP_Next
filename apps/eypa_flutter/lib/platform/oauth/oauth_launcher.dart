import 'dart:async';

/// System-browser OAuth 2.0 navigation and custom-scheme callback bridge.
///
/// Keeping authorization inside the user's system browser prevents the native
/// application from ever touching account passwords or first-party web cookies.
abstract interface class OAuthLauncher {
  /// Returns the exact redirect URI registered by the running host package
  /// (for example `eypa://oauth/callback` or `eypa-dev://oauth/callback`).
  Future<Uri> callbackUri();

  /// Returns the custom-scheme return target for online payment browser handoff
  /// (for example `eypa://payment/return` or `eypa-dev://payment/return`).
  Future<Uri> paymentReturnUri();

  /// Opens an HTTPS web page (authorization consent, registration, password
  /// recovery, or online payment launch) in the user's system browser.
  Future<void> openBrowser(Uri url);

  /// Emits validated OAuth callback URIs delivered to the host process,
  /// including a buffered cold-start callback if the OS recreated the process.
  Stream<Uri> get callbacks;

  /// Emits validated payment return URIs delivered to the host process
  /// (`eypa://payment/return?...` or `eypa-dev://payment/return?...`).
  Stream<Uri> get paymentCallbacks;

  void dispose();

  /// Parses and validates an HTTPS launch URL before opening the system browser.
  static Uri? parseValidHttpsLaunchUrl(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 4096) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      return null;
    }
    return uri;
  }
}

class UnsupportedOAuthLauncher implements OAuthLauncher {
  const UnsupportedOAuthLauncher();

  @override
  Future<Uri> callbackUri() async => Uri.parse('eypa://oauth/callback');

  @override
  Future<Uri> paymentReturnUri() async => Uri.parse('eypa://payment/return');

  @override
  Future<void> openBrowser(Uri url) =>
      Future.error(StateError('当前平台不支持打开系统浏览器'));

  @override
  Stream<Uri> get callbacks => const Stream<Uri>.empty();

  @override
  Stream<Uri> get paymentCallbacks => const Stream<Uri>.empty();

  @override
  void dispose() {}
}
