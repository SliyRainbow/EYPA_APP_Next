// ignore_for_file: prefer_initializing_formals

import 'package:eypa/app/app_router.dart';
import 'package:eypa/app/app_shell.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _FakeMusicPlayer extends PlaybackAdapter {
  _FakeMusicPlayer({
    bool initialized = false,
    bool playing = false,
    Duration position = Duration.zero,
    Duration duration = const Duration(minutes: 3),
    String? currentSource,
    this.onOpenCallback,
  }) : _initialized = initialized,
       _playing = playing,
       _position = position,
       _duration = duration,
       _currentSource = currentSource;

  final ValueChanged<PlaybackAdapter>? onOpenCallback;
  final List<String> openedSources = [];
  bool failNextOpen = false;
  String nextOpenError = '网络中断，无法播放音频';

  bool _initialized;
  bool _playing;
  Duration _position;
  final Duration _duration;
  String? _currentSource;
  String? _error;
  bool disposed = false;

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => _position;
  @override
  Duration get duration => _duration;
  @override
  double get aspectRatio => 1;
  @override
  String? get currentSource => _currentSource;
  @override
  String? get error => _error;

  void emitPosition(Duration next) {
    _position = next;
    notifyListeners();
  }

  void emitError(String? message) {
    _error = message;
    if (message != null) _playing = false;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {
    onOpenCallback?.call(this);
    openedSources.add(source);
    if (failNextOpen) {
      failNextOpen = false;
      _error = nextOpenError;
      _playing = false;
      notifyListeners();
      return;
    }
    _error = null;
    _currentSource = source;
    _initialized = true;
    _playing = true;
    _position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    if (_error != null) return;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    if (_error != null) return;
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Widget surface() => const SizedBox.shrink();

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

class _TwoTrackMusicRepository extends DemoResourceRepository {
  _TwoTrackMusicRepository(this.musicResource);

  final Resource musicResource;

  @override
  Future<Resource> detail(int id) async {
    if (id == musicResource.id) return musicResource;
    return super.detail(id);
  }
}

Resource _sampleMusicResource({int id = 301}) => Resource(
  id: id,
  title: '暮光原声集',
  cover: 'asset:assets/demo/avatar.webp',
  author: '星野青空',
  authorId: 12,
  avatar: 'asset:assets/demo/avatar.webp',
  kind: ResourceKind.music,
  episodes: [
    Episode(
      '夜色微光',
      'https://cdn.example/track-1.mp3',
      id: 101,
      artist: '星野青空',
      durationMs: 180000,
    ),
    Episode(
      '黎明回声',
      'https://cdn.example/track-2.mp3',
      id: 102,
      artist: '林深',
      durationMs: 210000,
    ),
  ],
  music: const MusicInfo(albumTitle: '暮光集', albumArtist: '星野青空'),
);

void main() {
  group('BackgroundMusic handoff, reattach, previous/next & error retry', () {
    test(
      'retain stores Resource, takePlayerFor detaches without disposing, and previous/next navigate tracks',
      () async {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final music = deps.backgroundMusic;
        final resource = _sampleMusicResource();
        final player = _FakeMusicPlayer(
          initialized: true,
          playing: true,
          position: const Duration(seconds: 42),
          currentSource: resource.episodes[0].url,
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
        });

        final retained = music.retain(
          player,
          const MediaSessionMetadata(
            assetId: '301:101',
            title: '夜色微光',
            artist: '星野青空',
            album: '暮光集',
            durationMs: 180000,
          ),
          resource.episodes,
          0,
          resource: resource,
        );
        expect(retained, isTrue);
        expect(music.active, isTrue);
        expect(music.resource, same(resource));
        expect(music.hasPrevious, isFalse);
        expect(music.hasNext, isTrue);
        expect(music.progress, closeTo(42 / 180, 0.01));

        music.next();
        await pumpEventQueue();
        expect(music.trackIndex, 1);
        expect(music.title, '黎明回声');
        expect(music.hasPrevious, isTrue);
        expect(music.hasNext, isFalse);

        music.previous();
        await pumpEventQueue();
        expect(music.trackIndex, 0);
        expect(music.title, '夜色微光');
        expect(music.hasPrevious, isFalse);
        expect(music.hasNext, isTrue);

        // Non-matching ID returns null and keeps background music active.
        expect(music.takePlayerFor(999), isNull);
        expect(music.active, isTrue);

        // Matching ID detaches ownership without disposing the player.
        final reattached = music.takePlayerFor(resource.id);
        expect(reattached, isNotNull);
        expect(reattached!.player, same(player));
        expect(reattached.episode, 0);
        expect(reattached.source, resource.episodes[0].url);
        expect(player.disposed, isFalse);
        expect(music.active, isFalse);
        expect(music.resource, isNull);
      },
    );

    test(
      'background playback error is retained for inline retry instead of silently calling stop()',
      () async {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final music = deps.backgroundMusic;
        final resource = _sampleMusicResource();
        final player = _FakeMusicPlayer(
          initialized: true,
          playing: true,
          currentSource: resource.episodes[0].url,
        );

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '301:101',
              title: '夜色微光',
              artist: '星野青空',
            ),
            resource.episodes,
            0,
            resource: resource,
          ),
          isTrue,
        );

        player.emitError('网络连接中断，请重试');
        await pumpEventQueue();

        expect(music.active, isTrue);
        expect(player.disposed, isFalse);
        expect(music.error, '网络连接中断，请重试');

        await music.retry();
        await pumpEventQueue();

        expect(music.active, isTrue);
        expect(music.error, isNull);
        expect(player.playing, isTrue);
        expect(player.openedSources, [resource.episodes[0].url]);
      },
    );

    test(
      'opening a different player preserves single-player guarantee and disposes prior player',
      () {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final music = deps.backgroundMusic;
        final resource = _sampleMusicResource();
        final first = _FakeMusicPlayer(
          initialized: true,
          playing: true,
          currentSource: resource.episodes[0].url,
        );
        final second = _FakeMusicPlayer();
        addTearDown(second.dispose);

        expect(
          music.retain(
            first,
            const MediaSessionMetadata(
              assetId: '301:101',
              title: '夜色微光',
              artist: '星野青空',
            ),
            resource.episodes,
            0,
            resource: resource,
          ),
          isTrue,
        );

        music.opening(first);
        expect(music.active, isTrue);
        expect(first.disposed, isFalse);

        music.opening(second);
        expect(music.active, isFalse);
        expect(first.disposed, isTrue);
      },
    );
  });

  group('AppShell mini-player & AppRouter reattachment', () {
    testWidgets(
      'reopening the same music resource via mini-player or feed reattaches active player without calling open() again',
      (tester) async {
        final resource = _sampleMusicResource();
        final createdPlayers = <_FakeMusicPlayer>[];
        late final AppRouter router;
        final deps = testDependencies(
          resources: _TwoTrackMusicRepository(resource),
          playerFactory: () {
            late final _FakeMusicPlayer created;
            created = _FakeMusicPlayer(
              onOpenCallback: (p) =>
                  router.dependencies.backgroundMusic.opening(p),
            );
            createdPlayers.add(created);
            return created;
          },
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => router.resource(context, resource),
                      child: const Text('打开音乐'),
                    ),
                    TextButton(
                      onPressed: () => router.resource(
                        context,
                        DemoResourceRepository.resources[0],
                      ),
                      child: const Text('打开其他作品'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // 1. Open music detail and advance to track 2 at 01:15.
        await tester.tap(find.text('打开音乐'));
        await tester.pumpAndSettle();
        expect(find.byType(MusicPlayerPanel), findsOneWidget);
        expect(createdPlayers, hasLength(1));
        final firstPlayer = createdPlayers.single;
        expect(firstPlayer.openedSources, [resource.episodes[0].url]);

        await tester.tap(find.byTooltip('下一首'));
        await tester.pumpAndSettle();
        expect(firstPlayer.openedSources, [
          resource.episodes[0].url,
          resource.episodes[1].url,
        ]);
        firstPlayer.emitPosition(const Duration(seconds: 75));
        await tester.pump();

        // 2. Pop back -> BackgroundMusic retains player, resource, and track index 1.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(firstPlayer.disposed, isFalse);
        expect(deps.backgroundMusic.active, isTrue);
        expect(deps.backgroundMusic.resource?.id, resource.id);
        expect(deps.backgroundMusic.trackIndex, 1);

        // 3. Reopen the same music resource -> reattaches player without calling open().
        await tester.tap(find.text('打开音乐'));
        await tester.pumpAndSettle();
        expect(find.byType(ResourceDetailScreen), findsOneWidget);
        expect(createdPlayers, hasLength(1));
        expect(firstPlayer.openedSources, hasLength(2));
        expect(firstPlayer.position, const Duration(seconds: 75));
        expect(firstPlayer.playing, isTrue);

        // 4. Pop back again and open a different resource -> stops prior player.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(deps.backgroundMusic.active, isTrue);

        await tester.tap(find.text('打开其他作品'));
        await tester.pumpAndSettle();
        expect(firstPlayer.disposed, isTrue);
        expect(deps.backgroundMusic.active, isFalse);
      },
    );

    testWidgets(
      'AppShell mini-player renders artwork, progress bar, previous/next controls with 48x48 targets, reopens detail on tap, and shows inline error banner',
      (tester) async {
        final resource = _sampleMusicResource();
        final player = _FakeMusicPlayer(
          initialized: true,
          playing: true,
          position: const Duration(seconds: 90),
          duration: const Duration(seconds: 180),
          currentSource: resource.episodes[1].url,
        );
        final deps = testDependencies(
          resources: _TwoTrackMusicRepository(resource),
          playerFactory: () => _FakeMusicPlayer(),
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        // Retain at track index 1 so hasPrevious is true.
        expect(
          deps.backgroundMusic.retain(
            player,
            const MediaSessionMetadata(
              assetId: '301:102',
              title: '黎明回声',
              artist: '林深',
              album: '暮光集',
              durationMs: 180000,
            ),
            resource.episodes,
            1,
            resource: resource,
          ),
          isTrue,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AppShell(dependencies: deps),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('mini-player-progress')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('mini-player-bar')),
            matching: find.byType(MediaImage),
          ),
          findsOneWidget,
        );
        expect(find.text('黎明回声'), findsOneWidget);
        expect(find.text('林深 · 暮光集'), findsOneWidget);
        expect(find.byTooltip('上一首'), findsOneWidget);
        expect(find.byTooltip('暂停音乐'), findsOneWidget);
        expect(find.byTooltip('停止播放'), findsOneWidget);

        // Verify 48x48 minimum touch targets on controls.
        for (final tooltip in const ['上一首', '暂停音乐', '停止播放']) {
          final size = tester.getSize(find.byTooltip(tooltip));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }

        // Trigger background error -> switches to inline error banner with retry & close.
        player.emitError('音频流加载失败');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('mini-player-error-banner')),
          findsOneWidget,
        );
        expect(find.text('音频流加载失败'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);
        expect(find.byTooltip('停止播放'), findsOneWidget);

        // Tap retry -> recovers back to normal mini-player bar.
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
        expect(deps.backgroundMusic.error, isNull);

        // Tap track area -> opens ResourceDetailScreen and reattaches player.
        final openCountBefore = player.openedSources.length;
        await tester.tap(find.byKey(const ValueKey('mini-player-track-area')));
        await tester.pumpAndSettle();
        expect(find.byType(ResourceDetailScreen), findsOneWidget);
        expect(find.byType(MusicPlayerPanel), findsOneWidget);
        expect(player.openedSources.length, openCountBefore);
      },
    );

    test(
      'BackgroundMusic.retain and takePlayerFor preserve active shuffle order and cursor across handoff',
      () async {
        final deps = testDependencies();
        addTearDown(deps.dispose);
        final music = deps.backgroundMusic;
        final resource = Resource(
          id: 302,
          title: '星海三部曲',
          cover: 'asset:assets/demo/avatar.webp',
          author: '星野青空',
          authorId: 12,
          avatar: 'asset:assets/demo/avatar.webp',
          kind: ResourceKind.music,
          episodes: [
            Episode('第一首', 'https://cdn.example/s-1.mp3', id: 201),
            Episode('第二首', 'https://cdn.example/s-2.mp3', id: 202),
            Episode('第三首', 'https://cdn.example/s-3.mp3', id: 203),
          ],
          music: const MusicInfo(albumTitle: '星海', albumArtist: '星野青空'),
        );
        final player = _FakeMusicPlayer(
          initialized: true,
          playing: true,
          currentSource: resource.episodes[2].url,
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
        });

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '302:203',
              title: '第三首',
              artist: '星野青空',
            ),
            resource.episodes,
            2,
            resource: resource,
            shuffleEnabled: true,
            shuffleOrder: const [0, 2, 1],
            shuffleCursor: 1,
          ),
          isTrue,
        );
        expect(music.shuffleEnabled, isTrue);
        expect(music.shuffleOrder, const [0, 2, 1]);
        expect(music.shuffleCursor, 1);

        // Advance in background along preserved shuffled order: 2 -> 1.
        music.next();
        await pumpEventQueue();
        expect(music.trackIndex, 1);
        expect(music.shuffleCursor, 2);

        // Reattach returns preserved order and updated cursor.
        final reattached = music.takePlayerFor(resource.id);
        expect(reattached, isNotNull);
        expect(reattached!.episode, 1);
        expect(reattached.shuffleEnabled, isTrue);
        expect(reattached.shuffleOrder, const [0, 2, 1]);
        expect(reattached.shuffleCursor, 2);
      },
    );

    testWidgets(
      'foreground <-> background handoff preserves shuffled playback order and previous/next history',
      (tester) async {
        final resource = Resource(
          id: 303,
          title: '四重奏',
          cover: 'asset:assets/demo/avatar.webp',
          author: '星野青空',
          authorId: 12,
          avatar: 'asset:assets/demo/avatar.webp',
          kind: ResourceKind.music,
          episodes: [
            Episode('曲目一', 'https://cdn.example/q-1.mp3', id: 301),
            Episode('曲目二', 'https://cdn.example/q-2.mp3', id: 302),
            Episode('曲目三', 'https://cdn.example/q-3.mp3', id: 303),
            Episode('曲目四', 'https://cdn.example/q-4.mp3', id: 304),
          ],
          music: const MusicInfo(albumTitle: '四重奏', albumArtist: '星野青空'),
        );
        final createdPlayers = <_FakeMusicPlayer>[];
        late final AppRouter router;
        final deps = testDependencies(
          resources: _TwoTrackMusicRepository(resource),
          playerFactory: () {
            late final _FakeMusicPlayer created;
            created = _FakeMusicPlayer(
              onOpenCallback: (p) =>
                  router.dependencies.backgroundMusic.opening(p),
            );
            createdPlayers.add(created);
            return created;
          },
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => router.resource(context, resource),
                  child: const Text('打开四重奏'),
                ),
              ),
            ),
          ),
        );

        // 1. Open music detail and enable shuffle.
        await tester.tap(find.text('打开四重奏'));
        await tester.pumpAndSettle();
        final player = createdPlayers.single;
        expect(player.openedSources, [resource.episodes[0].url]);

        await tester.tap(
          find.byKey(const ValueKey('music-shuffle-mode-button')),
        );
        await tester.pump();
        expect(deps.settings.musicShuffleEnabled, isTrue);

        // 2. Pop to background -> BackgroundMusic retains shuffled order with track 0 pinned at index 0.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(deps.backgroundMusic.active, isTrue);
        expect(deps.backgroundMusic.shuffleEnabled, isTrue);
        final handedOffOrder = List<int>.of(deps.backgroundMusic.shuffleOrder);
        expect(handedOffOrder, hasLength(4));
        expect(handedOffOrder.first, 0);
        expect(deps.backgroundMusic.shuffleCursor, 0);

        // 3. Advance once in background -> moves to handedOffOrder[1].
        deps.backgroundMusic.next();
        await tester.pumpAndSettle();
        expect(deps.backgroundMusic.trackIndex, handedOffOrder[1]);
        expect(deps.backgroundMusic.shuffleCursor, 1);

        // 4. Reopen ResourceDetailScreen -> reattaches without re-opening, and next/previous follow handedOffOrder.
        final openCountBeforeReopen = player.openedSources.length;
        await tester.tap(find.text('打开四重奏'));
        await tester.pumpAndSettle();
        expect(player.openedSources.length, openCountBeforeReopen);

        // Next in foreground moves to handedOffOrder[2].
        await tester.tap(find.byTooltip('下一首'));
        await tester.pumpAndSettle();
        expect(player.currentSource, resource.episodes[handedOffOrder[2]].url);

        // Previous twice returns to handedOffOrder[1] then handedOffOrder[0].
        await tester.tap(find.byTooltip('上一首'));
        await tester.pumpAndSettle();
        expect(player.currentSource, resource.episodes[handedOffOrder[1]].url);
        await tester.tap(find.byTooltip('上一首'));
        await tester.pumpAndSettle();
        expect(player.currentSource, resource.episodes[handedOffOrder[0]].url);
      },
    );
  });
}
