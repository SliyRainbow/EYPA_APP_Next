// ignore_for_file: prefer_initializing_formals

import 'package:eypa/app/app_router.dart';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/playback/background_music.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _RecordingMediaSessionService implements MediaSessionService {
  final List<MediaSessionMetadata> metadataUpdates = [];
  final List<MediaSessionPlaybackState> playbackStateUpdates = [];
  Object? owner;

  @override
  void attachOwner(Object owner, MediaSessionCommandHandler handler) {
    this.owner = owner;
  }

  @override
  void detachOwner(Object owner) {
    if (identical(this.owner, owner)) {
      this.owner = null;
    }
  }

  @override
  Future<void> updateMetadata(
    Object owner,
    MediaSessionMetadata metadata,
  ) async {
    metadataUpdates.add(metadata);
  }

  @override
  Future<void> updatePlaybackState(
    Object owner,
    MediaSessionPlaybackState state,
  ) async {
    playbackStateUpdates.add(state);
  }
}

class _FakeAutoplayMusicPlayer extends PlaybackAdapter {
  _FakeAutoplayMusicPlayer({
    bool initialized = false,
    bool playing = false,
    bool looping = false,
    Duration position = Duration.zero,
    Duration duration = const Duration(minutes: 3),
    String? currentSource,
    this.autoPlayOnOpen = false,
    this.onOpenCallback,
  }) : _initialized = initialized,
       _playing = playing,
       _looping = looping,
       _position = position,
       _duration = duration,
       _currentSource = currentSource;

  final bool autoPlayOnOpen;
  final ValueChanged<PlaybackAdapter>? onOpenCallback;
  final List<String> openedSources = [];
  final List<bool> loopingCalls = [];
  final List<Duration> seeks = [];
  int playCalls = 0;

  bool _initialized;
  bool _playing;
  bool _looping;
  Duration _position;
  Duration _duration;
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
  bool get looping => _looping;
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

  void emitPosition(Duration next, {bool? playing, Duration? duration}) {
    _position = next;
    if (playing != null) _playing = playing;
    if (duration != null) _duration = duration;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {
    onOpenCallback?.call(this);
    openedSources.add(source);
    _error = null;
    _currentSource = source;
    _initialized = true;
    _playing = autoPlayOnOpen;
    _position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    if (_error != null) return;
    playCalls++;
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
    seeks.add(position);
    _position = position;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> setLooping(bool loop) async {
    loopingCalls.add(loop);
    _looping = loop;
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

class _CustomMusicRepository extends DemoResourceRepository {
  _CustomMusicRepository(this.musicResource);

  final Resource musicResource;

  @override
  Future<Resource> detail(int id) async {
    if (id == musicResource.id) return musicResource;
    return super.detail(id);
  }
}

Resource _threeTrackAlbum({int id = 401}) => Resource(
  id: id,
  title: '星海协奏曲',
  cover: 'asset:assets/demo/avatar.webp',
  author: '星野青空',
  authorId: 12,
  avatar: 'asset:assets/demo/avatar.webp',
  kind: ResourceKind.music,
  episodes: [
    Episode(
      '序曲·微风',
      'https://cdn.example/album-1.mp3',
      id: 201,
      artist: '星野青空',
      durationMs: 180000,
    ),
    Episode(
      '第二章·潮汐',
      'https://cdn.example/album-2.mp3',
      id: 202,
      artist: '林深',
      durationMs: 200000,
    ),
    Episode(
      '终章·晨曦',
      'https://cdn.example/album-3.mp3',
      id: 203,
      artist: '白露',
      durationMs: 220000,
    ),
  ],
  music: const MusicInfo(albumTitle: '星海集', albumArtist: '星野青空'),
);

void main() {
  group('AppSettings MusicRepeatMode persistence', () {
    test('persists and restores off, all, and one repeat modes', () async {
      final store = MemoryPreferencesStore();
      final settings = AppSettings(store: store);
      addTearDown(settings.dispose);

      expect(settings.musicRepeatMode, MusicRepeatMode.off);

      for (final mode in const [
        MusicRepeatMode.all,
        MusicRepeatMode.one,
        MusicRepeatMode.off,
      ]) {
        settings.setMusicRepeatMode(mode);
        await pumpEventQueue();

        final restored = AppSettings(store: store);
        await restored.restore();
        expect(restored.musicRepeatMode, mode);
        restored.dispose();
      }
    });

    test('ignores invalid stored musicRepeatMode values gracefully', () async {
      final store = MemoryPreferencesStore();
      await store.write('{"musicRepeatMode":"shuffle"}');

      final settings = AppSettings(store: store);
      addTearDown(settings.dispose);
      await settings.restore();
      expect(settings.musicRepeatMode, MusicRepeatMode.off);
    });
  });

  group('MusicPlayerPanel repeat controls and foreground autoplay', () {
    testWidgets(
      'repeat cycle button cycles off -> all -> one -> off, updates AppSettings, and toggles player.setLooping',
      (tester) async {
        final store = MemoryPreferencesStore();
        final settings = AppSettings(store: store);
        final deps = testDependencies();
        final player = _FakeAutoplayMusicPlayer(
          initialized: true,
          playing: true,
          currentSource: 'https://cdn.example/album-1.mp3',
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          player.dispose();
          settings.dispose();
          deps.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListenableBuilder(
                listenable: settings,
                builder: (context, _) => MusicPlayerPanel(
                  player: player,
                  source: 'https://cdn.example/album-1.mp3',
                  cover: 'asset:assets/demo/avatar.webp',
                  trackTitle: '序曲·微风',
                  artistLabel: '星野青空',
                  images: deps.images,
                  repeatMode: settings.musicRepeatMode,
                  autoPlayNext: settings.autoPlayNextEpisode,
                  onRepeatModeChanged: settings.setMusicRepeatMode,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final repeatButton = find.byKey(
          const ValueKey('music-repeat-mode-button'),
        );
        expect(repeatButton, findsOneWidget);
        expect(find.byTooltip('不循环'), findsOneWidget);
        expect(player.looping, isFalse);

        // off -> all
        await tester.tap(repeatButton);
        await tester.pump();
        expect(settings.musicRepeatMode, MusicRepeatMode.all);
        expect(find.byTooltip('列表循环'), findsOneWidget);
        expect(player.looping, isFalse);

        // all -> one
        await tester.tap(repeatButton);
        await tester.pump();
        expect(settings.musicRepeatMode, MusicRepeatMode.one);
        expect(find.byTooltip('单曲循环'), findsOneWidget);
        expect(player.looping, isTrue);

        // one -> off
        await tester.tap(repeatButton);
        await tester.pump();
        expect(settings.musicRepeatMode, MusicRepeatMode.off);
        expect(find.byTooltip('不循环'), findsOneWidget);
        expect(player.looping, isFalse);
      },
    );

    testWidgets(
      'foreground end-of-track honors repeatMode (off/all/one), autoPlayNextEpisode, and guards duplicate triggers',
      (tester) async {
        final album = _threeTrackAlbum();
        final deps = testDependencies();
        final player = _FakeAutoplayMusicPlayer(
          initialized: true,
          playing: true,
          duration: const Duration(seconds: 180),
          currentSource: album.episodes[0].url,
        );
        final settings = AppSettings();
        final activeIndex = ValueNotifier<int>(0);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          activeIndex.dispose();
          player.dispose();
          settings.dispose();
          deps.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListenableBuilder(
                listenable: Listenable.merge([settings, activeIndex]),
                builder: (context, _) {
                  final idx = activeIndex.value;
                  final track = album.episodes[idx];
                  return MusicPlayerPanel(
                    player: player,
                    source: track.url,
                    cover: album.cover,
                    trackTitle: track.title,
                    artistLabel: track.artist,
                    images: deps.images,
                    repeatMode: settings.musicRepeatMode,
                    autoPlayNext: settings.autoPlayNextEpisode,
                    onRepeatModeChanged: settings.setMusicRepeatMode,
                    onPrevious: idx > 0
                        ? () => activeIndex.value = idx - 1
                        : null,
                    onNext: idx + 1 < album.episodes.length
                        ? () => activeIndex.value = idx + 1
                        : null,
                    onWrapToFirst: () => activeIndex.value = 0,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. repeatMode == off, autoPlayNext == false -> stays on track 0.
        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pump();
        expect(activeIndex.value, 0);

        // Reset position mid-track.
        player.emitPosition(const Duration(seconds: 30), playing: true);
        await tester.pump();

        // 2. repeatMode == off, autoPlayNext == true -> advances 0 -> 1 -> 2, stops on 2.
        settings.setAutoPlayNextEpisode(true);
        await tester.pump();

        // Emit end-of-track twice rapidly before rebuild -> duplicate guard prevents double-skip.
        player.emitPosition(
          const Duration(milliseconds: 179800),
          playing: false,
        );
        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pumpAndSettle();
        expect(activeIndex.value, 1);
        expect(player.openedSources, [album.episodes[1].url]);
        expect(player.playing, isTrue);

        // Advance from track 1 -> track 2.
        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pumpAndSettle();
        expect(activeIndex.value, 2);
        expect(player.openedSources, [
          album.episodes[1].url,
          album.episodes[2].url,
        ]);

        // On last track (index 2) with repeatMode == off -> stops and does not wrap.
        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pumpAndSettle();
        expect(activeIndex.value, 2);

        // 3. Switch to repeatMode == all on last track -> wraps to index 0.
        player.emitPosition(const Duration(seconds: 30), playing: true);
        settings.setAutoPlayNextEpisode(false);
        settings.setMusicRepeatMode(MusicRepeatMode.all);
        await tester.pump();

        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pumpAndSettle();
        expect(activeIndex.value, 0);
        expect(player.openedSources.last, album.episodes[0].url);
        expect(player.playing, isTrue);

        // In repeatMode == all with autoPlayNext == false -> still advances 0 -> 1.
        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pumpAndSettle();
        expect(activeIndex.value, 1);

        // 4. Switch to repeatMode == one -> sets looping(true) and does not advance.
        settings.setMusicRepeatMode(MusicRepeatMode.one);
        await tester.pump();
        expect(player.looping, isTrue);

        player.emitPosition(const Duration(seconds: 180), playing: false);
        await tester.pumpAndSettle();
        expect(activeIndex.value, 1);
      },
    );
  });

  group('BackgroundMusic autoplay, repeat modes & OS media session sync', () {
    test(
      'off + autoPlayNext advances tracks and stops at last track; off without autoPlayNext stops immediately',
      () async {
        final session = _RecordingMediaSessionService();
        final music = BackgroundMusic(session);
        addTearDown(music.dispose);
        final album = _threeTrackAlbum();
        final player = _FakeAutoplayMusicPlayer(
          initialized: true,
          playing: true,
          duration: const Duration(seconds: 180),
          currentSource: album.episodes[0].url,
        );

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '401:201',
              title: '序曲·微风',
              artist: '星野青空',
              album: '星海集',
              durationMs: 180000,
              canSkipPrevious: false,
              canSkipNext: true,
            ),
            album.episodes,
            0,
            resource: album,
            repeatMode: MusicRepeatMode.off,
            autoPlayNext: false,
          ),
          isTrue,
        );
        expect(music.repeatMode, MusicRepeatMode.off);
        expect(music.autoPlayNext, isFalse);

        // Track ends with autoPlayNext == false -> stays on track 0.
        player.emitPosition(const Duration(seconds: 180), playing: false);
        await pumpEventQueue();
        expect(music.trackIndex, 0);
        expect(player.openedSources, isEmpty);

        // Re-retain with autoPlayNext == true -> advances 0 -> 1 -> 2 -> stops on 2.
        final player2 = _FakeAutoplayMusicPlayer(
          initialized: true,
          playing: true,
          duration: const Duration(seconds: 180),
          currentSource: album.episodes[0].url,
        );
        expect(
          music.retain(
            player2,
            const MediaSessionMetadata(
              assetId: '401:201',
              title: '序曲·微风',
              artist: '星野青空',
              album: '星海集',
              durationMs: 180000,
              canSkipPrevious: false,
              canSkipNext: true,
            ),
            album.episodes,
            0,
            resource: album,
            repeatMode: MusicRepeatMode.off,
            autoPlayNext: true,
          ),
          isTrue,
        );

        // Emit two rapid end-of-track ticks -> duplicate guard only advances once.
        player2.emitPosition(
          const Duration(milliseconds: 179800),
          playing: false,
        );
        player2.emitPosition(const Duration(seconds: 180), playing: false);
        await pumpEventQueue();
        expect(music.trackIndex, 1);
        expect(music.title, '第二章·潮汐');
        expect(music.artist, '林深');
        expect(player2.openedSources, [album.episodes[1].url]);
        expect(player2.playing, isTrue);

        final metaTrack2 = session.metadataUpdates.last;
        expect(metaTrack2.title, '第二章·潮汐');
        expect(metaTrack2.artist, '林深');
        expect(metaTrack2.durationMs, 200000);
        expect(metaTrack2.canSkipPrevious, isTrue);
        expect(metaTrack2.canSkipNext, isTrue);

        // Track 1 ends -> advances to track 2 (last track).
        player2.emitPosition(const Duration(seconds: 180), playing: false);
        await pumpEventQueue();
        expect(music.trackIndex, 2);
        expect(music.title, '终章·晨曦');
        final metaTrack3 = session.metadataUpdates.last;
        expect(metaTrack3.title, '终章·晨曦');
        expect(metaTrack3.artist, '白露');
        expect(metaTrack3.durationMs, 220000);
        expect(metaTrack3.canSkipPrevious, isTrue);
        expect(metaTrack3.canSkipNext, isFalse);

        // Track 2 ends in off mode -> stops and does not wrap.
        player2.emitPosition(const Duration(seconds: 180), playing: false);
        await pumpEventQueue();
        expect(music.trackIndex, 2);
        expect(player2.openedSources, hasLength(2));
      },
    );

    test(
      'repeatMode.all advances and wraps to index 0 with synchronized OS media session metadata',
      () async {
        final session = _RecordingMediaSessionService();
        final music = BackgroundMusic(session);
        addTearDown(music.dispose);
        final album = _threeTrackAlbum();
        final player = _FakeAutoplayMusicPlayer(
          initialized: true,
          playing: true,
          duration: const Duration(seconds: 220),
          currentSource: album.episodes[2].url,
        );

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '401:203',
              title: '终章·晨曦',
              artist: '白露',
              album: '星海集',
              durationMs: 220000,
              canSkipPrevious: true,
              canSkipNext: false,
            ),
            album.episodes,
            2,
            resource: album,
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: false,
          ),
          isTrue,
        );

        // Last track ends in all mode -> wraps to index 0.
        player.emitPosition(const Duration(seconds: 220), playing: false);
        await pumpEventQueue();

        expect(music.trackIndex, 0);
        expect(music.title, '序曲·微风');
        expect(music.artist, '星野青空');
        expect(player.openedSources, [album.episodes[0].url]);
        expect(player.playing, isTrue);

        final wrappedMeta = session.metadataUpdates.last;
        expect(wrappedMeta.title, '序曲·微风');
        expect(wrappedMeta.artist, '星野青空');
        expect(wrappedMeta.durationMs, 180000);
        expect(wrappedMeta.canSkipPrevious, isFalse);
        expect(wrappedMeta.canSkipNext, isTrue);
      },
    );

    test(
      'repeatMode.one enables player looping and never auto-advances',
      () async {
        final session = _RecordingMediaSessionService();
        final music = BackgroundMusic(session);
        addTearDown(music.dispose);
        final album = _threeTrackAlbum();
        final player = _FakeAutoplayMusicPlayer(
          initialized: true,
          playing: true,
          duration: const Duration(seconds: 180),
          currentSource: album.episodes[0].url,
        );

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '401:201',
              title: '序曲·微风',
              artist: '星野青空',
              album: '星海集',
              durationMs: 180000,
            ),
            album.episodes,
            0,
            resource: album,
            repeatMode: MusicRepeatMode.one,
            autoPlayNext: true,
          ),
          isTrue,
        );
        expect(player.looping, isTrue);

        player.emitPosition(const Duration(seconds: 180), playing: false);
        await pumpEventQueue();
        expect(music.trackIndex, 0);
        expect(player.openedSources, isEmpty);
      },
    );

    testWidgets(
      'navigating away from ResourceDetailScreen hands repeatMode and autoPlayNextEpisode to BackgroundMusic',
      (tester) async {
        final album = _threeTrackAlbum();
        late _FakeAutoplayMusicPlayer createdPlayer;
        late final AppRouter router;
        final deps = testDependencies(
          resources: _CustomMusicRepository(album),
          playerFactory: () {
            createdPlayer = _FakeAutoplayMusicPlayer(
              autoPlayOnOpen: true,
              duration: const Duration(seconds: 180),
              onOpenCallback: (p) =>
                  router.dependencies.backgroundMusic.opening(p),
            );
            return createdPlayer;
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
                  onPressed: () => router.resource(context, album),
                  child: const Text('打开专辑'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开专辑'));
        await tester.pumpAndSettle();

        // Cycle repeat mode to `all` in foreground UI.
        await tester.tap(
          find.byKey(const ValueKey('music-repeat-mode-button')),
        );
        await tester.pump();
        expect(deps.settings.musicRepeatMode, MusicRepeatMode.all);

        // Navigate back -> BackgroundMusic retains player and repeatMode.all.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(deps.backgroundMusic.active, isTrue);
        expect(deps.backgroundMusic.repeatMode, MusicRepeatMode.all);
        expect(deps.backgroundMusic.trackIndex, 0);

        // Track 0 ends in background -> auto-advances to track 1.
        createdPlayer.emitPosition(
          const Duration(seconds: 180),
          playing: false,
        );
        await tester.pumpAndSettle();
        expect(deps.backgroundMusic.trackIndex, 1);
        expect(deps.backgroundMusic.title, '第二章·潮汐');
      },
    );
  });
}
