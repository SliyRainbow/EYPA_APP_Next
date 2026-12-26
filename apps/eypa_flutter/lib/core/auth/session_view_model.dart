import 'package:flutter/foundation.dart';
import 'session.dart';

/// Shared identity invalidation for pages holding account-sensitive state.
abstract class SessionViewModel extends ChangeNotifier {
  SessionViewModel(this.session) {
    _generation = session.generation;
    session.addListener(_sessionChanged);
  }
  final Session session;
  late int _generation;
  bool disposed = false;
  int revision = 0;
  bool get isLoggedIn => session.isLoggedIn;
  void _sessionChanged() {
    if (_generation == session.generation || disposed) return;
    _generation = session.generation;
    revision++;
    onIdentityChanged();
    if (!disposed) notifyListeners();
  }

  @protected
  void onIdentityChanged();
  @override
  void dispose() {
    disposed = true;
    revision++;
    session.removeListener(_sessionChanged);
    super.dispose();
  }
}
