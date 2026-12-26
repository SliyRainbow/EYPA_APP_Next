import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:http/http.dart' as http;
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/features/resources/resource_gallery_pager.dart';
import 'package:eypa/features/resources/gallery_screen.dart';
import '../test/support/media_fixture.dart';
import 'support/oled_test_stage.dart';

class CountingClient extends http.BaseClient {
  CountingClient(this.inner, this.count);
  final http.Client inner;
  final void Function(http.BaseRequest request) count;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    count(request);
    return inner.send(request);
  }

  @override
  void close() => inner.close();
}

bool imageReady(WidgetTester tester, String source) {
  final image = find.byWidgetPredicate(
    (widget) => widget is MediaImage && widget.source == source,
  );
  return tester
      .widgetList<RawImage>(
        find.descendant(of: image, matching: find.byType(RawImage)),
      )
      .any((widget) => widget.image != null);
}

Future<void> waitForGallery(WidgetTester tester, bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 90));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Gallery image did not become ready');
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> exerciseGallery(
  WidgetTester tester,
  MediaImageCache cache,
  List<String> sources,
  int Function() reads,
) async {
  final active = ValueNotifier(true);
  final visible = ValueNotifier(true);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark().copyWith(scaffoldBackgroundColor: Colors.black),
      builder: (context, child) => ValueListenableBuilder<bool>(
        valueListenable: active,
        builder: (context, value, _) =>
            TickerMode(enabled: value, child: child!),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, show, _) {
              if (!show) return const SizedBox.shrink();
              return ResourceGalleryPager(
                sources: sources,
                images: cache,
                onOpen: (index) => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GalleryScreen(
                      sources: sources,
                      images: cache,
                      initialIndex: index,
                      onSave: (_) {},
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await waitForGallery(tester, () => imageReady(tester, sources.first));
  final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
  pages.jumpToPage(13);
  await waitForGallery(tester, () => imageReady(tester, sources[13]));
  await tester.pump(const Duration(milliseconds: 180));
  expect(find.text('14/19'), findsOneWidget);
  expect(
    tester
        .widget<AnimatedContainer>(find.byKey(const ValueKey('gallery-dot-13')))
        .constraints!
        .maxWidth,
    14,
  );
  pages.jumpToPage(14);
  await waitForGallery(tester, () => imageReady(tester, sources[14]));
  final before = reads();
  pages.jumpToPage(13);
  await tester.pump();
  expect(imageReady(tester, sources[13]), isTrue);
  expect(reads(), before);
  visible.value = false;
  await tester.pump();
  visible.value = true;
  await tester.pump();
  expect(find.text('14/19'), findsOneWidget);
  expect(imageReady(tester, sources[13]), isTrue);
  expect(reads(), before);
  active.value = false;
  await tester.pump();
  active.value = true;
  await tester.pump();
  expect(imageReady(tester, sources[13]), isTrue);
  expect(reads(), before);
  await tester.tap(find.byType(PageView));
  await tester.pump(const Duration(milliseconds: 350));
  await waitForGallery(tester, () => imageReady(tester, sources[13]));
  expect(find.text('14 / 19'), findsOneWidget);
  expect(reads(), before);
  expect(tester.takeException(), isNull);
  await clearToOledBlack(tester);
  active.dispose();
  visible.dispose();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'device: 19-picture indicators, decoded reuse, focus and full-screen reuse',
    (tester) async {
      final fixture = MediaFixture();
      final bytes = await rootBundle.load('assets/demo/gallery.webp');
      fixture.getHandler = (_) async => http.Response.bytes(
        bytes.buffer.asUint8List(),
        200,
        headers: {'content-type': 'image/webp'},
      );
      final cache = MediaImageCache(fixture.access, fixture.session);
      try {
        await exerciseGallery(
          tester,
          cache,
          List.generate(19, (i) => 'https://media.example/image-$i.webp'),
          () => fixture.gets,
        );
      } finally {
        await clearToOledBlack(tester);
        cache.dispose();
        fixture.dispose();
      }
    },
  );
  testWidgets(
    'device: 森林子的画 uses no redundant grants and no new GET on a warm revisit',
    (tester) async {
      final oled = OledStageController('读取公开 19 图集元数据');
      var grantCalls = 0, bodies = 0;
      final api = ApiClient(
        client: CountingClient(http.Client(), (request) {
          if (request.url.path.endsWith('/grants')) grantCalls++;
        }),
      );
      final session = Session(NextAccountRepository(api), MemoryTokenStore());
      final client = NextClient(api, session);
      final access = MediaAccessCoordinator(
        NextMediaGateway(client),
        session,
        transport: CountingClient(http.Client(), (_) => bodies++),
      );
      final cache = MediaImageCache(access, session);
      try {
        final gallery = await pumpWithOledGuard(
          tester,
          oled,
          '读取公开 19 图集元数据',
          () async {
            final results = await NextResourceRepository(
              client,
            ).page(1, category: 2, query: '森林子的画');
            final summary = results.items.firstWhere(
              (item) => item.title.contains('森林子的画'),
            );
            return NextResourceRepository(client).detail(summary.id);
          },
        );
        expect(gallery.gallery, hasLength(19));
        await exerciseGallery(tester, cache, gallery.gallery, () => bodies);
        expect(grantCalls, 0);
      } finally {
        await clearToOledBlack(tester);
        oled.dispose();
        cache.dispose();
        access.dispose();
        session.dispose();
        api.close();
      }
    },
    skip: !const bool.fromEnvironment('EYPA_LIVE_IMAGES'),
  );
}
