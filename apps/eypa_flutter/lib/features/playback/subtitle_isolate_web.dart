/// Runs [compute] synchronously on web targets where `dart:isolate` is
/// unavailable.
Future<T> runSubtitleIsolate<T>(T Function() compute) async => compute();
