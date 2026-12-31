import 'dart:convert';
import 'dart:typed_data';
import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_message_connection.dart';
import 'package:eypa/data/next/next_message_repository.dart';
import 'package:eypa/data/next/next_smiley_catalog.dart';
import 'package:eypa/design_system/components/user_avatar.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/comments/comment_editor.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/community/topic_composer_screen.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_message_text.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/smiley_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/comment_fixture.dart';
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

  test(
    'insertSmileyIntoController handles invalid selection, range replacement, cursor placement, and canInsert guard',
    () {
      const smiley = Smiley(
        '[g=经典/aini.gif]',
        'assets/smilies/classic/aini.gif',
        'aini.gif',
      );
      final controller = TextEditingController(text: 'hello');
      addTearDown(controller.dispose);

      // Invalid selection appends at end and places collapsed cursor at end.
      controller.value = const TextEditingValue(
        text: 'hello',
        selection: TextSelection.collapsed(offset: -1),
      );
      expect(insertSmileyIntoController(controller, smiley), isTrue);
      expect(controller.text, 'hello[g=经典/aini.gif]');
      expect(
        controller.selection,
        TextSelection.collapsed(offset: 'hello'.length + smiley.code.length),
      );

      // Selected range is replaced and cursor collapses right after inserted code.
      controller.value = const TextEditingValue(
        text: 'abCDcd',
        selection: TextSelection(baseOffset: 2, extentOffset: 4),
      );
      expect(insertSmileyIntoController(controller, smiley), isTrue);
      expect(controller.text, 'ab[g=经典/aini.gif]cd');
      expect(
        controller.selection,
        TextSelection.collapsed(offset: 2 + smiley.code.length),
      );

      // Rejecting via canInsert leaves text and selection untouched.
      const before = TextEditingValue(
        text: 'limit',
        selection: TextSelection(baseOffset: 1, extentOffset: 3),
      );
      controller.value = before;
      expect(
        insertSmileyIntoController(
          controller,
          smiley,
          canInsert: (nextText) => nextText.length <= 10,
        ),
        isFalse,
      );
      expect(controller.value, before);
    },
  );

  testWidgets(
    'ChatScreen checks UTF-16 length > 2000 with SnackBar and collapses cursor after insertion',
    (tester) async {
      await showChat(tester);
      final field = find.byType(TextField);
      final controller = tester.widget<TextField>(field).controller!;

      // 995 surrogate-pair emojis = 1990 UTF-16 code units (< 2000),
      // inserting a 15-code-unit smiley pushes UTF-16 length to 2005 (> 2000).
      final nearLimit = List.filled(995, '🙂').join();
      controller.value = TextEditingValue(
        text: nearLimit,
        selection: TextSelection.collapsed(offset: nearLimit.length),
      );
      await tester.tap(find.byTooltip('表情'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.text, nearLimit);
      expect(find.text('私信最多 2000 字，请缩短后再添加表情'), findsOneWidget);

      // Replacing a range within the limit updates text and collapses cursor.
      controller.value = const TextEditingValue(
        text: 'hi!!',
        selection: TextSelection(baseOffset: 2, extentOffset: 3),
      );
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.text, 'hi[g=经典/aini.gif]!');
      expect(
        controller.selection,
        const TextSelection.collapsed(offset: 2 + '[g=经典/aini.gif]'.length),
      );
    },
  );

  testWidgets(
    'CommentEditor enforces grapheme cluster maxContentLength silently and updates draft on valid insertion',
    (tester) async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'fixture');
      final repo = _SmileyCommentFixture();
      final model = CommentsViewModel(repo, 7, session);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentEditor(
              model: model,
              identityGeneration: session.generation,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('comment-input'));
      final controller = tester.widget<TextField>(field).controller!;
      await tester.tap(find.byTooltip('表情'));
      await tester.pumpAndSettle();

      // 3990 emojis = 3990 grapheme clusters (7980 UTF-16 code units).
      // Inserting a 15-grapheme smiley -> 4005 > 4000: silently ignored.
      final tooLong = List.filled(3990, '🙂').join();
      controller.value = TextEditingValue(
        text: tooLong,
        selection: TextSelection.collapsed(offset: tooLong.length),
      );
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pumpAndSettle();
      expect(controller.text, tooLong);
      expect(model.draft(), '');
      expect(find.byType(SnackBar), findsNothing);

      // 3985 emojis = 3985 grapheme clusters (7970 UTF-16 code units).
      // Inserting a 15-grapheme smiley -> 4000 <= 4000: allowed!
      final exactFit = List.filled(3985, '🙂').join();
      controller.value = TextEditingValue(
        text: exactFit,
        selection: TextSelection.collapsed(offset: exactFit.length),
      );
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pumpAndSettle();
      const code = '[g=经典/aini.gif]';
      expect(controller.text, '$exactFit$code');
      expect(
        controller.selection,
        TextSelection.collapsed(offset: exactFit.length + code.length),
      );
      expect(model.draft(), '$exactFit$code');
    },
  );

  testWidgets(
    'TopicComposerScreen allows uncapped smiley insertion and places cursor after inserted code',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: TopicComposerScreen(
            boards: const [
              ForumBoard(
                id: 1,
                slug: 'general',
                name: '综合',
                description: '',
                categoryName: '',
                icon: '',
                topicCount: 0,
                replyCount: 0,
                followCount: 0,
                followed: false,
                canPost: true,
              ),
            ],
            smileyCategories: nextSmileyCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bodyField = find.byKey(const ValueKey('topic-body-input'));
      final controller = tester.widget<TextField>(bodyField).controller!;
      final longText = List.filled(2500, 'a').join();
      controller.value = TextEditingValue(
        text: longText,
        selection: const TextSelection(baseOffset: 5, extentOffset: 10),
      );
      await tester.pumpAndSettle();

      final smileyButton = find.text('插入表情');
      await tester.ensureVisible(smileyButton);
      await tester.pumpAndSettle();
      await tester.tap(smileyButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('aini.gif'));
      await tester.pumpAndSettle();

      const code = '[g=经典/aini.gif]';
      expect(
        controller.text,
        '${longText.substring(0, 5)}$code${longText.substring(10)}',
      );
      expect(
        controller.selection,
        TextSelection.collapsed(offset: 5 + code.length),
      );
    },
  );

  testWidgets(
    'ChatScreen pending photo preview bounds Image.memory decode width via ResizeImage across DPR values',
    (tester) async {
      final bytes = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
        0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
        0x54, 0x08, 0xD7, 0x63, 0xB8, 0x9B, 0xEE, 0x1F,
        0x00, 0x03, 0x5F, 0x01, 0xA8, 0x7C, 0x1E, 0x4D,
        0x1B, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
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
      final model = ChatViewModel(
        repository,
        2,
        deps.session,
        avatar: 'asset:assets/demo/avatar.webp',
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        deps.dispose();
        fixture.api.close();
      });

      model.setPendingImage(
        UploadableImage(
          bytes: bytes,
          fileName: 'pending.png',
          mimeType: 'image/png',
        ),
      );

      Future<ResizeImage> pumpAtDpr(double dpr) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(devicePixelRatio: dpr),
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: ChatScreen(
                model: model,
                title: '测试联系人',
                images: deps.images,
              ),
            ),
          ),
        );
        await tester.pump();

        final memoryImages = tester.widgetList<Image>(find.byType(Image)).where(
          (img) {
            final provider = img.image;
            return provider is MemoryImage ||
                (provider is ResizeImage &&
                    provider.imageProvider is MemoryImage);
          },
        ).toList();
        expect(memoryImages, hasLength(1));

        final provider = memoryImages.single.image;
        expect(provider, isA<ResizeImage>());
        final resized = provider as ResizeImage;
        expect(resized.imageProvider, isA<MemoryImage>());
        expect((resized.imageProvider as MemoryImage).bytes, same(bytes));
        return resized;
      }

      // Low DPR clamps to minimum 96 px.
      expect((await pumpAtDpr(1.0)).width, 96);

      // Standard DPR scales with 48 dp preview (48 * 3 = 144).
      expect((await pumpAtDpr(3.0)).width, 144);

      // High DPR clamps to maximum 240 px.
      expect((await pumpAtDpr(6.0)).width, 240);
    },
  );
}

class _SmileyCommentFixture extends CommentFixture {
  @override
  List<SmileyCategory> get smileyCategories => nextSmileyCategories;
}
