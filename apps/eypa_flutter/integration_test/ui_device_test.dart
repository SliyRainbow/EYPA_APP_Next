import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/features/messaging/message_list_tile.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/platform/playback/media_transport_factory.dart';
import 'package:eypa/platform/playback/video_player_adapter.dart';
import '../test/support/ui_dependencies.dart';
import 'support/oled_test_stage.dart';
import 'support/public_video.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'device: shared messages, dark theme, keyboard and route navigation',
    (tester) async {
      final deps = testDependencies();
      deps.settings.setThemeMode(ThemeMode.dark);
      // This account exists only in the in-memory test repository.
      await deps.session.login('first', 'fixture-only');
      try {
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('消息').last);
        await tester.pumpAndSettle();
        expect(find.byType(MessageListTile), findsOneWidget);
        expect(find.byType(SegmentedButton<bool>), findsNothing);
        await tester.tap(find.widgetWithText(Tab, '通知'));
        await tester.pumpAndSettle();
        expect(find.text('测试通知'), findsOneWidget);
        await tester.tap(find.widgetWithText(Tab, '私信'));
        await tester.pumpAndSettle();
        deps.settings.setThemeMode(ThemeMode.dark);
        await tester.pumpAndSettle();
        final theme = Theme.of(
          tester.element(find.byType(MessageListTile).first),
        );
        expect(theme.brightness, Brightness.dark);
        if (theme.platform == TargetPlatform.android) {
          expect(
            SystemChrome.latestStyle!.systemNavigationBarColor,
            Colors.transparent,
          );
          expect(
            SystemChrome.latestStyle!.systemNavigationBarIconBrightness,
            Brightness.light,
          );
        }
        await tester.tap(find.text('测试联系人'));
        await tester.pumpAndSettle();
        expect(find.text('只有当前账号可见的内容'), findsOneWidget);
        await tester.tap(find.byType(TextField));
        await tester.enterText(find.byType(TextField), 'Unsent local fixture');
        await tester.pumpAndSettle();
        expect(find.text('Unsent local fixture'), findsOneWidget);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.text('Unsent local fixture'), findsNothing);
        await tester.tap(find.text('首页').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<SearchBar>(find.byType(SearchBar)).focusNode!.hasFocus,
          isTrue,
        );
        await tester.enterText(find.byType(TextField), 'Snowdrop');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('Snowdrop · 雪花莲'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(SearchBar), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await clearToOledBlack(tester);
        deps.dispose();
      }
    },
  );

  const live = bool.fromEnvironment('EYPA_LIVE_PLAYBACK');
  testWidgets(
    'device: selected public MP4 initializes, plays, seeks and pauses',
    (tester) async {
      final oled = OledStageController('检索公开视频与预览授权');
      final api = ApiClient();
      final session = Session(NextAccountRepository(api), MemoryTokenStore());
      final media = MediaAccessCoordinator(
        NextMediaGateway(NextClient(api, session)),
        session,
      );
      final transport = createMediaTransport(media, session);
      final player = VideoPlayerAdapter(
        transport,
        session,
        deferBackgroundLoads: media.deferImageLoads,
      );
      try {
        debugPrint('Public playback check: search');
        final item = await pumpWithOledGuard(
          tester,
          oled,
          '检索公开视频与预览授权',
          () async {
            final found = await publicVideo(
              NextResourceRepository(NextClient(api, session)),
            );
            await publicMediaCheck(media, found.episodes.first.url);
            return found;
          },
        );
        debugPrint('Public playback check: initialize');
        oled.step('初始化详情页播放器控件');
        // Use the actual detail-page player, including its initialization and
        // controls. Testing only the adapter misses integration failures.
        await tester.pumpWidget(
          OledTestStage(
            controller: oled,
            child: PlayerPanel(player: player, source: item.episodes.first.url),
          ),
        );
        final deadline = DateTime.now().add(const Duration(seconds: 140));
        while (!player.initialized &&
            player.error == null &&
            DateTime.now().isBefore(deadline)) {
          oled.step();
          await tester.pump(const Duration(milliseconds: 250));
        }
        debugPrint('Public playback check: initialized');
        expect(player.error, isNull);
        expect(player.initialized, isTrue);
        // A live video texture has no idle frame for pumpAndSettle.
        debugPrint('Public playback check: play');
        oled.step('播放并推进视频帧');
        await tester.pump();
        await tester.tap(find.byTooltip('播放'));
        final playDeadline = DateTime.now().add(const Duration(seconds: 30));
        while ((!player.playing || player.position == Duration.zero) &&
            player.error == null &&
            DateTime.now().isBefore(playDeadline)) {
          oled.step();
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(player.playing, isTrue);
        expect(player.position, greaterThan(Duration.zero));
        oled.step('拖动至 30 秒处核验');
        await player.seek(const Duration(seconds: 30));
        debugPrint('Public playback check: seek');
        for (var i = 0; i < 16; i++) {
          oled.step();
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(player.error, isNull);
        expect(
          player.position,
          greaterThanOrEqualTo(const Duration(seconds: 30)),
        );
        await player.pause();
        debugPrint('Public playback check: paused');
        expect(player.playing, isFalse);
      } finally {
        await clearToOledBlack(tester);
        oled.dispose();
        player.dispose();
        await transport.close();
        media.dispose();
        session.dispose();
        api.close();
      }
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
