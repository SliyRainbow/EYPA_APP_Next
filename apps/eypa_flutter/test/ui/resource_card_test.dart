import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/resources/resource_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

Resource _musicResource({
  String cover = 'asset:assets/demo/cover-music.webp',
}) => Resource(
  id: 42,
  title: 'Twilight Overture',
  cover: cover,
  author: 'Celestia Ensemble',
  authorId: 7,
  avatar: '',
  kind: ResourceKind.music,
  excerpt: 'Orchestral arrangement recorded live in Canterlot.',
  durationMs: 225000,
  tags: const ['交响乐', '同人音乐'],
  music: const MusicInfo(
    albumTitle: 'Equestria Nocturne',
    albumArtist: 'Celestia Ensemble',
    durationMs: 225000,
  ),
);

void main() {
  group('ResourceCard wide music capsule', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final modeLabel = brightness == Brightness.dark ? 'dark' : 'light';

      testWidgets(
        'renders tonal gradient DecoratedBox with single cover MediaImage and zero ImageFiltered/Opacity in $modeLabel mode',
        (tester) async {
          final deps = testDependencies();
          addTearDown(deps.dispose);

          final theme = brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light();
          var tapped = false;

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 320,
                    child: ResourceCard(
                      resource: _musicResource(),
                      images: deps.images,
                      decodeWidth: 640,
                      onTap: () => tapped = true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final capsuleFinder = find.byKey(
            const ValueKey('music-card-wide-capsule'),
          );
          expect(capsuleFinder, findsOneWidget);

          final capsule = tester.widget<DecoratedBox>(capsuleFinder);
          final decoration = capsule.decoration as BoxDecoration;
          final gradient = decoration.gradient! as LinearGradient;
          final scheme = theme.colorScheme;
          final isDark = brightness == Brightness.dark;

          expect(gradient.colors, [
            scheme.surfaceContainerHigh.withValues(alpha: isDark ? 0.72 : 0.68),
            scheme.primaryContainer.withValues(alpha: isDark ? 0.28 : 0.36),
          ]);
          expect(decoration.borderRadius, BorderRadius.circular(12));

          // Zero saveLayer blur/opacity wrappers anywhere in the card.
          expect(find.byType(ImageFiltered), findsNothing);
          expect(find.byType(Opacity), findsNothing);

          // Exactly one MediaImage for the cover art (no duplicate backdrop).
          final mediaImages = find.byType(MediaImage);
          expect(mediaImages, findsOneWidget);
          final coverImage = tester.widget<MediaImage>(mediaImages);
          expect(coverImage.source, 'asset:assets/demo/cover-music.webp');
          expect(coverImage.decodeWidth, 640);

          // Metadata, play badge, tags, and tap target remain intact.
          expect(find.text('Twilight Overture'), findsOneWidget);
          expect(
            find.text('Celestia Ensemble · Equestria Nocturne'),
            findsOneWidget,
          );
          expect(find.text('03:45'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('music-card-play-badge')),
            findsOneWidget,
          );
          expect(
            find.text('Orchestral arrangement recorded live in Canterlot.'),
            findsOneWidget,
          );

          await tester.tap(find.byType(ResourceCard));
          expect(tapped, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'renders placeholder icon with zero MediaImage when wide music cover is empty',
      (tester) async {
        final deps = testDependencies();
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: ResourceCard(
                    resource: _musicResource(cover: ''),
                    images: deps.images,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('music-card-wide-capsule')),
          findsOneWidget,
        );
        expect(find.byType(MediaImage), findsNothing);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(Opacity), findsNothing);
        expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'uses square album layout without wide capsule when width is below 252dp',
      (tester) async {
        final deps = testDependencies();
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 180,
                  child: ResourceCard(
                    resource: _musicResource(),
                    images: deps.images,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('music-card-wide-capsule')),
          findsNothing,
        );
        expect(find.byType(MediaImage), findsOneWidget);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(Opacity), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
