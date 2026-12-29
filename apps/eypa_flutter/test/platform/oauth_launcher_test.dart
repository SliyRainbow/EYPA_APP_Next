import 'package:eypa/platform/oauth/oauth_launcher.dart';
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

  test(
    'PlatformOAuthLauncher derives paymentReturnUri, isolates paymentCallbacks from OAuth callbacks, and validates HTTPS launch URLs',
    () async {
      const channel = MethodChannel('cn.eqmemory.eypa/oauth-payment-test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'callbackUri':
                return 'eypa-dev://oauth/callback';
              case 'consumeInitialCallback':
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
        (await launcher.paymentReturnUri()).toString(),
        'eypa-dev://payment/return',
      );

      final oauthSeen = <Uri>[];
      final paymentSeen = <Uri>[];
      final sub1 = launcher.callbacks.listen(oauthSeen.add);
      final sub2 = launcher.paymentCallbacks.listen(paymentSeen.add);
      addTearDown(sub1.cancel);
      addTearDown(sub2.cancel);

      for (final raw in [
        'eypa-dev://payment/return?orderId=12',
        'eypa://payment/return?payNo=RCH-1',
        'eypa://payment/return?orderId=99#bad',
        'https://evil.example.com/payment/return?orderId=12',
        'eypa-dev://oauth/callback?code=c1&state=s1',
      ]) {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall('onCallback', raw),
              ),
              (_) {},
            );
      }
      await pumpEventQueue();

      expect(oauthSeen.map((u) => u.queryParameters['code']), ['c1']);
      expect(paymentSeen.map((u) => u.toString()), [
        'eypa-dev://payment/return?orderId=12',
        'eypa://payment/return?payNo=RCH-1',
      ]);

      expect(
        OAuthLauncher.parseValidHttpsLaunchUrl(
          'https://eqmemory.cn/api/v1/commerce/payments/launch/ticket',
        ),
        isNotNull,
      );
      expect(
        OAuthLauncher.parseValidHttpsLaunchUrl(
          'http://eqmemory.cn/api/v1/commerce/payments/launch/ticket',
        ),
        isNull,
      );
      expect(
        OAuthLauncher.parseValidHttpsLaunchUrl(
          'https://user:pass@eqmemory.cn/launch/ticket',
        ),
        isNull,
      );
      expect(
        OAuthLauncher.parseValidHttpsLaunchUrl(
          'https://eqmemory.cn/launch/ticket#frag',
        ),
        isNull,
      );
    },
  );
}
