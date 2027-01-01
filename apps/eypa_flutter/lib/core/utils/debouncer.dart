import 'dart:async';

/// Coalesces rapid calls into a single invocation after [delay] has elapsed
/// without another [run] call.
class Debouncer {
  Debouncer({required this.delay});

  final Duration delay;
  Timer? _timer;
  bool _disposed = false;

  /// Whether a debounced action is currently scheduled and pending execution.
  bool get isActive => _timer?.isActive ?? false;

  /// Cancels any pending action and schedules [action] to run after [delay].
  ///
  /// Does nothing if this debouncer has been disposed.
  void run(void Function() action) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      action();
    });
  }

  /// Cancels any pending action without preventing future [run] calls.
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  /// Cancels any pending action and prevents future [run] calls from
  /// scheduling new timers.
  void dispose() {
    _disposed = true;
    cancel();
  }
}
