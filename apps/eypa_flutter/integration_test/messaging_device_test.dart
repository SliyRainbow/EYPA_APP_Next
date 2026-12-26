import 'dart:convert';
import 'dart:io';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/design_system/components/user_avatar.dart';
import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_stomp.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/features/messaging/message_time.dart';
import 'package:eypa/features/messaging/chat_message_text.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/auth/login_screen.dart';
import 'package:eypa/features/auth/login_view_model.dart';
import 'package:eypa/features/messaging/smiley_picker.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/platform/messaging/message_socket_factory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:http/http.dart' as http;
import '../test/support/next_fixture.dart';
import '../test/support/ui_dependencies.dart';
import 'support/oled_test_stage.dart';

/// All accounts, REST responses and messages are local fixtures. Only the
/// platform WebSocket transport is real, connecting to this device's loopback.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'device: native realtime messages, read receipts, reconnect and resume',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sockets = <WebSocket>[], parsers = <WebSocket, StompParser>{};
      final acked = <String>[], sent = <Map<String, dynamic>>[];
      final connects = <Map<String, String>>[];
      final date = DateTime.now().toUtc().toIso8601String();
      Map<String, dynamic> row(int id, String text, {bool me = false}) => {
        'id': '$id',
        'senderId': me ? '1' : '2',
        'receiverId': me ? '2' : '1',
        'content': text,
        'status': 1,
        'createdAt': date,
      };
      final history = [row(1, '本机测试：已发消息', me: true)];
      void push(WebSocket socket, String channel, Object value) => socket.add(
        stompFrame('MESSAGE', {'subscription': channel}, jsonEncode(value)),
      );
      final serverSubscription = server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: (protocols) =>
              protocols.contains('v12.stomp') ? 'v12.stomp' : null,
        );
        sockets.add(socket);
        parsers[socket] = StompParser();
        socket.listen((data) {
          for (final frame in parsers[socket]!.add(
            data is String ? utf8.encode(data) : List<int>.from(data as List),
          )) {
            switch (frame.command) {
              case 'CONNECT':
                connects.add(frame.headers);
                socket.add('CONNECTED\nversion:1.2\nheart-beat:0,0\n\n\x00');
              case 'SUBSCRIBE':
                socket.add(
                  'RECEIPT\nreceipt-id:${frame.headers['receipt']}\n\n\x00',
                );
              case 'SEND':
                if (frame.headers['destination'] == '/app/ack') {
                  acked.add(frame.body);
                } else {
                  final value = Map<String, dynamic>.from(
                    jsonDecode(frame.body) as Map,
                  );
                  sent.add(value);
                  final echo = row(3, '${value['content']}', me: true)
                    ..['clientId'] = value['clientId'];
                  history.insert(0, echo);
                  push(socket, 'messages', echo);
                  push(socket, 'messages', echo);
                }
            }
          }
        });
      });
      final fixture = NextFixture((request) {
        if (request.url.path.endsWith('/socket/ticket')) {
          return {'ticket': 'local-only-ticket'};
        }
        if (request.url.path.endsWith('/history')) {
          return {
            'list': history.map((r) => Map<String, dynamic>.from(r)).toList(),
            'hasMore': false,
          };
        }
        if (request.url.path.endsWith('/conversations')) {
          return [
            {
              'otherUserId': '2',
              'otherUserName': '本机测试联系人',
              'otherUserAvatar': 'asset:assets/demo/avatar.webp',
              'lastMessage': history.first['content'],
              'time': date,
              'unreadCount': history
                  .where((r) => r['receiverId'] == '1' && r['status'] != 2)
                  .length,
            },
          ];
        }
        if (request.url.path.endsWith('/read')) {
          for (final row in history) {
            if (row['receiverId'] == '1') row['status'] = 2;
          }
          return {'updated': 1};
        }
        throw StateError('Unexpected fixture route');
      });
      await fixture.session.login('first', 'local-fixture-only');
      final connection = NextMessageConnection(
        fixture.client,
        connect: (_) => connectMessageSocket(
          Uri(
            scheme: 'ws',
            host: '127.0.0.1',
            port: server.port,
            path: '/local-only',
          ),
        ),
        reconnectDelay: const Duration(milliseconds: 100),
      );
      final repository = NextMessageRepository(
        fixture.client,
        connection: connection,
      );
      final deps = testDependencies(
        messages: repository,
        sessionOverride: fixture.session,
      );
      deps.settings.setThemeMode(ThemeMode.dark);
      Future<void> until(bool Function() condition) async {
        final end = DateTime.now().add(const Duration(seconds: 20));
        while (!condition()) {
          if (DateTime.now().isAfter(end)) {
            throw StateError('Local messaging device condition timed out');
          }
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump();
      }

      try {
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await until(
          () => repository.connectionState == MessageConnectionState.connected,
        );
        expect(connects.single['host'], isNull);
        expect(connects.single['Authorization'], 'Bearer local-only-ticket');
        await tester.tap(find.text('消息').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('本机测试联系人'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<UserAvatar>(find.byType(UserAvatar)).source,
          'asset:assets/demo/avatar.webp',
        );
        final time = formatMessageTime(date, includeTime: true);
        expect(find.text('$time · 已发送'), findsOneWidget);
        expect(find.text(date), findsNothing);
        final incoming = row(2, '本机测试：实时到达');
        history.insert(0, incoming);
        push(sockets.last, 'messages', incoming);
        push(sockets.last, 'read', '1');
        await until(
          () =>
              find.text('本机测试：实时到达').evaluate().isNotEmpty &&
              acked.contains('2'),
        );
        expect(find.text('$time · 已读'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '本机测试：往返消息');
        await tester.tap(find.byTooltip('表情'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byTooltip('aini.gif'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byTooltip('发送'));
        await until(
          () =>
              sent.length == 1 &&
              tester
                  .widget<TextField>(find.byType(TextField))
                  .controller!
                  .text
                  .isEmpty,
        );
        expect(sent.single['content'], '本机测试：往返消息[g=经典/aini.gif]');
        expect(
          tester
              .widgetList<ChatMessageText>(find.byType(ChatMessageText))
              .any(
                (widget) =>
                    widget.message.parts.any((part) => part is MessageSmiley),
              ),
          isTrue,
        );
        await tester.tap(find.byTooltip('键盘'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(SmileyPicker), findsNothing);
        push(sockets.last, 'read-bulk', ['3']);
        push(sockets.last, 'read-bulk', {
          'readerId': '2',
          'readThroughId': '3',
        });
        await until(() => find.text('$time · 已读').evaluate().length == 2);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 300));
        history.insert(0, row(4, '本机测试：断线补拉'));
        await sockets.first.close();
        await until(
          () =>
              sockets.length == 2 &&
              repository.connectionState == MessageConnectionState.connected &&
              find.text('本机测试：断线补拉').evaluate().isNotEmpty,
        );
        expect(sent, hasLength(1));
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          binding.handleAppLifecycleStateChanged(state);
        }
        expect(repository.connectionState, MessageConnectionState.disconnected);
        history.insert(0, row(5, '本机测试：前台恢复'));
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          binding.handleAppLifecycleStateChanged(state);
        }
        await until(
          () =>
              sockets.length == 3 &&
              repository.connectionState == MessageConnectionState.connected &&
              find.text('本机测试：前台恢复').evaluate().isNotEmpty,
        );
        expect(sent, hasLength(1));
        expect(tester.takeException(), isNull);
      } finally {
        await clearToOledBlack(tester);
        deps.dispose();
        fixture.api.close();
        for (final socket in sockets) {
          await socket.close();
        }
        await serverSubscription.cancel();
        await server.close(force: true);
      }
    },
  );

  testWidgets('device: OAuth rejection displays the NEXT error without login', (
    tester,
  ) async {
    final fixture = NextFixture(
      (_) => http.Response(jsonEncode({'error': 'invalid_grant'}), 400),
    );
    final launcher = FakeOAuthLauncher(
      onAuthorizeOpened: (url, self) => self.emitCallback(
        Uri.parse(
          'eypa://oauth/callback?code=efc_invalid&state=${url.queryParameters['state']}',
        ),
      ),
    );
    final session = Session(
      NextAccountRepository(fixture.api, oauth: launcher),
      MemoryTokenStore(),
    );
    final model = LoginViewModel(session);
    try {
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark().copyWith(
            scaffoldBackgroundColor: Colors.black,
          ),
          home: LoginScreen(model: model),
        ),
      );
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, '账号登录');
      expect(submit, findsOneWidget);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('授权已过期或已失效，请重新登录'), findsOneWidget);
      expect(session.isLoggedIn, isFalse);
      expect(tester.takeException(), isNull);
    } finally {
      await clearToOledBlack(tester);
      session.dispose();
      launcher.dispose();
      fixture.dispose();
    }
  });
}
