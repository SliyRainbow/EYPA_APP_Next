import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

/// Default payload size (16 KiB) at or above which UTF-8 and JSON decoding
/// are offloaded to a background isolate on IO targets.
const int defaultJsonDecodeIsolateThreshold = 16 * 1024;

dynamic _decodeJsonBytesSync(Uint8List bytes) => jsonDecode(utf8.decode(bytes));

/// Decodes UTF-8 JSON [bytes]. Payloads smaller than [isolateThreshold] are
/// decoded synchronously to avoid isolate spawn overhead; payloads at or above
/// [isolateThreshold] run in a background isolate via [Isolate.run].
Future<dynamic> decodeJsonBytes(
  Uint8List bytes, {
  int isolateThreshold = defaultJsonDecodeIsolateThreshold,
}) => runJsonDecode(
  bytes,
  _decodeJsonBytesSync,
  isolateThreshold: isolateThreshold,
);

/// Runs [decode] synchronously on the current isolate when [bytes] is smaller
/// than [isolateThreshold], or offloads it via [Isolate.run] otherwise.
Future<T> runJsonDecode<T>(
  Uint8List bytes,
  T Function(Uint8List bytes) decode, {
  int isolateThreshold = defaultJsonDecodeIsolateThreshold,
}) async {
  if (bytes.length < isolateThreshold) {
    return decode(bytes);
  }
  return Isolate.run(() => decode(bytes));
}
