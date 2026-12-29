import 'dart:convert';
import 'dart:typed_data';

/// Default payload size (16 KiB) used by IO targets to decide when to offload
/// UTF-8 and JSON decoding to a background isolate.
const int defaultJsonDecodeIsolateThreshold = 16 * 1024;

/// Decodes UTF-8 JSON [bytes] synchronously on web targets where `dart:isolate`
/// is unavailable.
Future<dynamic> decodeJsonBytes(
  Uint8List bytes, {
  int isolateThreshold = defaultJsonDecodeIsolateThreshold,
}) async => jsonDecode(utf8.decode(bytes));

/// Runs [decode] synchronously on web targets where `dart:isolate` is
/// unavailable.
Future<T> runJsonDecode<T>(
  Uint8List bytes,
  T Function(Uint8List bytes) decode, {
  int isolateThreshold = defaultJsonDecodeIsolateThreshold,
}) async => decode(bytes);
