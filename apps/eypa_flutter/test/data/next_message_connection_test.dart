import 'dart:async';
import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_stomp.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/platform/messaging/message_socket.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'one connection retains all subscriptions and sends only short-lived tickets',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'scoped-ws-ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final socket = SocketFixture();
      final connection = NextMessageConnection(
        fixture.client,
        connect: (uri) async {
          expect(uri.toString(), 'wss://next.example/api/ws/websocket');
          expect(uri.hasQuery, isFalse);
          return socket;
        },
      );
      addTearDown(connection.dispose);
      expect((await connection.send(2, '你好'))['id'], '5');
      expect((await connection.send(2, 'second'))['id'], '6');
      expect(socket.closed, isFalse);
      expect(socket.frames.first, isNot(contains('\nhost:')));
      expect(
        socket.frames.first,
        contains('Authorization:Bearer scoped-ws-ticket'),
      );
      expect(socket.frames.first, contains('heart-beat:10000,10000'));
      expect(
        socket.frames.where((frame) => frame.startsWith('SUBSCRIBE\n')),
        hasLength(5),
      );
      for (final channel in [
        'messages',
        'read',
        'read-bulk',
        'notifications',
        'errors',
      ]) {
        expect(
          socket.frames,
          contains(
            allOf(
              contains('/user/exchange/amq.direct/$channel'),
              contains('exclusive:true'),
            ),
          ),
        );
      }
      expect(
        socket.frames.every(
          (frame) =>
              !frame.contains('access-first') &&
              !frame.contains('refresh-first'),
        ),
        isTrue,
      );
      expect(fixture.requests.single.url.path, '/api/v1/auth/socket/ticket');
      expect(socket.sends, hasLength(2));
    },
  );

  test('all five subscription receipts must arrive before sending', () async {
    final fixture = NextFixture((_) => {'ticket': 'ticket'});
    addTearDown(fixture.dispose);
    await fixture.session.login('first', 'password');
    final socket = SocketFixture(autoReceipt: false);
    final connection = NextMessageConnection(
      fixture.client,
      connect: (_) async => socket,
    );
    addTearDown(connection.dispose);
    final sent = connection.send(2, 'wait');
    await waitForMessageCondition(() => socket.frames.length == 6);
    for (final channel in ['messages', 'read', 'read-bulk', 'notifications']) {
      socket.receive('RECEIPT\nreceipt-id:ready-$channel\n\n\x00');
    }
    await Future<void>.delayed(Duration.zero);
    expect(socket.sends, isEmpty);
    socket.receive('RECEIPT\nreceipt-id:ready-errors\n\n\x00');
    expect((await sent)['id'], '5');
    expect(socket.sends, hasLength(1));
  });

  test(
    'errors subscription rejects pending send immediately and notifications emit events',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final socket = SocketFixture(echo: false);
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) async => socket,
        timeout: const Duration(seconds: 20),
      );
      final repository = NextMessageRepository(
        fixture.client,
        connection: connection,
      );
      addTearDown(repository.dispose);
      final events = <MessageEvent>[];
      final sub = repository.events.listen(events.add);
      addTearDown(sub.cancel);

      final pendingSend = connection.send(2, 'blocked hello');
      final expectation = expectLater(
        pendingSend,
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('对方仅接收互相关注用户的私信'),
          ),
        ),
      );
      await waitForMessageCondition(() => socket.sends.length == 1);
      socket.message('errors', {
        'code': 'api.forbidden',
        'detail': '对方仅接收互相关注用户的私信',
      });
      await expectation;

      socket.message('notifications', {
        'id': '88',
        'read': false,
        'targetType': 'TOPIC',
        'targetId': '42',
        'createdAt': '2026-12-20T10:00:00Z',
        'payload': {'title': '收到新回复', 'content': '<p>来看看吧</p>'},
      });
      await waitForMessageCondition(
        () => events.whereType<NotificationArrived>().length == 1,
      );
      final arrived = events.whereType<NotificationArrived>().single;
      expect(arrived.notification.id, '88');
      expect(arrived.notification.targetId, 42);
    },
  );

  test(
    'idle connection receives private messages and all read receipt shapes',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final socket = SocketFixture();
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) async => socket,
      );
      final repository = NextMessageRepository(
        fixture.client,
        connection: connection,
      );
      addTearDown(repository.dispose);
      final events = <MessageEvent>[];
      final sub = repository.events.listen(events.add);
      addTearDown(sub.cancel);
      await connection.ensureConnected();
      socket.message('messages', {
        'id': '9007199254740993',
        'senderId': '2',
        'receiverId': '1',
        'content': 'new',
        'status': 1,
      });
      socket.message('read', '9007199254740993');
      socket.message('read-bulk', ['9007199254740993', '9007199254740994']);
      socket.message('read-bulk', {
        'readerId': '2',
        'readThroughId': '9007199254740994',
      });
      await waitForMessageCondition(
        () => events.whereType<MessagesRead>().length == 3,
      );
      expect(events.whereType<MessageArrived>().single.userId, 2);
      expect(
        events.whereType<MessageArrived>().single.message.id,
        9007199254740993,
      );
      final reads = events.whereType<MessagesRead>().toList();
      expect(reads.first.ids, [9007199254740993]);
      expect(reads[1].ids, [9007199254740993, 9007199254740994]);
      expect(reads.last.userId, 2);
      expect(reads.last.throughId, 9007199254740994);
      expect(socket.sends, isEmpty);
    },
  );

  test(
    'reconnect gets a fresh ticket, restores subscriptions, never replays uncertain writes',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final sockets = <SocketFixture>[];
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) async {
          final socket = SocketFixture(echo: false);
          sockets.add(socket);
          return socket;
        },
        reconnectDelay: const Duration(milliseconds: 5),
      );
      addTearDown(connection.dispose);
      connection.setForeground(true);
      await connection.ensureConnected();
      final sent = connection.send(2, 'one attempt');
      final expectation = expectLater(
        sent,
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('勿直接重复发送'),
          ),
        ),
      );
      await waitForMessageCondition(() => sockets.first.sends.length == 1);
      await sockets.first.close();
      await expectation;
      await waitForMessageCondition(
        () =>
            sockets.length == 2 &&
            connection.state == MessageConnectionState.connected,
      );
      expect(fixture.requests, hasLength(2));
      expect(
        sockets.last.frames.where((frame) => frame.startsWith('SUBSCRIBE\n')),
        hasLength(5),
      );
      expect(sockets.last.sends, isEmpty);
    },
  );

  test(
    'echo timeout does not replay or tear down healthy realtime reception',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final socket = SocketFixture(echo: false);
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) async => socket,
        timeout: const Duration(milliseconds: 50),
      );
      addTearDown(connection.dispose);
      await expectLater(
        connection.send(2, 'one attempt'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('勿直接重复发送'),
          ),
        ),
      );
      expect(socket.sends, hasLength(1));
      expect(socket.closed, isFalse);
      expect(fixture.requests, hasLength(1));
    },
  );

  test(
    'STOMP errors never send messages; cleanup errors preserve confirmed success',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final rejected = SocketFixture(errorOnConnect: true);
      final bad = NextMessageConnection(
        fixture.client,
        connect: (_) async => rejected,
      );
      addTearDown(bad.dispose);
      await expectLater(bad.send(2, 'not sent'), throwsA(isA<ApiException>()));
      expect(rejected.sends, isEmpty);
      await waitForMessageCondition(() => rejected.closed);
      final socket = SocketFixture(failClosing: true);
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) async => socket,
      );
      expect((await connection.send(2, 'confirmed'))['id'], '5');
      connection.dispose();
      await waitForMessageCondition(() => socket.closed);
      expect(socket.sends, hasLength(1));
    },
  );

  test(
    'background and logout close the connection; foreground login opens a new one',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      final sockets = <SocketFixture>[];
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) async {
          final socket = SocketFixture();
          sockets.add(socket);
          return socket;
        },
        reconnectDelay: const Duration(milliseconds: 5),
      );
      addTearDown(connection.dispose);
      connection.setForeground(true);
      expect(fixture.requests, isEmpty);
      await fixture.session.login('first', 'password');
      await connection.ensureConnected();
      connection.setForeground(false);
      await waitForMessageCondition(() => sockets.first.closed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sockets, hasLength(1));
      connection.setForeground(true);
      await connection.ensureConnected();
      await fixture.session.logout();
      await waitForMessageCondition(() => sockets.last.closed);
      expect(connection.state, MessageConnectionState.disconnected);
      await fixture.session.login('second', 'password');
      await connection.ensureConnected();
      expect(sockets, hasLength(3));
      expect(
        fixture.requests.last.headers['Authorization'],
        'Bearer access-second',
      );
    },
  );

  test(
    'late upgrades after logout are closed without a CONNECT or SEND',
    () async {
      final fixture = NextFixture((_) => {'ticket': 'ticket'});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final upgraded = Completer<MessageSocket>();
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) => upgraded.future,
      );
      addTearDown(connection.dispose);
      final pending = connection.send(2, 'stale');
      final expectation = expectLater(pending, throwsA(isA<ApiException>()));
      await waitForMessageCondition(() => fixture.requests.isNotEmpty);
      await fixture.session.logout();
      final socket = SocketFixture();
      upgraded.complete(socket);
      await expectation;
      expect(socket.closed, isTrue);
      expect(socket.frames, isEmpty);
    },
  );

  test('negotiated heartbeats detect a silent half-open connection', () async {
    final fixture = NextFixture((_) => {'ticket': 'ticket'});
    addTearDown(fixture.dispose);
    await fixture.session.login('first', 'password');
    final socket = SocketFixture(heartbeat: '15,15');
    final connection = NextMessageConnection(
      fixture.client,
      connect: (_) async => socket,
      heartbeat: const Duration(milliseconds: 15),
    );
    addTearDown(connection.dispose);
    await connection.ensureConnected();
    await waitForMessageCondition(() => socket.closed);
    expect(socket.frames, contains('\n'));
    expect(connection.state, MessageConnectionState.disconnected);
  });

  test(
    'STOMP parser handles UTF-8 fragmentation, CRLF, escapes and bounded buffers',
    () {
      final parser = StompParser();
      final bytes = utf8.encode(
        '\n\r\n${stompFrame('MESSAGE', {'subscription': 'messages', 'custom': 'a:b\\c'}, '中文\x00正文')}',
      );
      expect(parser.add(bytes.take(bytes.length - 2).toList()), isEmpty);
      final frame = parser.add(bytes.skip(bytes.length - 2).toList()).single;
      expect(frame.body, '中文\x00正文');
      expect(frame.headers['custom'], 'a:b\\c');
      expect(
        StompParser()
            .add(utf8.encode('CONNECTED\r\nversion:1.2\r\n\r\n\x00'))
            .single
            .command,
        'CONNECTED',
      );
      expect(
        () => StompParser().add(List.filled(256 * 1024 + 1, 65)).toList(),
        throwsA(isA<ApiException>()),
      );
    },
  );
}
