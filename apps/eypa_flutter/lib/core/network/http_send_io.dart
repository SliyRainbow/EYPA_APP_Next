import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Guards [IOClient.send] in an isolated error zone so detached post-close
/// `RawSecureSocket.startConnect` cancellation errors emitted after
/// `HttpClient.close(force: true)` never escape as uncaught async errors.
Future<http.StreamedResponse> sendHttpRequest(
  http.Client client,
  http.BaseRequest request,
) {
  if (client is! IOClient) return client.send(request);
  final completer = Completer<http.StreamedResponse>.sync();
  runZonedGuarded(
    () {
      client
          .send(request)
          .then(
            (response) {
              if (!completer.isCompleted) completer.complete(response);
            },
            onError: (Object error, StackTrace stack) {
              if (!completer.isCompleted) completer.completeError(error, stack);
            },
          );
    },
    (Object error, StackTrace stack) {
      if (!completer.isCompleted) completer.completeError(error, stack);
    },
  );
  return completer.future;
}
