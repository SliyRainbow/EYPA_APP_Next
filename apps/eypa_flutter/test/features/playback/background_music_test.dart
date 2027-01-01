import 'dart:async';

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/playback/background_music.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingMediaSessionService implements MediaSessionService {
  Object? owner;
  int attachCalls = 0;
  int detachCalls = 0;
  final List<MediaSessionMetadata> metadataUpdates = [];
  final List<MediaSessionPlaybackState> playbackStateUpdates = [];

  @override
  void attachOwner(Object owner, MediaSessionCommandHandler handler) {
    attachCalls++;
    this.owner = owner;
  }

  @override
  void detachOwner(Object owner) {
    detachCalls++;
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

class _FakePlaybackAdapter extends PlaybackAdapter {
  _FakePlaybackAdapter({this._currentSource, this.onOpen});

  final Future<void> Function(String source)? onOpen;
  bool _initialized = true;
  bool _playing = true;
  bool _looping = false;
  Duration _position = const Duration(seconds: 30);
  final Duration _duration = const Duration(seconds: 180);
  String? _currentSource;
  String? _error;
  bool disposed = false;
  int playCalls = 0;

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

  void emitPosition(Duration next, {bool? playing}) {
    _position = next;
    if (playing != null) _playing = playing;
    notifyListeners();
  }

  void emitError(String? message) {
    _error = message;
    if (message != null) _playing = false;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {
    if (onOpen != null) {
      await onOpen!(source);
    }
    _error = null;
    _currentSource = source;
    _initialized = true;
    _playing = false;
    _position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    playCalls++;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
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
  Future<void> setLooping(bool loop) async {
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

Resource _sampleAlbum({int id = 501}) => Resource(
  id: id,
  title: '暮光合集',
  cover: 'asset:assets/demo/avatar.webp',
  author: '星野青空',
  authorId: 12,
  avatar: 'asset:assets/demo/avatar.webp',
  kind: ResourceKind.music,
  episodes: [
    Episode(
      '第一首',
      'https://cdn.example/track-1.mp3',
      id: 1,
      artist: '星野青空',
      durationMs: 180000,
    ),
    Episode(
      '第二首',
      'https://cdn.example/track-2.mp3',
      id: 2,
      artist: '林深',
      durationMs: 210000,
    ),
    Episode(
      '第三首',
      'https://cdn.example/track-3.mp3',
      id: 3,
      artist: '白露',
      durationMs: 240000,
    ),
  ],
  music: const MusicInfo(albumTitle: '暮光', albumArtist: '星野青空'),
);

void _expectResetState(BackgroundMusic music) {
  expect(music.active, isFalse);
  expect(music.resource, isNull);
  expect(music.title, isEmpty);
  expect(music.artist, isEmpty);
  expect(music.album, isEmpty);
  expect(music.cover, isEmpty);
  expect(music.trackIndex, 0);
  expect(music.repeatMode, MusicRepeatMode.off);
  expect(music.autoPlayNext, isFalse);
  expect(music.shuffleEnabled, isFalse);
  expect(music.shuffleOrder, isEmpty);
  expect(music.shuffleCursor, 0);
  expect(music.playing, isFalse);
  expect(music.hasPrevious, isFalse);
  expect(music.hasNext, isFalse);
  expect(music.error, isNull);
  expect(music.playbackListenable, isNull);
  expect(music.position, Duration.zero);
  expect(music.duration, Duration.zero);
  expect(music.progress, 0);
}

void main() {
  group('BackgroundMusic teardown (stop and takePlayerFor)', () {
    test(
      'stop resets all state, detaches media session, removes listener, disposes player, and notifies listeners',
      () async {
        final session = _RecordingMediaSessionService();
        final music = BackgroundMusic(session);
        addTearDown(music.dispose);

        var notifications = 0;
        music.addListener(() => notifications++);

        // Calling stop when inactive is a no-op.
        music.stop();
        await pumpEventQueue();
        expect(session.detachCalls, 0);
        expect(notifications, 0);

        final album = _sampleAlbum();
        final player = _FakePlaybackAdapter(
          currentSource: album.episodes[1].url,
        );

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '501:2',
              title: '第二首',
              artist: '林深',
              album: '暮光',
              durationMs: 210000,
            ),
            album.episodes,
            1,
            resource: album,
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: true,
            shuffleEnabled: true,
            shuffleOrder: const [2, 1, 0],
            shuffleCursor: 1,
          ),
          isTrue,
        );
        player.emitError('临时错误');
        await pumpEventQueue();

        expect(music.active, isTrue);
        expect(music.error, '临时错误');
        expect(music.repeatMode, MusicRepeatMode.all);
        expect(music.autoPlayNext, isTrue);
        expect(music.shuffleEnabled, isTrue);
        expect(session.owner, same(music));

        final notificationsBeforeStop = notifications;
        final detachCallsBeforeStop = session.detachCalls;

        music.stop();
        await pumpEventQueue();

        expect(player.disposed, isTrue);
        expect(session.owner, isNull);
        expect(session.detachCalls, detachCallsBeforeStop + 1);
        expect(notifications, notificationsBeforeStop + 1);
        _expectResetState(music);
      },
    );

    test(
      'takePlayerFor detaches and resets state identically to stop without disposing player',
      () async {
        final session = _RecordingMediaSessionService();
        final music = BackgroundMusic(session);
        addTearDown(music.dispose);

        var notifications = 0;
        music.addListener(() => notifications++);

        final album = _sampleAlbum();
        final player = _FakePlaybackAdapter(
          currentSource: album.episodes[1].url,
        );
        addTearDown(() {
          if (!player.disposed) player.dispose();
        });

        expect(music.takePlayerFor(album.id), isNull);

        expect(
          music.retain(
            player,
            const MediaSessionMetadata(
              assetId: '501:2',
              title: '第二首',
              artist: '林深',
              album: '暮光',
              durationMs: 210000,
            ),
            album.episodes,
            1,
            resource: album,
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: true,
            shuffleEnabled: true,
            shuffleOrder: const [2, 1, 0],
            shuffleCursor: 1,
          ),
          isTrue,
        );
        player.emitError('临时错误');
        await pumpEventQueue();

        // Mismatched resource ID does not detach or reset.
        expect(music.takePlayerFor(album.id + 1), isNull);
        expect(music.active, isTrue);
        expect(session.owner, same(music));

        final notificationsBeforeTake = notifications;
        final detachCallsBeforeTake = session.detachCalls;
        final stateUpdatesBeforeTake = session.playbackStateUpdates.length;

        final reattached = music.takePlayerFor(album.id);
        await pumpEventQueue();

        expect(reattached, isNotNull);
        expect(reattached!.player, same(player));
        expect(reattached.episode, 1);
        expect(reattached.source, album.episodes[1].url);
        expect(reattached.shuffleEnabled, isTrue);
        expect(reattached.shuffleOrder, const [2, 1, 0]);
        expect(reattached.shuffleCursor, 1);

        expect(player.disposed, isFalse);
        expect(session.owner, isNull);
        expect(session.detachCalls, detachCallsBeforeTake + 1);
        expect(notifications, notificationsBeforeTake + 1);
        _expectResetState(music);

        // Player listener must be removed: further player events do not update
        // BackgroundMusic or MediaSessionService.
        player.emitError('detached error');
        player.emitPosition(const Duration(seconds: 95), playing: true);
        await pumpEventQueue();

        expect(music.error, isNull);
        expect(session.playbackStateUpdates.length, stateUpdatesBeforeTake);
        expect(notifications, notificationsBeforeTake + 1);
      },
    );

    test(
      'both stop and takePlayerFor invalidate in-flight async track selection',
      () async {
        for (final disposeViaStop in const [true, false]) {
          final session = _RecordingMediaSessionService();
          final music = BackgroundMusic(session);
          addTearDown(music.dispose);

          final openCompleter = Completer<void>();
          final album = _sampleAlbum();
          final player = _FakePlaybackAdapter(
            currentSource: album.episodes[0].url,
            onOpen: (_) => openCompleter.future,
          );
          addTearDown(() {
            if (!player.disposed) player.dispose();
          });

          expect(
            music.retain(
              player,
              const MediaSessionMetadata(
                assetId: '501:1',
                title: '第一首',
                artist: '星野青空',
                album: '暮光',
                durationMs: 180000,
              ),
              album.episodes,
              0,
              resource: album,
            ),
            isTrue,
          );

          // Start an async track switch that suspends on player.open().
          music.next();
          await pumpEventQueue();

          if (disposeViaStop) {
            music.stop();
            expect(player.disposed, isTrue);
          } else {
            final reattached = music.takePlayerFor(album.id);
            expect(reattached, isNotNull);
            expect(player.disposed, isFalse);
          }

          // Completing the suspended open() after teardown must not call play()
          // or mutate BackgroundMusic state.
          if (!disposeViaStop) {
            openCompleter.complete();
            await pumpEventQueue();
            expect(player.playCalls, 0);
          }
          _expectResetState(music);
        }
      },
    );
  });
}
