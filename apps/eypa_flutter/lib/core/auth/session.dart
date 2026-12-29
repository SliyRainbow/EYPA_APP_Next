import 'package:flutter/foundation.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/repositories/account_repository.dart';
import 'package:eypa/platform/credentials/token_store.dart';
import 'package:eypa/core/network/api_client.dart';

/// Identity transitions are independent of the backend's account wire format.
class Session extends ChangeNotifier {
  Session(this.accounts, this._store);
  final AccountRepository accounts;
  final TokenStore _store;
  String _token = '';
  int _generation = 0;
  int _operation = 0;
  Future<void> _persistence = Future.value();
  Future<String>? _renewing;
  bool _disposed = false;
  UserProfile? _profile;
  UserProfile? get profile => _profile;
  String get token => _token;
  int get generation => _generation;
  bool get isLoggedIn => _token.isNotEmpty;

  void syncProfile(UserProfile updated) {
    if (_disposed || !isLoggedIn || _profile?.id != updated.id) return;
    _profile = updated;
    notifyListeners();
  }

  Future<void> restore() async {
    final operation = ++_operation;
    var rotating = false;
    try {
      var saved = await _store.read();
      if (_disposed || operation != _operation) return;
      if (saved != null && saved.isNotEmpty) {
        final repository = accounts;
        if (repository is RenewableAccountRepository &&
            repository.needsRenewal(saved)) {
          rotating = true;
          saved = await repository.renew(saved);
          _validateCredential(saved);
          await _persist(() async {
            if (!_disposed && operation == _operation) {
              await _store.write(saved!);
            }
          });
          if (_disposed || operation != _operation) return;
          rotating = false;
        }
        final restored = await accounts.restore(saved);
        if (_disposed || operation != _operation) return;
        _token = saved;
        _generation++;
        _profile = restored;
        notifyListeners();
      }
    } catch (error) {
      if (_disposed || operation != _operation) return;
      if (rotating || error is ApiException && error.statusCode == 401) {
        await logout();
      } else {
        rethrow;
      }
    }
  }

  Future<void> authorize({AuthMode authMode = AuthMode.login}) =>
      _authenticate(() => accounts.authorize(authMode: authMode));

  Future<void> openWebPage(AccountWebPage page) => accounts.openWebPage(page);

  void cancelAuthorization() => accounts.cancelAuthorization();

  Future<void> _authenticate(
    Future<AuthenticatedUser> Function() action,
  ) async {
    final operation = ++_operation;
    _renewing = null;
    final user = await action();
    final token = user.credential;
    _validateCredential(token);
    await _persist(() async {
      if (_disposed || operation != _operation) return;
      await _store.write(token);
      if (_disposed || operation != _operation) return;
      _token = token;
      _profile = user.profile;
      _generation++;
      notifyListeners();
    });
  }

  void _validateCredential(String token) {
    if (token.isEmpty ||
        token.length > 4096 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(token)) {
      throw const ApiException('登录凭据无效');
    }
  }

  Future<void> logout() async {
    accounts.cancelAuthorization();
    final credential = _token;
    _operation++;
    _renewing = null;
    _token = '';
    _profile = null;
    _generation++;
    final clear = _persist(_store.clear);
    if (!_disposed) notifyListeners();
    await clear;
    final repository = accounts;
    if (credential.isNotEmpty && repository is RenewableAccountRepository) {
      await repository.revoke(credential);
    }
  }

  Future<String> readyCredential({bool force = false}) {
    final repository = accounts;
    if (!isLoggedIn ||
        repository is! RenewableAccountRepository ||
        (!force && !repository.needsRenewal(_token))) {
      return Future.value(_token);
    }
    final pending = _renewing;
    if (pending != null) return pending;
    late final Future<String> renewal;
    renewal = _renewCredential(repository).whenComplete(() {
      if (identical(_renewing, renewal)) _renewing = null;
    });
    return _renewing = renewal;
  }

  Future<String> _renewCredential(RenewableAccountRepository repository) async {
    final operation = _operation, credential = _token, owner = _generation;
    try {
      final renewed = await repository.renew(credential);
      _validateCredential(renewed);
      await _persist(() async {
        if (_disposed || operation != _operation || owner != _generation) {
          return;
        }
        await _store.write(renewed);
        if (_disposed || operation != _operation || owner != _generation) {
          return;
        }
        _token = renewed;
      });
      if (_disposed || operation != _operation || owner != _generation) {
        throw const ApiException('登录状态已改变');
      }
      return _token;
    } catch (_) {
      if (!_disposed && operation == _operation && owner == _generation) {
        _operation++;
        _token = '';
        _profile = null;
        _generation++;
        notifyListeners();
        await _persist(_store.clear);
      }
      throw const ApiException('无法续期登录，请重新登录', statusCode: 401);
    }
  }

  Future<void> _persist(Future<void> Function() task) {
    final operation = _persistence.then((_) => task());
    _persistence = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return operation;
  }

  @override
  void dispose() {
    _disposed = true;
    _operation++;
    accounts.cancelAuthorization();
    super.dispose();
  }
}
