import 'dart:async';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/features/resources/resource_gallery_pager.dart';
import 'package:eypa/features/resources/gallery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/media_fixture.dart';

Future<void> waitForImage(WidgetTester tester) async {
  for (var i = 0; i < 50 && find.byType(RawImage).evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets(
    'scrolling a gallery out of the tree restores its selected page',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      final visible = ValueNotifier(true);
      addTearDown(() {
        visible.dispose();
        cache.dispose();
        fixture.dispose();
      });
      final sources = List.filled(19, 'asset:assets/demo/gallery.webp');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (context, show, _) => show
                  ? ResourceGalleryPager(
                      sources: sources,
                      images: cache,
                      onOpen: (_) {},
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(13);
      await tester.pumpAndSettle();
      visible.value = false;
      await tester.pump();
      visible.value = true;
      await tester.pumpAndSettle();
      expect(find.text('14/19'), findsOneWidget);
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        13,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'leaving a queued image cancels its work without an unhandled codec error',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxConcurrentLoads: 1,
      );
      final gate = Completer<http.Response>();
      fixture.getHandler = (_) => gate.future;
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      Widget page(bool second) => MaterialApp(
        home: Column(
          children: [
            SizedBox(
              height: 100,
              child: MediaImage(
                source: 'https://media.example/a.png',
                cache: cache,
              ),
            ),
            if (second)
              SizedBox(
                height: 100,
                child: MediaImage(
                  source: 'https://media.example/b.png',
                  cache: cache,
                ),
              ),
          ],
        ),
      );
      await tester.pumpWidget(page(true));
      await tester.pump();
      expect(cache.queuedLoads, 1);
      await tester.pumpWidget(page(false));
      await tester.pump();
      expect(cache.queuedLoads, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      gate.completeError(StateError('fixture cancelled'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'an already painted image survives inactive focus and returns without downloading',
    (tester) async {
      final fixture = MediaFixture();
      final data = await rootBundle.load('assets/demo/gallery.webp');
      fixture.getHandler = (_) async => http.Response.bytes(
        data.buffer.asUint8List(),
        200,
        headers: {'content-type': 'image/webp'},
      );
      final cache = MediaImageCache(fixture.access, fixture.session);
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      Widget page(bool active) => MaterialApp(
        home: TickerMode(
          enabled: active,
          child: MediaImage(
            source: 'https://media.example/a.webp',
            cache: cache,
            decodeWidth: 64,
          ),
        ),
      );
      await tester.pumpWidget(page(true));
      await waitForImage(tester);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      await tester.pumpWidget(page(false));
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      await tester.pumpWidget(page(true));
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(fixture.gets, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'an expired authorization or a new identity cannot reuse old decoded pixels',
    (tester) async {
      final fixture = MediaFixture();
      final data = await rootBundle.load('assets/demo/gallery.webp');
      fixture.getHandler = (_) async => http.Response.bytes(
        data.buffer.asUint8List(),
        200,
        headers: {'content-type': 'image/webp'},
      );
      final cache = MediaImageCache(fixture.access, fixture.session);
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      Widget page() => MaterialApp(
        home: MediaImage(
          source: 'https://media.example/a.webp',
          cache: cache,
          decodeWidth: 64,
        ),
      );
      await tester.pumpWidget(page());
      await waitForImage(tester);
      expect(find.byType(RawImage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.elapsed = const Duration(minutes: 3);
      fixture.denied = true;
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);
      expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
      await fixture.session.login('second', 'fixture');
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'a decoded image returns without a placeholder or second download after bytes were evicted',
    (tester) async {
      final fixture = MediaFixture();
      final data = await rootBundle.load('assets/demo/gallery.webp');
      fixture.getHandler = (_) async => http.Response.bytes(
        data.buffer.asUint8List(),
        200,
        headers: {'content-type': 'image/webp'},
      );
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxBytes: 1,
      );
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      Widget image() => MaterialApp(
        home: MediaImage(
          source: 'https://media.example/picture.webp',
          cache: cache,
          decodeWidth: 64,
        ),
      );
      await tester.pumpWidget(image());
      await tester.pumpAndSettle();
      await waitForImage(tester);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(cache.encodedBytes, 0);
      expect(fixture.gets, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(image());
      expect(find.byIcon(Icons.image_outlined), findsNothing);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(fixture.gets, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    '19-photo indicators advance beyond photo eight and preserve the selected page on rebuild',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = MediaFixture();
      // Assets keep this indicator regression independent from transport latency.
      final deps = MediaImageCache(fixture.access, fixture.session);
      addTearDown(() {
        deps.dispose();
        fixture.dispose();
      });
      final sources = List.generate(
        19,
        (i) => 'asset:assets/demo/gallery.webp',
      );
      Widget pager(List<String> values) => MaterialApp(
        home: Scaffold(
          body: ResourceGalleryPager(
            sources: values,
            images: deps,
            onOpen: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(pager(sources));
      await tester.pumpAndSettle();
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      pages.jumpToPage(13);
      await tester.pumpAndSettle();
      expect(find.text('14/19'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedContainer>(
              find.byKey(const ValueKey('gallery-dot-13')),
            )
            .constraints!
            .maxWidth,
        14,
      );
      pages.jumpToPage(14);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AnimatedContainer>(
              find.byKey(const ValueKey('gallery-dot-14')),
            )
            .constraints!
            .maxWidth,
        14,
      );
      await tester.pumpWidget(pager(List.of(sources)));
      await tester.pumpAndSettle();
      expect(find.text('15/19'), findsOneWidget);
      await tester.pumpWidget(pager(sources.take(2).toList()));
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'the full-screen viewer clamps its initial index and handles an empty source list',
    (tester) async {
      final fixture = MediaFixture();
      final images = MediaImageCache(fixture.access, fixture.session);
      addTearDown(() {
        images.dispose();
        fixture.dispose();
      });
      Widget viewer(List<String> sources) => MaterialApp(
        home: GalleryScreen(
          sources: sources,
          images: images,
          initialIndex: 99,
          onSave: (_) {},
        ),
      );
      await tester.pumpWidget(viewer(['asset:assets/demo/gallery.webp']));
      await tester.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);
      await tester.pumpWidget(viewer([]));
      await tester.pumpAndSettle();
      expect(find.text('0 / 0'), findsOneWidget);
      expect(find.text('暂无图片'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
