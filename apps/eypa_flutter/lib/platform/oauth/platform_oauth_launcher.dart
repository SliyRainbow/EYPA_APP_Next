import 'dart:async';
import 'package:flutter/services.dart';
import 'oauth_launcher.dart';

class PlatformOAuthLauncher implements OAuthLauncher {
  PlatformOAuthLauncher({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('cn.eqmemory.eypa/oauth') {
    _channel.setMethodCallHandler(_handleCall);
  }

  static const _overrideRedirectUri = String.fromEnvironment(
    'EYPA_OAUTH_REDIRECT_URI',
  );

  final MethodChannel _channel;
  final _callbacks = StreamController<Uri>.broadcast();
  final _paymentCallbacks = StreamController<Uri>.broadcast();
  bool _initialConsumed = false;
  bool _disposed = false;

  void _ensureInitialConsumed() {
    if (!_initialConsumed && !_disposed) {
      _initialConsumed = true;
      unawaited(_consumeInitial());
    }
  }

  @override
  Stream<Uri> get callbacks {
    _ensureInitialConsumed();
    return _callbacks.stream;
  }

  @override
  Stream<Uri> get paymentCallbacks {
    _ensureInitialConsumed();
    return _paymentCallbacks.stream;
  }

  Future<void> _consumeInitial() async {
    try {
      final raw = await _channel.invokeMethod<String>('consumeInitialCallback');
      _deliver(raw);
    } on MissingPluginException {
      /* Host platforms without native OAuth registration stay quiet until invoked. */
    } on PlatformException {
      /* Ignore malformed launch intents rather than crashing startup. */
    }
  }

  Future<dynamic> _handleCall(MethodCall call) async {
    if (call.method == 'onCallback' && call.arguments is String) {
      _deliver(call.arguments as String);
    }
    return null;
  }

  void _deliver(String? raw) {
    if (_disposed || raw == null || raw.isEmpty || raw.length > 4096) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    if (isAllowedCallbackUri(uri)) {
      _callbacks.add(uri);
    } else if (isAllowedPaymentReturnUri(uri)) {
      _paymentCallbacks.add(uri);
    }
  }

  @override
  Future<Uri> callbackUri() async {
    if (_overrideRedirectUri.isNotEmpty) {
      final parsed = Uri.tryParse(_overrideRedirectUri);
      if (parsed != null && isAllowedCallbackUri(parsed, allowQuery: false)) {
        return parsed;
      }
      throw PlatformException(code: 'oauth_config', message: '自定义回调地址格式无效');
    }
    final raw = await _channel.invokeMethod<String>('callbackUri');
    final parsed = raw == null ? null : Uri.tryParse(raw);
    if (parsed == null || !isAllowedCallbackUri(parsed, allowQuery: false)) {
      throw PlatformException(code: 'oauth_config', message: '客户端回调地址不可用');
    }
    return parsed;
  }

  @override
  Future<Uri> paymentReturnUri() async {
    final oauthCallback = await callbackUri();
    final uri = Uri(
      scheme: oauthCallback.scheme,
      host: 'payment',
      path: '/return',
    );
    if (!isAllowedPaymentReturnUri(uri, allowQuery: false)) {
      throw PlatformException(code: 'payment_config', message: '支付回跳地址不可用');
    }
    return uri;
  }

  @override
  Future<void> openBrowser(Uri url) async {
    if (OAuthLauncher.parseValidHttpsLaunchUrl(url.toString()) == null) {
      throw PlatformException(code: 'oauth_url', message: '外部页面地址无效');
    }
    await _channel.invokeMethod<void>('openBrowser', {'url': url.toString()});
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    unawaited(_callbacks.close());
    unawaited(_paymentCallbacks.close());
  }

  static bool isAllowedCallbackUri(Uri uri, {bool allowQuery = true}) =>
      (uri.scheme == 'eypa' || uri.scheme == 'eypa-dev') &&
      uri.host == 'oauth' &&
      uri.path == '/callback' &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      (allowQuery || !uri.hasQuery);

  static bool isAllowedPaymentReturnUri(Uri uri, {bool allowQuery = true}) =>
      (uri.scheme == 'eypa' || uri.scheme == 'eypa-dev') &&
      uri.host == 'payment' &&
      uri.path == '/return' &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      (allowQuery || !uri.hasQuery);
}
