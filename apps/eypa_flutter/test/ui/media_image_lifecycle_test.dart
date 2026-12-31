import 'dart:async';
import 'dart:io';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/design_system/components/authorized_image_provider.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/media_fixture.dart';

int _authorizedDecodeWidth(WidgetTester tester, Finder mediaImageFinder) {
  final image = tester.widget<Image>(
    find.descendant(of: mediaImageFinder, matching: find.byType(Image)),
  );
  final scrollAware = image.image as ScrollAwareImageProvider;
  final provider = scrollAware.imageProvider as AuthorizedImageProvider;
  return provider.decodeWidth;
}

int? _assetCacheWidth(WidgetTester tester, Finder mediaImageFinder) {
  final image = tester.widget<Image>(
    find.descendant(of: mediaImageFinder, matching: find.byType(Image)),
  );
  final provider = image.image;
  if (provider is ResizeImage) {
    return provider.width;
  }
  return null;
}

void main() {
  testWidgets(
    'an image reload removed before its next frame handles a late transport cancellation',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      final reads = <Completer<http.Response>>[];
      fixture.getHandler = (_) {
        final read = Completer<http.Response>();
        reads.add(read);
        return read.future;
      };
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: 'https://media.example/uploads/cover.png',
            cache: cache,
          ),
        ),
      );
      await tester.pump();
      expect(reads, hasLength(1));
      // A new identity is watched, but no new download starts before a frame.
      await fixture.session.login('first', 'fixture');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(reads, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      for (final read in reads) {
        read.completeError(
          const SocketException('fixture transport cancelled'),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'omitting decodeWidth derives 64px-bucketed DPR-scaled widths clamped to 64..1280',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      final reads = <Completer<http.Response>>[];
      fixture.getHandler = (_) {
        final read = Completer<http.Response>();
        reads.add(read);
        return read.future;
      };
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      const thumb56Key = ValueKey('thumb-56');
      const thumb60Key = ValueKey('thumb-60');
      const icon18Key = ValueKey('icon-18');
      const hero500Key = ValueKey('hero-500');
      const asset56Key = ValueKey('asset-56');

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 3.0),
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: MediaImage(
                      key: thumb56Key,
                      source: 'https://media.example/uploads/thumb.png',
                      cache: cache,
                    ),
                  ),
                  SizedBox(
                    width: 60,
                    height: 60,
                    child: MediaImage(
                      key: thumb60Key,
                      source: 'https://media.example/uploads/thumb.png',
                      cache: cache,
                    ),
                  ),
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: MediaImage(
                      key: icon18Key,
                      source: 'https://media.example/uploads/icon.png',
                      cache: cache,
                    ),
                  ),
                  SizedBox(
                    width: 500,
                    height: 200,
                    child: MediaImage(
                      key: hero500Key,
                      source: 'https://media.example/uploads/hero.png',
                      cache: cache,
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: MediaImage(
                      key: asset56Key,
                      source: 'asset:assets/demo/gallery.webp',
                      cache: cache,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 56dp * 3 = 168px -> next 64px bucket = 192px.
      expect(_authorizedDecodeWidth(tester, find.byKey(thumb56Key)), 192);
      // 60dp * 3 = 180px -> shares the same 192px bucket.
      expect(_authorizedDecodeWidth(tester, find.byKey(thumb60Key)), 192);
      // 18dp * 3 = 54px -> clamped/bucketed to 64px.
      expect(_authorizedDecodeWidth(tester, find.byKey(icon18Key)), 64);
      // 500dp * 3 = 1500px -> clamped to 1280px.
      expect(_authorizedDecodeWidth(tester, find.byKey(hero500Key)), 1280);
      // Asset images derive the same bucketed cacheWidth.
      expect(_assetCacheWidth(tester, find.byKey(asset56Key)), 192);

      // Verify nearby widths share one (MediaImageKey, int) cache key.
      final provider56 =
          (tester
                          .widget<Image>(
                            find.descendant(
                              of: find.byKey(thumb56Key),
                              matching: find.byType(Image),
                            ),
                          )
                          .image
                      as ScrollAwareImageProvider)
                  .imageProvider
              as AuthorizedImageProvider;
      final provider60 =
          (tester
                          .widget<Image>(
                            find.descendant(
                              of: find.byKey(thumb60Key),
                              matching: find.byType(Image),
                            ),
                          )
                          .image
                      as ScrollAwareImageProvider)
                  .imageProvider
              as AuthorizedImageProvider;
      final key56 = await provider56.obtainKey(ImageConfiguration.empty);
      final key60 = await provider60.obtainKey(ImageConfiguration.empty);
      expect(key56, equals(key60));

      await tester.pumpWidget(const SizedBox.shrink());
      for (final read in reads) {
        read.completeError(
          const SocketException('fixture transport cancelled'),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'explicit decodeWidth bypasses LayoutBuilder and forwards exact width',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      final reads = <Completer<http.Response>>[];
      fixture.getHandler = (_) {
        final read = Completer<http.Response>();
        reads.add(read);
        return read.future;
      };
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      const networkKey = ValueKey('explicit-network');
      const assetKey = ValueKey('explicit-asset');

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 3.0),
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  // IntrinsicWidth throws if a descendant uses LayoutBuilder.
                  IntrinsicWidth(
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: MediaImage(
                        key: networkKey,
                        source: 'https://media.example/uploads/explicit.png',
                        cache: cache,
                        decodeWidth: 320,
                      ),
                    ),
                  ),
                  IntrinsicWidth(
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: MediaImage(
                        key: assetKey,
                        source: 'asset:assets/demo/gallery.webp',
                        cache: cache,
                        decodeWidth: 220,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byKey(networkKey),
          matching: find.byType(LayoutBuilder),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(assetKey),
          matching: find.byType(LayoutBuilder),
        ),
        findsNothing,
      );
      expect(_authorizedDecodeWidth(tester, find.byKey(networkKey)), 320);
      expect(_assetCacheWidth(tester, find.byKey(assetKey)), 220);

      await tester.pumpWidget(const SizedBox.shrink());
      for (final read in reads) {
        read.completeError(
          const SocketException('fixture transport cancelled'),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unbounded and zero-width constraints fall back to 960px without throwing',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      final reads = <Completer<http.Response>>[];
      fixture.getHandler = (_) {
        final read = Completer<http.Response>();
        reads.add(read);
        return read.future;
      };
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      const unboundedKey = ValueKey('unbounded-image');
      const zeroWidthKey = ValueKey('zero-width-image');

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 3.0),
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    height: 80,
                    child: UnconstrainedBox(
                      constrainedAxis: Axis.vertical,
                      child: MediaImage(
                        key: unboundedKey,
                        source: 'https://media.example/uploads/unbounded.png',
                        cache: cache,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 0,
                    height: 40,
                    child: MediaImage(
                      key: zeroWidthKey,
                      source: 'https://media.example/uploads/zero.png',
                      cache: cache,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(_authorizedDecodeWidth(tester, find.byKey(unboundedKey)), 960);
      expect(_authorizedDecodeWidth(tester, find.byKey(zeroWidthKey)), 960);

      await tester.pumpWidget(const SizedBox.shrink());
      for (final read in reads) {
        read.completeError(
          const SocketException('fixture transport cancelled'),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
