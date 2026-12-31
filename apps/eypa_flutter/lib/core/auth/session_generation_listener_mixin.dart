import 'package:flutter/widgets.dart';
import 'session.dart';

/// Shared [Session] listener lifecycle and generation tracking for stateful
/// screens that react to account switches or profile updates.
mixin SessionGenerationListenerMixin<T extends StatefulWidget> on State<T> {
  late Session _watchedSession;
  late int _sessionGeneration;

  /// The [Session] instance observed by this state.
  @protected
  Session get watchedSession;

  /// The most recently observed [Session.generation].
  int get sessionGeneration => _sessionGeneration;

  @override
  void initState() {
    super.initState();
    _watchedSession = watchedSession;
    _sessionGeneration = _watchedSession.generation;
    _watchedSession.addListener(_handleSessionChanged);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextSession = watchedSession;
    if (!identical(nextSession, _watchedSession)) {
      _watchedSession.removeListener(_handleSessionChanged);
      _watchedSession = nextSession;
      _sessionGeneration = _watchedSession.generation;
      _watchedSession.addListener(_handleSessionChanged);
    }
  }

  @override
  void dispose() {
    _watchedSession.removeListener(_handleSessionChanged);
    super.dispose();
  }

  void _handleSessionChanged() {
    if (!mounted) return;
    final nextGeneration = _watchedSession.generation;
    if (_sessionGeneration != nextGeneration) {
      _sessionGeneration = nextGeneration;
      onSessionGenerationChanged();
      return;
    }
    onSessionUpdated();
  }

  /// Called when [watchedSession] notifies with a new [Session.generation].
  @protected
  void onSessionGenerationChanged();

  /// Called when [watchedSession] notifies without changing
  /// [Session.generation] (for example, via [Session.syncProfile]).
  @protected
  void onSessionUpdated() {}
}
