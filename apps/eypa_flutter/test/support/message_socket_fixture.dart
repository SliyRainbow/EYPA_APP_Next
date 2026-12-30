import 'dart:async';
import 'dart:convert';
import 'package:eypa/data/next/next_stomp.dart';
import 'package:eypa/platform/messaging/message_socket.dart';

class SocketFixture implements MessageSocket {
  SocketFixture({
    this.echo = true,
    this.errorOnConnect = false,
    this.failClosing = false,
    this.autoReceipt = true,
    this.heartbeat = '0,0',
    this.senderId = 1,
  });
  final bool echo, errorOnConnect, failClosing, autoReceipt;
  final String heartbeat;
  final int senderId;
  final controller = StreamController<List<int>>();
  final frames = <String>[];
  bool closed = false;
  int _id = 5;
  @override
  Stream<List<int>> get messages => controller.stream;
  void receive(String frame) {
    if (!controller.isClosed) controller.add(utf8.encode(frame));
  }

  void message(String channel, Object payload) => receive(
    stompFrame('MESSAGE', {
      'subscription': channel,
      'destination': '/user/exchange/amq.direct/$channel',
    }, jsonEncode(payload)),
  );
  List<String> get sends => frames
      .where(
        (frame) =>
            frame.startsWith('SEND\n') &&
            frame.contains('/app/private-message'),
      )
      .toList();
  @override
  void send(String frame) {
    frames.add(frame);
    if (frame.startsWith('CONNECT\n')) {
      receive(
        errorOnConnect || RegExp(r'^host:', multiLine: true).hasMatch(frame)
            ? 'ERROR\n\nrejected\x00'
            : 'CONNECTED\nversion:1.2\nheart-beat:$heartbeat\n\n\x00',
      );
    } else if (frame.startsWith('SUBSCRIBE\n') && autoReceipt) {
      final receipt = RegExp(
        r'^receipt:(.+)$',
        multiLine: true,
      ).firstMatch(frame)![1];
      receive('RECEIPT\nreceipt-id:$receipt\n\n\x00');
    } else if (frame.startsWith('SEND\n') &&
        frame.contains('/app/private-message') &&
        echo) {
      final value =
          jsonDecode(
                frame.substring(frame.indexOf('\n\n') + 2, frame.length - 1),
              )
              as Map;
      final body = jsonEncode({
        'id': '${_id++}',
        'senderId': '$senderId',
        'receiverId': value['receiverId'],
        'content': value['content'],
        'clientId': value['clientId'],
        'type': value['mediaAssetId'] != null ? 2 : 1,
        'mediaAssetId': ?value['mediaAssetId'],
        'status': 1,
        'createdAt': '2026-11-05T08:50:59.093140Z',
      });
      final response = stompFrame('MESSAGE', {
        'subscription': 'messages',
      }, body);
      final bytes = utf8.encode(response);
      controller.add(bytes.sublist(0, 20));
      controller.add(bytes.sublist(20));
    }
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!controller.isClosed) await controller.close();
    if (failClosing) throw StateError('close failed');
  }
}

Future<void> waitForMessageCondition(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Message condition timed out');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
