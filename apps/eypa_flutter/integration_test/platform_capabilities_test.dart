import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/platform/credentials/platform_token_store.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/platform/playback/media_transport_factory.dart';
import 'package:eypa/platform/playback/video_player_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'support/oled_test_stage.dart';
import 'support/public_video.dart';

class CountingClient extends http.BaseClient {
  final _delegate = http.Client();
  int grants = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.path.endsWith('/grants')) grants++;
    return _delegate.send(request);
  }

  @override
  void close() => _delegate.close();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('platform secure store supports credential roundtrip and clear', (
    tester,
  ) async {
    final oled = OledStageController('校验 Asset Store 安全存储');
    await tester.pumpWidget(OledTestStage(controller: oled));
    await tester.pump();
    final store = PlatformTokenStore();
    // This test is installed only in the independent development application.
    final prior = await store.read();
    final token = List.filled(32, 'f').join();
    try {
      await store.write(token);
      oled.step('校验凭据读取与清除');
      await tester.pump();
      expect(await store.read(), token);
      await store.clear();
      expect(await store.read(), isNull);
    } finally {
      if (prior != null) await store.write(prior);
      await clearToOledBlack(tester);
      oled.dispose();
    }
  });

  testWidgets(
    'real MP4 plays, seeks and renews permission through the loopback route',
    (tester) async {
      final oled = OledStageController('查询线上公开测试视频');
      final transportClient = CountingClient();
      final api = ApiClient(client: transportClient),
          store = MemoryTokenStore();
      final session = Session(NextAccountRepository(api), store);
      var elapsed = Duration.zero;
      final access = MediaAccessCoordinator(
        NextMediaGateway(NextClient(api, session)),
        session,
        monotonicNow: () => elapsed,
      );
      final transport = createMediaTransport(access, session);
      final player = VideoPlayerAdapter(transport, session);
      try {
        final resource = await pumpWithOledGuard(
          tester,
          oled,
          '查询线上公开测试视频',
          () => publicVideo(NextResourceRepository(NextClient(api, session))),
        );
        await pumpWithOledGuard(
          tester,
          oled,
          '缓冲并初始化 MP4 流',
          () => player.open(resource.episodes.first.url),
          mountStage: false,
        );
        expect(player.error, isNull);
        expect(player.initialized, isTrue);
        expect(player.duration, greaterThan(const Duration(seconds: 20)));
        oled.step('实机解码播放中');
        await tester.pumpWidget(
          OledTestStage(controller: oled, child: player.surface()),
        );
        await tester.pump();
        await player.toggle();
        final playDeadline = DateTime.now().add(const Duration(seconds: 30));
        while ((!player.playing || player.position == Duration.zero) &&
            player.error == null &&
            DateTime.now().isBefore(playDeadline)) {
          oled.step();
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(player.error, isNull);
        expect(player.playing, isTrue);
        expect(player.position, greaterThan(Duration.zero));
        await player.pause();
        // A monotonic clock injection makes permission renewal deterministic,
        // without changing system time or bypassing the real server grant.
        final probe = await transport.open(resource.episodes.first.url);
        final originalGrants = transportClient.grants;
        elapsed = const Duration(seconds: 125);
        final probeClient = http.Client();
        try {
          final statusCode = await pumpWithOledGuard(
            tester,
            oled,
            '校验 Loopback Range 授权续期',
            () async {
              final request = http.Request('HEAD', probe.uri)
                ..followRedirects = false;
              final response = await probeClient
                  .send(request)
                  .timeout(const Duration(seconds: 20));
              await readBounded(
                response.stream,
                64 * 1024,
              ).timeout(const Duration(seconds: 20));
              return response.statusCode;
            },
            mountStage: false,
          );
          expect(statusCode, anyOf(200, 206));
          expect(transportClient.grants, greaterThan(originalGrants));
        } finally {
          probeClient.close();
          await probe.close();
        }
        final target = Duration(
          milliseconds: player.duration.inMilliseconds ~/ 2,
        );
        oled.step('拖动进度至中点并续播');
        await player.seek(target);
        await player.toggle();
        final seekDeadline = DateTime.now().add(const Duration(seconds: 30));
        while ((!player.playing || player.position < target) &&
            player.error == null &&
            DateTime.now().isBefore(seekDeadline)) {
          oled.step();
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(player.error, isNull);
        expect(player.playing, isTrue);
        expect(player.position, greaterThanOrEqualTo(target));
        expect(transportClient.grants, greaterThan(originalGrants));
        await player.pause();
        await tester.pump();
      } finally {
        await clearToOledBlack(tester);
        oled.dispose();
        player.dispose();
        await transport.close();
        access.dispose();
        session.dispose();
        api.close();
      }
    },
    skip: !const bool.fromEnvironment('EYPA_LIVE_PLAYBACK'),
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
