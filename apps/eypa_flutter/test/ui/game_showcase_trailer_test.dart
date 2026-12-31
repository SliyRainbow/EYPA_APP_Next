import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/resources/game_showcase_strip.dart';
import 'package:eypa/features/resources/game_trailer_player_screen.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _RecordingPlayer extends PlaybackAdapter {
  final List<String> openedSources = [];
  int pauseCalls = 0;
  bool _initialized = false;
  bool _playing = false;
  bool disposed = false;

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => const Duration(seconds: 90);
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get error => null;

  @override
  Future<void> open(String source) async {
    openedSources.add(source);
    _initialized = true;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    if (!_playing) return;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Widget surface() =>
      const SizedBox.expand(key: ValueKey('trailer-video-surface'));
}

class _SingleGameRepository extends DemoResourceRepository {
  _SingleGameRepository(this._gameDetail);

  final Resource _gameDetail;

  @override
  Future<Resource> detail(int id) async {
    if (id == _gameDetail.id) return _gameDetail;
    return super.detail(id);
  }

  @override
  Future<List<Resource>> related(Resource resource) async => const [];
}

Resource _buildGameWithTrailers() => Resource(
  id: 901,
  title: '星光冒险记',
  cover: 'asset:assets/demo/portals.webp',
  author: 'EYPA Game Lab',
  authorId: 1,
  avatar: 'asset:assets/demo/avatar.webp',
  kind: ResourceKind.game,
  gallery: const ['asset:assets/demo/portals.webp'],
  game: GameInfo(
    developer: 'EYPA Game Lab',
    engine: 'Godot',
    platforms: const [GamePlatform.windows, GamePlatform.android],
    screenshots: const ['asset:assets/demo/portals.webp'],
    media: const [
      GameShowcaseMedia(
        kind: GameShowcaseMediaKind.image,
        source: 'asset:assets/demo/portals.webp',
        label: '主城实机',
        mimeType: 'image/webp',
      ),
      GameShowcaseMedia(
        kind: GameShowcaseMediaKind.video,
        source: 'eypa-asset:9101',
        label: '首曝实机宣传片',
        mimeType: 'video/mp4',
        durationMs: 95000,
      ),
    ],
  ),
);

void main() {
  testWidgets(
    'ResourceDetailScreen renders game trailer tile with play indicator and opens PlayerPanel on tap',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);

      final game = _buildGameWithTrailers();
      final repo = _SingleGameRepository(game);
      final player = _RecordingPlayer();
      List<String>? openedGalleryImages;
      int? openedGalleryIndex;

      final vm = ResourceDetailViewModel(
        repo,
        game,
        deps.session,
        profiles: deps.profiles,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            comments: CommentsViewModel(deps.comments, game.id, deps.session),
            images: deps.images,
            player: player,
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (images, index) {
              openedGalleryImages = images;
              openedGalleryIndex = index;
            },
            onDownload: (_) {},
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Showcase strip renders both screenshot and trailer tiles.
      expect(find.byType(GameShowcaseStrip), findsOneWidget);
      final trailerThumb = find.byKey(const ValueKey('game-showcase-thumb-1'));
      expect(trailerThumb, findsOneWidget);
      expect(
        find.descendant(
          of: trailerThumb,
          matching: find.byIcon(Icons.play_arrow_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: trailerThumb, matching: find.text('首曝实机宣传片')),
        findsOneWidget,
      );

      // Tapping the image stage item still opens image gallery with only images.
      await tester.tap(find.byKey(const ValueKey('game-showcase-stage-0')));
      await tester.pump();
      expect(openedGalleryImages, ['asset:assets/demo/portals.webp']);
      expect(openedGalleryIndex, 0);

      // Tapping the trailer tile opens GameTrailerPlayerScreen with PlayerPanel.
      await tester.tap(trailerThumb);
      await tester.pumpAndSettle();
      expect(find.byType(GameTrailerPlayerScreen), findsOneWidget);
      expect(find.byType(PlayerPanel), findsOneWidget);
      expect(player.openedSources, ['eypa-asset:9101']);

      // Closing the trailer player pauses playback and returns to detail screen.
      Navigator.of(tester.element(find.byType(GameTrailerPlayerScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(GameTrailerPlayerScreen), findsNothing);
      expect(player.pauseCalls, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'GameShowcaseStrip plays trailer-first stage on tap and maps screenshot gallery index excluding trailers',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);

      final trailerFirstGame = Resource(
        id: 902,
        title: '幻影编年史',
        cover: 'asset:assets/demo/portals.webp',
        author: 'EYPA Game Lab',
        authorId: 1,
        avatar: 'asset:assets/demo/avatar.webp',
        kind: ResourceKind.game,
        gallery: const [
          'asset:assets/demo/portals.webp',
          'asset:assets/demo/avatar.webp',
        ],
        game: GameInfo(
          developer: 'EYPA Game Lab',
          engine: 'Godot',
          screenshots: const [
            'asset:assets/demo/portals.webp',
            'asset:assets/demo/avatar.webp',
          ],
          media: const [
            GameShowcaseMedia(
              kind: GameShowcaseMediaKind.video,
              source: 'eypa-asset:9201',
              label: '发售宣传片',
              mimeType: 'video/mp4',
              durationMs: 95000,
            ),
            GameShowcaseMedia(
              kind: GameShowcaseMediaKind.image,
              source: 'asset:assets/demo/portals.webp',
              mimeType: 'image/webp',
            ),
            GameShowcaseMedia(
              kind: GameShowcaseMediaKind.image,
              source: 'asset:assets/demo/avatar.webp',
              mimeType: 'image/webp',
            ),
          ],
        ),
      );
      final repo = _SingleGameRepository(trailerFirstGame);
      final player = _RecordingPlayer();
      List<String>? openedGalleryImages;
      int? openedGalleryIndex;

      final vm = ResourceDetailViewModel(
        repo,
        trailerFirstGame,
        deps.session,
        profiles: deps.profiles,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            comments: CommentsViewModel(
              deps.comments,
              trailerFirstGame.id,
              deps.session,
            ),
            images: deps.images,
            player: player,
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (images, index) {
              openedGalleryImages = images;
              openedGalleryIndex = index;
            },
            onDownload: (_) {},
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Stage 0 is the trailer with play indicator, label, and formatted duration.
      final stage0 = find.byKey(const ValueKey('game-showcase-stage-0'));
      expect(stage0, findsOneWidget);
      expect(
        find.descendant(
          of: stage0,
          matching: find.byIcon(Icons.play_arrow_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stage0, matching: find.text('01:35')),
        findsOneWidget,
      );

      // Tapping the trailer stage opens playback directly.
      await tester.tap(stage0);
      await tester.pumpAndSettle();
      expect(find.byType(GameTrailerPlayerScreen), findsOneWidget);
      expect(player.openedSources, ['eypa-asset:9201']);

      Navigator.of(tester.element(find.byType(GameTrailerPlayerScreen))).pop();
      await tester.pumpAndSettle();

      // Select the second screenshot thumbnail (showcase index 2 -> image index 1).
      await tester.tap(find.byKey(const ValueKey('game-showcase-thumb-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('game-showcase-stage-2')));
      await tester.pump();
      expect(openedGalleryImages, [
        'asset:assets/demo/portals.webp',
        'asset:assets/demo/avatar.webp',
      ]);
      expect(openedGalleryIndex, 1);
    },
  );
}
