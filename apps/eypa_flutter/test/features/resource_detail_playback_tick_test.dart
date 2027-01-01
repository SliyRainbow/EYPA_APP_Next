import 'dart:collection';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _CountingEpisodeList extends ListBase<Episode> {
  _CountingEpisodeList(this._inner);

  final List<Episode> _inner;
  final Map<int, int> indexReads = <int, int>{};

  int get tailIndexReads => indexReads[_inner.length - 1] ?? 0;

  void resetCounts() => indexReads.clear();

  @override
  int get length => _inner.length;

  @override
  set length(int newLength) {
    throw UnsupportedError('Read-only episode list');
  }

  @override
  Episode operator [](int index) {
    indexReads[index] = (indexReads[index] ?? 0) + 1;
    return _inner[index];
  }

  @override
  void operator []=(int index, Episode value) {
    throw UnsupportedError('Read-only episode list');
  }
}

class _SpyMediaSessionService implements MediaSessionService {
  final List<MediaSessionMetadata> metadataUpdates = <MediaSessionMetadata>[];
  final List<MediaSessionPlaybackState> playbackStateUpdates =
      <MediaSessionPlaybackState>[];
  Object? owner;

  void clear() {
    metadataUpdates.clear();
    playbackStateUpdates.clear();
  }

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

class _SpyCommentsViewModel extends CommentsViewModel {
  _SpyCommentsViewModel(super.repository, super.postId, super.session);

  int setArticleAuthorIdCalls = 0;

  @override
  void setArticleAuthorId(int value, {bool notify = true}) {
    setArticleAuthorIdCalls++;
    super.setArticleAuthorId(value, notify: notify);
  }
}

class _SpyVideoDetailViewModel extends ResourceDetailViewModel {
  _SpyVideoDetailViewModel(
    super.repository,
    super.resource,
    super.session, {
    required super.profiles,
  });

  final List<Duration> danmakuPositions = <Duration>[];

  @override
  void updateDanmakuPosition(Duration position) {
    danmakuPositions.add(position);
    super.updateDanmakuPosition(position);
  }
}

class _TickablePlaybackAdapter extends PlaybackAdapter {
  _TickablePlaybackAdapter({
    this.initialized = false,
    this.playing = false,
    this.duration = Duration.zero,
  });

  @override
  bool initialized;
  @override
  bool playing;
  @override
  bool buffering = false;
  @override
  Duration position = Duration.zero;
  @override
  Duration duration;
  String? _currentSource;
  bool disposed = false;

  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get currentSource => _currentSource;
  @override
  String? get error => null;

  void emitTick({
    Duration? position,
    Duration? duration,
    bool? playing,
    bool? buffering,
    bool? initialized,
  }) {
    if (position != null) this.position = position;
    if (duration != null) this.duration = duration;
    if (playing != null) this.playing = playing;
    if (buffering != null) this.buffering = buffering;
    if (initialized != null) this.initialized = initialized;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {
    _currentSource = source;
    initialized = true;
    playing = true;
    position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    this.position = position;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    playing = false;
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

class _FixedDetailResourceRepository extends DemoResourceRepository {
  _FixedDetailResourceRepository(this.detailResource);

  final Resource detailResource;

  @override
  Future<Resource> detail(int id) async {
    if (id == detailResource.id) return detailResource;
    return super.detail(id);
  }
}

void main() {
  testWidgets(
    'music playback ticks push state without metadata sync or queue signature rebuilds, while duration and track changes still sync metadata',
    (tester) async {
      final episodes = _CountingEpisodeList(
        List<Episode>.generate(
          20,
          (i) => Episode(
            '曲目 ${i + 1}',
            'https://cdn.example/music-${i + 1}.mp3',
            id: 1001 + i,
            artist: '星野青空',
            durationMs: 180000,
          ),
        ),
      );
      final musicResource = Resource(
        id: 501,
        title: '暮光原声全集',
        cover: '',
        author: '星野青空',
        authorId: 42,
        avatar: '',
        kind: ResourceKind.music,
        episodes: episodes,
        music: const MusicInfo(albumTitle: '暮光集', albumArtist: '星野青空'),
      );
      final repo = _FixedDetailResourceRepository(musicResource);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      final model = ResourceDetailViewModel(
        repo,
        musicResource,
        deps.session,
        profiles: deps.profiles,
      );
      final comments = _SpyCommentsViewModel(
        deps.comments,
        musicResource.id,
        deps.session,
      );
      final player = _TickablePlaybackAdapter(
        initialized: true,
        playing: true,
        duration: Duration.zero,
      );
      final mediaSession = _SpyMediaSessionService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: model,
            sharing: deps.sharing,
            comments: comments,
            images: deps.images,
            player: player,
            mediaSession: mediaSession,
            settings: deps.settings,
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (_, _) {},
            onDownload: (_) {},
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(mediaSession.owner, isNotNull);
      expect(mediaSession.metadataUpdates, isNotEmpty);
      expect(mediaSession.metadataUpdates.last.assetId, '501:1001');
      expect(mediaSession.metadataUpdates.last.durationMs, 180000);
      expect(episodes.tailIndexReads, greaterThan(0));

      // Reset all spies before simulating high-frequency playback ticks.
      mediaSession.clear();
      comments.setArticleAuthorIdCalls = 0;
      episodes.resetCounts();

      for (var i = 1; i <= 10; i++) {
        player.emitTick(position: Duration(milliseconds: i * 100));
      }
      // Seek jump (>1500ms), buffering change, and pause must still push state.
      player.emitTick(position: const Duration(seconds: 12));
      player.emitTick(buffering: true);
      player.emitTick(buffering: false, playing: false);

      expect(mediaSession.metadataUpdates, isEmpty);
      expect(comments.setArticleAuthorIdCalls, 0);
      expect(episodes.tailIndexReads, 0);
      expect(mediaSession.playbackStateUpdates.length, greaterThanOrEqualTo(3));
      expect(mediaSession.playbackStateUpdates.last.playing, isFalse);
      expect(mediaSession.playbackStateUpdates.last.positionMs, 12000);
      expect(mediaSession.playbackStateUpdates.last.durationMs, 180000);

      // Asynchronous duration discovery (Duration.zero -> positive duration)
      // must sync metadata while still reusing the cached _queueSignature.
      mediaSession.clear();
      player.emitTick(duration: const Duration(seconds: 245));

      expect(mediaSession.metadataUpdates, hasLength(1));
      expect(mediaSession.metadataUpdates.single.durationMs, 245000);
      expect(mediaSession.playbackStateUpdates.last.durationMs, 245000);
      expect(episodes.tailIndexReads, 0);

      // Switching episodes within the same resource must update metadata
      // without rebuilding _queueSignature for the identical episode list.
      mediaSession.clear();
      model.selectEpisode(1);

      expect(mediaSession.metadataUpdates, hasLength(1));
      expect(mediaSession.metadataUpdates.single.assetId, '501:1002');
      expect(mediaSession.metadataUpdates.single.title, '曲目 2');
      expect(episodes.tailIndexReads, 0);
    },
  );

  testWidgets(
    'video playback ticks update danmaku position and playback state without re-syncing metadata',
    (tester) async {
      final videoResource = Resource(
        id: 601,
        title: '测试视频',
        cover: '',
        author: '星野青空',
        authorId: 77,
        avatar: '',
        kind: ResourceKind.video,
        episodes: [
          Episode(
            '第一集',
            'https://cdn.example/video-1.mp4',
            id: 2001,
            durationMs: 300000,
          ),
        ],
      );
      final repo = _FixedDetailResourceRepository(videoResource);
      final deps = testDependencies(resources: repo);
      addTearDown(deps.dispose);

      final model = _SpyVideoDetailViewModel(
        repo,
        videoResource,
        deps.session,
        profiles: deps.profiles,
      );
      final comments = _SpyCommentsViewModel(
        deps.comments,
        videoResource.id,
        deps.session,
      );
      final player = _TickablePlaybackAdapter(
        initialized: true,
        playing: true,
        duration: const Duration(minutes: 5),
      );
      final mediaSession = _SpyMediaSessionService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: model,
            sharing: deps.sharing,
            comments: comments,
            images: deps.images,
            player: player,
            mediaSession: mediaSession,
            settings: deps.settings,
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (_, _) {},
            onDownload: (_) {},
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      mediaSession.clear();
      model.danmakuPositions.clear();
      comments.setArticleAuthorIdCalls = 0;

      player.emitTick(position: const Duration(seconds: 5));
      player.emitTick(position: const Duration(seconds: 8));

      expect(model.danmakuPositions, [
        const Duration(seconds: 5),
        const Duration(seconds: 8),
      ]);
      expect(mediaSession.metadataUpdates, isEmpty);
      expect(comments.setArticleAuthorIdCalls, 0);
      expect(mediaSession.playbackStateUpdates, isNotEmpty);
      expect(mediaSession.playbackStateUpdates.last.positionMs, 8000);
    },
  );
}
