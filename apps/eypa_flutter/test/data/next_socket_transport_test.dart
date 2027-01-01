import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_socket_transport.dart';
import 'package:eypa/platform/messaging/message_socket.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';

class _TestSocket implements MessageSocket {
  _TestSocket({this.failClosing = false, this.hangClosing = false});

  final bool failClosing;
  final bool hangClosing;
  final closeCompleter = Completer<void>();
  bool closed = false;

  @override
  Stream<List<int>> get messages => const Stream<List<int>>.empty();

  @override
  void send(String frame) {}

  @override
  Future<void> close() async {
    closed = true;
    if (hangClosing) return closeCompleter.future;
    if (failClosing) throw StateError('close failed');
  }
}

void main() {
  group('fetchNextSocketTicket', () {
    test('returns valid ticket and hits /api/v1/auth/socket/ticket', () async {
      final fixture = NextFixture((request) {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/socket/ticket');
        return {'ticket': 'scoped-ticket-123'};
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      final ticket = await fetchNextSocketTicket(
        fixture.client,
        timeout: const Duration(seconds: 5),
        invalidTicketMessage: '凭据无效',
      );
      expect(ticket, 'scoped-ticket-123');
      expect(fixture.requests, hasLength(1));
    });

    test('accepts ticket at exact 8192-character boundary', () async {
      final maxTicket = 'a' * 8192;
      final fixture = NextFixture((_) => {'ticket': maxTicket});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      final ticket = await fetchNextSocketTicket(
        fixture.client,
        timeout: const Duration(seconds: 5),
        invalidTicketMessage: '凭据无效',
      );
      expect(ticket, maxTicket);
    });

    for (final entry in <String, Object?>{
      'missing': null,
      'non-string': 12345,
      'empty': '',
      'too long (>8192)': 'a' * 8193,
      'contains CR': 'bad\rticket',
      'contains LF': 'bad\nticket',
      'contains NUL': 'bad\x00ticket',
    }.entries) {
      test('rejects invalid ticket (${entry.key})', () async {
        final fixture = NextFixture((_) => {'ticket': entry.value});
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'password');

        await expectLater(
          fetchNextSocketTicket(
            fixture.client,
            timeout: const Duration(seconds: 5),
            invalidTicketMessage: '自定义凭据错误',
          ),
          throwsA(
            isA<ApiException>().having((e) => e.message, 'message', '自定义凭据错误'),
          ),
        );
      });
    }

    test('propagates TimeoutException when request exceeds timeout', () async {
      final completer = Completer<Object?>();
      final fixture = NextFixture((_) => completer.future);
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');

      await expectLater(
        fetchNextSocketTicket(
          fixture.client,
          timeout: const Duration(milliseconds: 20),
          invalidTicketMessage: '凭据无效',
        ),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('nextWebSocketUri', () {
    test('builds wss URI targeting /api/ws/websocket', () {
      final uri = nextWebSocketUri(Uri.parse('https://next.example/'));
      expect(uri.toString(), 'wss://next.example/api/ws/websocket');
      expect(uri.scheme, 'wss');
      expect(uri.path, '/api/ws/websocket');
      expect(uri.hasQuery, isFalse);
      expect(uri.hasFragment, isFalse);
    });

    test('preserves port and strips path, query, fragment, and userInfo', () {
      final uri = nextWebSocketUri(
        Uri.parse('http://user:pass@next.example:8443/prefix?foo=1#bar'),
      );
      expect(uri.toString(), 'wss://next.example:8443/api/ws/websocket');
      expect(uri.port, 8443);
      expect(uri.userInfo, isEmpty);
      expect(uri.hasQuery, isFalse);
      expect(uri.hasFragment, isFalse);
    });
  });

  group('openNextWebSocket', () {
    test('returns opened socket within timeout', () async {
      final socket = _TestSocket();
      Uri? requested;
      final opened = await openNextWebSocket(
        Uri.parse('wss://next.example/api/ws/websocket'),
        connect: (uri) async {
          requested = uri;
          return socket;
        },
        timeout: const Duration(seconds: 5),
      );
      expect(opened, same(socket));
      expect(requested.toString(), 'wss://next.example/api/ws/websocket');
      expect(socket.closed, isFalse);
    });

    test('closes late-arriving socket cleanly after timeout', () async {
      final pending = Completer<MessageSocket>();
      await expectLater(
        openNextWebSocket(
          Uri.parse('wss://next.example/api/ws/websocket'),
          connect: (_) => pending.future,
          timeout: const Duration(milliseconds: 20),
          closeTimeout: const Duration(milliseconds: 50),
        ),
        throwsA(isA<TimeoutException>()),
      );

      final lateSocket = _TestSocket(failClosing: true);
      pending.complete(lateSocket);
      await waitForMessageCondition(() => lateSocket.closed);
      expect(lateSocket.closed, isTrue);
    });

    test('rethrows connect error without unhandled async failures', () async {
      await expectLater(
        openNextWebSocket(
          Uri.parse('wss://next.example/api/ws/websocket'),
          connect: (_) =>
              Future<MessageSocket>.error(StateError('dial failed')),
          timeout: const Duration(seconds: 5),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('closeMessageSocketSafely', () {
    test('closes socket and swallows close errors', () async {
      final socket = _TestSocket(failClosing: true);
      await closeMessageSocketSafely(socket);
      expect(socket.closed, isTrue);
    });

    test('respects optional timeout when close hangs', () async {
      final socket = _TestSocket(hangClosing: true);
      await closeMessageSocketSafely(
        socket,
        timeout: const Duration(milliseconds: 20),
      );
      expect(socket.closed, isTrue);
    });
  });
}
