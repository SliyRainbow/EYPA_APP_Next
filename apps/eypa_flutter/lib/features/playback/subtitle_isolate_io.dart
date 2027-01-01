import 'dart:isolate';

/// Runs [compute] on a background isolate via [Isolate.run] on IO targets.
Future<T> runSubtitleIsolate<T>(T Function() compute) => Isolate.run(compute);
