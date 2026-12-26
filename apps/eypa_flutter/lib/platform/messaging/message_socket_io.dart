import 'dart:convert';
import 'dart:io';
import 'message_socket.dart';

Future<MessageSocket> connect(Uri uri) async {
  final socket = await WebSocket.connect(
    uri.toString(),
    protocols: ['v12.stomp'],
    headers: {
      'Origin': uri.replace(scheme: 'https', path: '', query: null).origin,
    },
  );
  return _NativeSocket(socket);
}

class _NativeSocket implements MessageSocket {
  _NativeSocket(this.socket);
  final WebSocket socket;
  @override
  Stream<List<int>> get messages => socket.map(
    (value) =>
        value is String ? utf8.encode(value) : List<int>.from(value as List),
  );
  @override
  void send(String frame) => socket.add(frame);
  @override
  Future<void> close() async {
    await socket.close();
  }
}
