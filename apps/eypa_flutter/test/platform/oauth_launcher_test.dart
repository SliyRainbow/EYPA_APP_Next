import 'package:eypa/platform/oauth/platform_oauth_launcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'PlatformOAuthLauncher consumes cold-start callback, forwards warm callbacks and rejects unsafe URLs',
    () async {
      const channel = MethodChannel('cn.eqmemory.eypa/oauth-test');
      final opened = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'callbackUri':
                return 'eypa-dev://oauth/callback';
              case 'consumeInitialCallback':
                return 'eypa-dev://oauth/callback?code=efc_cold&state=s1';
              case 'openBrowser':
                opened.add((call.arguments as Map)['url'] as String);
                return null;
              default:
                return null;
            }
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final launcher = PlatformOAuthLauncher(channel: channel);
      addTearDown(launcher.dispose);

      expect(
        (await launcher.callbackUri()).toString(),
        'eypa-dev://oauth/callback',
      );
      final seen = <Uri>[];
      final sub = launcher.callbacks.listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(seen.single.queryParameters['code'], 'efc_cold');

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall(
                'onCallback',
                'eypa-dev://oauth/callback?code=efc_warm&state=s2',
              ),
            ),
            (_) {},
          );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall(
                'onCallback',
                'eypa-dev://oauth/callback?code=bad#fragment',
              ),
            ),
            (_) {},
          );
      await pumpEventQueue();
      expect(seen.map((u) => u.queryParameters['code']), [
        'efc_cold',
        'efc_warm',
      ]);

      await launcher.openBrowser(
        Uri.parse('https://next.eqmemory.cn/oauth/authorize?client_id=1'),
      );
      expect(opened, ['https://next.eqmemory.cn/oauth/authorize?client_id=1']);

      await expectLater(
        launcher.openBrowser(Uri.parse('http://next.eqmemory.cn/oauth')),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(
        launcher.openBrowser(Uri.parse('https://next.eqmemory.cn/oauth#leak')),
        throwsA(isA<PlatformException>()),
      );
    },
  );
}
