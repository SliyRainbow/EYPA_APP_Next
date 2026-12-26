import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import '../../core/network/api_client.dart';
import 'message_socket.dart';

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(String url, JSArray<JSString> protocols);
  external set onopen(JSFunction callback);
  external set onmessage(JSFunction callback);
  external set onerror(JSFunction callback);
  external set onclose(JSFunction callback);
  external void send(String frame);
  external void close();
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

Future<MessageSocket> connect(Uri uri) async {
  final socket = _BrowserSocket(
    _WebSocket(uri.toString(), ['v12.stomp'.toJS].toJS),
  );
  await socket.ready.future;
  return socket;
}

class _BrowserSocket implements MessageSocket {
  _BrowserSocket(this.socket) {
    socket.onopen = ((JSAny? event) {
      if (!ready.isCompleted) ready.complete();
    }).toJS;
    socket.onmessage = ((_MessageEvent event) {
      if (event.data case final JSString data) {
        controller.add(utf8.encode(data.toDart));
      }
    }).toJS;
    socket.onerror = ((JSAny? event) {
      const error = ApiException('私信连接失败');
      if (!ready.isCompleted) ready.completeError(error);
      controller.addError(error);
    }).toJS;
    socket.onclose = ((JSAny? event) {
      if (!ready.isCompleted) {
        ready.completeError(const ApiException('私信连接已关闭'));
      }
      controller.close();
    }).toJS;
  }
  final _WebSocket socket;
  final ready = Completer<void>();
  final controller = StreamController<List<int>>();
  @override
  Stream<List<int>> get messages => controller.stream;
  @override
  void send(String frame) => socket.send(frame);
  @override
  Future<void> close() async {
    socket.close();
  }
}
