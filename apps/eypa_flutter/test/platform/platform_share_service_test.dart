import 'package:eypa/platform/sharing/platform_share_service.dart';
import 'package:eypa/platform/sharing/share_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cn.eqmemory.eypa/sharing');
  const service = PlatformShareService();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'system sharing sends only a bounded title and a public page URL',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      await service.shareLink(
        Uri.parse('https://example.test/123.html'),
        title: '作品标题',
      );
      expect(calls.single.method, 'shareLink');
      expect(calls.single.arguments, {
        'title': '作品标题',
        'url': 'https://example.test/123.html',
      });
      await service.shareLink(
        Uri.parse('https://example.test/?p=123'),
        title: List.filled(350, '🌟').join(),
      );
      expect((calls.last.arguments['title'] as String).runes, hasLength(300));
    },
  );

  test(
    'unsupported platforms and native failures keep the copy-link fallback usable',
    () async {
      final link = Uri.parse('https://example.test/123.html');
      await expectLater(
        service.shareLink(link, title: '作品'),
        throwsA(isA<ShareUnavailable>()),
      );
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'native',
          message: 'sensitive-native-details',
        );
      });
      await expectLater(
        service.shareLink(link, title: '作品'),
        throwsA(
          isA<ShareUnavailable>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('sensitive-native-details')),
          ),
        ),
      );
    },
  );

  test(
    'invalid and credential-bearing links never reach a native channel',
    () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        calls++;
        return null;
      });
      for (final link in [
        'file:///private',
        'http://example.test/123',
        'https://user:secret@example.test/123',
      ]) {
        await expectLater(
          service.shareLink(Uri.parse(link), title: '作品'),
          throwsA(isA<ShareUnavailable>()),
        );
      }
      expect(calls, 0);
    },
  );
}
