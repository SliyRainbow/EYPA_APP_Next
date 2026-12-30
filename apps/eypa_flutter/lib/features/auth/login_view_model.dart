import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/auth/session.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/user_profile.dart';

class LoginViewModel extends ChangeNotifier {
  LoginViewModel(this.session);
  final Session session;
  bool busy = false, openingPage = false, _disposed = false;
  String? error, message;

  Future<bool> authorize({AuthMode authMode = AuthMode.login}) async {
    if (busy || openingPage || _disposed) return false;
    busy = true;
    error = null;
    message = null;
    notifyListeners();
    try {
      await session.authorize(authMode: authMode);
      return session.isLoggedIn && !_disposed;
    } on MissingPluginException {
      error = '当前平台暂不支持安全授权登录';
      return false;
    } on PlatformException catch (exception) {
      error = exception.code == 'secure_storage'
          ? '安全存储不可用，请稍后重试'
          : (exception.message ?? '无法启动系统浏览器，请检查默认浏览器设置');
      return false;
    } on ApiException catch (exception) {
      if (exception.errorCode == 'access_denied') {
        message = exception.message;
      } else {
        error = exception.message;
      }
      return false;
    } catch (exception) {
      error = formatUserError(exception, fallback: '登录失败，请稍后重试');
      return false;
    } finally {
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void cancel() {
    if (!busy || _disposed) return;
    session.cancelAuthorization();
  }

  Future<void> openWebPage(AccountWebPage page) async {
    if (busy || openingPage || _disposed) return;
    openingPage = true;
    error = null;
    message = null;
    notifyListeners();
    try {
      await session.openWebPage(page);
    } on MissingPluginException {
      if (!_disposed) error = '当前平台暂不支持打开系统浏览器';
    } on PlatformException catch (exception) {
      if (!_disposed) {
        error = exception.message ?? '无法打开系统浏览器';
      }
    } catch (exception) {
      if (!_disposed) {
        error = formatUserError(exception, fallback: '无法打开页面，请稍后重试');
      }
    } finally {
      if (!_disposed) {
        openingPage = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    session.cancelAuthorization();
    super.dispose();
  }
}
