import 'dart:convert';
import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/design_system/components/user_avatar.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_message_text.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/smiley_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/message_socket_fixture.dart';
import '../support/next_fixture.dart';
import '../support/ui_dependencies.dart';

Future<({AppDependencies deps, SocketFixture socket})> showChat(
  WidgetTester tester, {
  double scale = 1,
}) async {
  final fixture = NextFixture(
    (request) => request.url.path.endsWith('/socket/ticket')
        ? {'ticket': 'fixture-ticket'}
        : {'list': [], 'hasMore': false},
  );
  await fixture.session.login('first', 'fixture');
  final socket = SocketFixture();
  final repository = NextMessageRepository(
    fixture.client,
    connection: NextMessageConnection(
      fixture.client,
      connect: (_) async => socket,
    ),
  );
  final deps = testDependencies(
    messages: repository,
    sessionOverride: fixture.session,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    deps.dispose();
    fixture.api.close();
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: ChatScreen(
        model: ChatViewModel(
          repository,
          2,
          deps.session,
          avatar: 'asset:assets/demo/avatar.webp',
        ),
        title: '测试联系人',
        images: deps.images,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (deps: deps, socket: socket);
}

void main() {
  testWidgets(
    'header shows the peer avatar and smileys replace the selection before roundtrip rendering',
    (tester) async {
      final fixture = await showChat(tester);
      expect(
        tester.widget<UserAvatar>(find.byType(UserAvatar)).source,
        'asset:assets/demo/avatar.webp',
      );
      await tester.enterText(find.byType(TextField), 'a🙂bc');
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      controller.selection = const TextSelection(
        baseOffset: 3,
        extentOffset: 4,
      );
      await tester.tap(find.byTooltip('表情'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SmileyPicker), findsOneWidget);
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.text, 'a🙂[g=经典/aini.gif]c');
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pump(const Duration(milliseconds: 100));
      final text = controller.text;
      await tester.tap(find.byTooltip('发送'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fixture.socket.sends, hasLength(1));
      final frame = fixture.socket.sends.single;
      expect(
        jsonDecode(
          frame.substring(frame.indexOf('\n\n') + 2, frame.length - 1),
        )['content'],
        text,
      );
      expect(controller.text, isEmpty);
      expect(find.byType(ChatMessageText), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ChatMessageText),
          matching: find.byType(Image),
        ),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('键盘'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SmileyPicker), findsNothing);
    },
  );

  testWidgets(
    'picker respects the message limit, changes category and clears with the identity',
    (tester) async {
      final fixture = await showChat(tester);
      await tester.enterText(
        find.byType(TextField),
        List.filled(1999, 'a').join(),
      );
      await tester.tap(find.byTooltip('表情'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        hasLength(1999),
      );
      expect(find.text('私信最多 2000 字，请缩短后再添加表情'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '小马'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byTooltip('aj.gif'), findsOneWidget);
      await fixture.deps.session.logout();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SmileyPicker), findsNothing);
      expect(find.byType(UserAvatar), findsNothing);
      expect(
        tester
            .widget<PopScope<Object?>>(
              find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
            )
            .canPop,
        isTrue,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(fixture.socket.sends, isEmpty);
    },
  );

  testWidgets(
    'picker remains usable with large text and a short keyboard viewport',
    (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await showChat(tester, scale: 2);
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.tap(find.byTooltip('表情'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byTooltip('aini.gif'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
