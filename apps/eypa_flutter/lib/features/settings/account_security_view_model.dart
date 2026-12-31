import 'package:flutter/services.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/active_session.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/account_repository.dart';

class AccountSecurityViewModel extends SessionViewModel {
  AccountSecurityViewModel(this.accounts, Session session) : super(session);

  final AccountRepository accounts;

  List<ActiveSession> _sessions = const [];
  bool _loading = false;
  bool _hasLoaded = false;
  String? _error;
  Set<String> _revokingIds = const {};
  bool _revokingOthers = false;
  bool _openingWebPage = false;

  List<ActiveSession> get sessions => _sessions;
  bool get loading => _loading;
  bool get hasLoaded => _hasLoaded;
  String? get error => _error;
  bool get revokingOthers => _revokingOthers;
  bool get openingWebPage => _openingWebPage;
  bool isRevoking(String sessionId) => _revokingIds.contains(sessionId);

  ActiveSession? get currentSession {
    for (final item in _sessions) {
      if (item.current) return item;
    }
    return null;
  }

  List<ActiveSession> get otherSessions =>
      _sessions.where((item) => !item.current).toList(growable: false);

  bool get hasOtherSessions => _sessions.any((item) => !item.current);

  Future<void> load() async {
    if (!isLoggedIn) {
      _sessions = const [];
      _loading = false;
      _hasLoaded = false;
      _error = null;
      if (!disposed) notifyListeners();
      return;
    }
    final opRevision = revision;
    _loading = true;
    _error = null;
    if (!disposed) notifyListeners();
    try {
      final fetched = await accounts.listActiveSessions();
      if (disposed || opRevision != revision) return;
      _sessions = _sortCurrentFirst(fetched);
      _hasLoaded = true;
      _loading = false;
      notifyListeners();
    } catch (exception) {
      if (disposed || opRevision != revision) return;
      _error = formatUserError(exception, fallback: '加载登录设备列表失败，请稍后重试');
      _loading = false;
      notifyListeners();
    }
  }

  /// Revokes a single non-current session. Returns `null` on success, or an
  /// error message if the action was rejected or failed.
  Future<String?> revokeSession(ActiveSession target) async {
    if (!isLoggedIn) return '请先登录';
    if (target.current) return '当前设备会话不可单独下线，请使用退出登录';
    if (_revokingOthers || _revokingIds.contains(target.id)) return null;
    final opRevision = revision;
    _revokingIds = {..._revokingIds, target.id};
    if (!disposed) notifyListeners();
    try {
      await accounts.revokeSession(target.id);
      if (disposed || opRevision != revision) return null;
      _sessions = _sessions
          .where((item) => item.id != target.id)
          .toList(growable: false);
      return null;
    } catch (exception) {
      if (disposed || opRevision != revision) return null;
      return formatUserError(exception, fallback: '下线设备失败，请稍后重试');
    } finally {
      if (!disposed && opRevision == revision) {
        _revokingIds = {..._revokingIds}..remove(target.id);
        notifyListeners();
      }
    }
  }

  /// Revokes all active sessions except the current device. Returns `null` on
  /// success, or an error message on failure.
  Future<String?> revokeOtherSessions() async {
    if (!isLoggedIn) return '请先登录';
    if (!hasOtherSessions || _revokingOthers) return null;
    final opRevision = revision;
    _revokingOthers = true;
    if (!disposed) notifyListeners();
    try {
      await accounts.revokeOtherSessions();
      if (disposed || opRevision != revision) return null;
      _sessions = _sessions
          .where((item) => item.current)
          .toList(growable: false);
      return null;
    } catch (exception) {
      if (disposed || opRevision != revision) return null;
      return formatUserError(exception, fallback: '下线其他设备失败，请稍后重试');
    } finally {
      if (!disposed && opRevision == revision) {
        _revokingOthers = false;
        notifyListeners();
      }
    }
  }

  /// Opens the web Account Security page (`/account/security`) in the system
  /// browser so password and email changes stay inside the first-party web
  /// security boundary. Returns `null` on success, or an error message on
  /// failure.
  Future<String?> openWebSecurityPage() async {
    if (!isLoggedIn) return '请先登录';
    if (_openingWebPage) return null;
    final opRevision = revision;
    _openingWebPage = true;
    if (!disposed) notifyListeners();
    try {
      await accounts.openWebPage(AccountWebPage.accountSecurity);
      return null;
    } on MissingPluginException {
      return '当前平台暂不支持打开系统浏览器';
    } on PlatformException catch (exception) {
      return exception.message ?? '无法打开系统浏览器';
    } catch (exception) {
      return formatUserError(exception, fallback: '无法打开网页安全中心，请稍后重试');
    } finally {
      if (!disposed && opRevision == revision) {
        _openingWebPage = false;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    _sessions = const [];
    _loading = false;
    _hasLoaded = false;
    _error = null;
    _revokingIds = const {};
    _revokingOthers = false;
    _openingWebPage = false;
  }

  static List<ActiveSession> _sortCurrentFirst(List<ActiveSession> input) {
    final current = <ActiveSession>[];
    final others = <ActiveSession>[];
    for (final item in input) {
      if (item.current) {
        current.add(item);
      } else {
        others.add(item);
      }
    }
    return List<ActiveSession>.unmodifiable([...current, ...others]);
  }
}
