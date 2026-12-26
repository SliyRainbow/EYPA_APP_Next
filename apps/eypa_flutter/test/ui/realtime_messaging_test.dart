import 'dart:async';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/message_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/realtime_message_fixture.dart';
import '../support/ui_dependencies.dart';

void main() {
  testWidgets(
    'chat renders concise times and changes sent to read without reopening',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final date = DateTime.now().toUtc().toIso8601String();
      final repository = RealtimeMessageFixture()
        ..history = [ChatMessage(1, '已发消息', date, isMe: true, isRead: false)];
      final deps = testDependencies(messages: repository);
      await deps.session.login('first', 'fixture');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: ChatScreen(
            model: ChatViewModel(repository, 2, deps.session),
            title: '测试联系人',
            images: deps.images,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final time = formatMessageTime(date, includeTime: true);
      expect(find.text('$time · 已发送'), findsOneWidget);
      expect(find.text(date), findsNothing);
      repository.emit(MessagesRead([1]));
      repository.emit(
        MessageArrived(
          2,
          ChatMessage(2, '实时到达', date, isMe: false, isRead: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('$time · 已读'), findsOneWidget);
      expect(find.text('实时到达'), findsOneWidget);
      expect(repository.acknowledged, [2]);
      expect(tester.takeException(), isNull);
      repository.emit(
        const MessageConnectionChanged(MessageConnectionState.reconnecting),
      );
      await tester.pumpAndSettle();
      expect(find.text('连接中断，正在重连…'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      deps.dispose();
    },
  );

  testWidgets(
    'background and covering routes never acknowledge unseen incoming messages',
    (tester) async {
      final repository = RealtimeMessageFixture();
      final deps = testDependencies(messages: repository);
      await deps.session.login('first', 'fixture');
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      expect(repository.foreground.last, isTrue);
      await tester.tap(find.text('消息').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('测试联系人'));
      await tester.pumpAndSettle();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      repository.emit(
        const MessageArrived(
          2,
          ChatMessage(1, '后台消息', '', isMe: false, isRead: false),
        ),
      );
      await tester.pump();
      expect(repository.foreground.last, isFalse);
      expect(repository.acknowledged, isEmpty);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(repository.foreground.last, isTrue);
      final navigator = Navigator.of(tester.element(find.byType(ChatScreen)));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('其他页面')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final readsBefore = repository.readUsers.length;
      repository.emit(
        const MessageArrived(
          2,
          ChatMessage(2, '被遮挡消息', '', isMe: false, isRead: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.acknowledged, isEmpty);
      expect(repository.readUsers, hasLength(readsBefore));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(repository.readUsers.length, greaterThan(readsBefore));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      deps.dispose();
    },
  );
}
