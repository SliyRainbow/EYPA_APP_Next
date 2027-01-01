import 'dart:async';
import '../../core/network/api_client.dart';
import '../../platform/messaging/message_socket.dart';
import 'next_client.dart';

final RegExp _invalidTicketChars = RegExp(r'[\r\n\x00]');

Future<String> fetchNextSocketTicket(
  NextClient client, {
  required Duration timeout,
  required String invalidTicketMessage,
}) async {
  final ticket = jsonObject(
    await client
        .request('POST', '/api/v1/auth/socket/ticket', requireLogin: true)
        .timeout(timeout),
  )['ticket'];
  if (ticket is! String ||
      ticket.isEmpty ||
      ticket.length > 8192 ||
      _invalidTicketChars.hasMatch(ticket)) {
    throw ApiException(invalidTicketMessage);
  }
  return ticket;
}

Uri nextWebSocketUri(Uri baseUri) => Uri(
  scheme: 'wss',
  host: baseUri.host,
  port: baseUri.hasPort ? baseUri.port : null,
  path: '/api/ws/websocket',
);

Future<MessageSocket> openNextWebSocket(
  Uri uri, {
  required MessageSocketFactory connect,
  required Duration timeout,
  Duration? closeTimeout,
}) async {
  final opening = connect(uri);
  try {
    return await opening.timeout(timeout);
  } catch (_) {
    unawaited(
      opening.then<void>(
        (lateSocket) =>
            closeMessageSocketSafely(lateSocket, timeout: closeTimeout),
        onError: (Object _) {},
      ),
    );
    rethrow;
  }
}

Future<void> closeMessageSocketSafely(
  MessageSocket socket, {
  Duration? timeout,
}) async {
  try {
    final closing = socket.close();
    if (timeout != null) {
      await closing.timeout(timeout);
    } else {
      await closing;
    }
  } catch (_) {}
}
