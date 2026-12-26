import 'message_socket.dart';
import 'message_socket_stub.dart'
    if (dart.library.io) 'message_socket_io.dart'
    if (dart.library.js_interop) 'message_socket_web.dart'
    as implementation;

Future<MessageSocket> connectMessageSocket(Uri uri) =>
    implementation.connect(uri);
