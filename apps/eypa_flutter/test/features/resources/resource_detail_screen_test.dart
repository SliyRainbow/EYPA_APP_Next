import 'package:eypa/app/app_settings.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/related_resource_list.dart';
import 'package:eypa/features/resources/resource_author_bar.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/ui_dependencies.dart';

class _SpyMediaSessionService implements MediaSessionService {
  int updateMetadataCalls = 0;
  int updatePlaybackStateCalls = 0;

  @override
  void attachOwner(Object owner, MediaSessionCommandHandler handler) {}

  @override
  void detachOwner(Object owner) {}

  @override
  Future<void> updateMetadata(
    Object owner,
    MediaSessionMetadata metadata,
  ) async {
    updateMetadataCalls++;
  }

  @override
  Future<void> updatePlaybackState(
    Object owner,
    MediaSessionPlaybackState state,
  ) async {
    updatePlaybackStateCalls++;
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

class _StubPlaybackAdapter extends PlaybackAdapter {
  bool _initialized = false;
  bool _playing = false;
  Duration _position = const Duration(seconds: 3);

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => _position;
  @override
  Duration get duration => const Duration(minutes: 5);
  @override
  Duration get bufferedPosition => const Duration(minutes: 1);
  @override
  double get aspectRatio => 16 / 9;
  @override
  double get playbackSpeed => 1.0;
  @override
  double get volume => 1.0;
  @override
  bool get looping => false;
  @override
  String? get error => null;

  @override
  Future<void> open(String source) async {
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
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    notifyListeners();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setLooping(bool loop) async {}

  @override
  Widget surface() => const SizedBox.expand(key: ValueKey('stub-surface'));
}

class _FixedResourceRepository extends DemoResourceRepository {
  _FixedResourceRepository(this.detailResource);

  final Resource detailResource;

  @override
  Future<Resource> detail(int id) async => detailResource;

  @override
  Future<List<Resource>> related(Resource resource) async => [
    Resource(
      id: detailResource.id + 1,
      title: '相关推荐作品',
      cover: '',
      author: '其他作者',
      authorId: 11,
      avatar: '',
      kind: detailResource.kind,
    ),
  ];

  @override
  Future<int> fetchEpisodeWatching(int episodeId) async => 12;

  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async => const [];
}

class _FixedProfileRepo extends DemoProfileRepository {
  @override
  Future<UserProfile> get(int id) async =>
      const UserProfile(10, '测试作者', '', '简介', '', followers: 99, posts: 5);
}

void main() {
  testWidgets(
    'video screen: setDanmakuSettings and recordRecentSearch do not rebuild outer screen widgets while PlayerPanel.danmakuSettings updates',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final settings = AppSettings();
      addTearDown(settings.dispose);

      final videoResource = Resource(
        id: 401,
        title: '视频设置隔离测试',
        cover: '',
        author: '测试作者',
        authorId: 10,
        avatar: '',
        kind: ResourceKind.video,
        views: 100,
        date: '2026-12-30',
        body: '<p>测试视频简介</p>',
        episodes: [
          Episode('第 1 集', 'https://media.example/video-ep1.mp4', id: 601),
        ],
      );
      final repo = _FixedResourceRepository(videoResource);
      final mediaSession = _SpyMediaSessionService();
      final comments = _SpyCommentsViewModel(
        deps.comments,
        videoResource.id,
        deps.session,
      );
      final player = _StubPlaybackAdapter();
      final vm = ResourceDetailViewModel(
        repo,
        videoResource,
        deps.session,
        profiles: _FixedProfileRepo(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            settings: settings,
            mediaSession: mediaSession,
            comments: comments,
            images: deps.images,
            player: player,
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

      // Expand overview so ResourceBody is mounted alongside RelatedResourceList and ResourceAuthorBar.
      await tester.tap(find.byKey(const ValueKey('resource-title')));
      await tester.pumpAndSettle();

      expect(find.byType(PlayerPanel), findsOneWidget);
      expect(find.byType(ResourceBody), findsOneWidget);
      expect(find.byType(RelatedResourceList), findsOneWidget);
      expect(find.byType(ResourceAuthorBar), findsOneWidget);

      var bodyRebuilds = 0;
      var relatedRebuilds = 0;
      var authorRebuilds = 0;
      var overviewRebuilds = 0;
      var playerPanelRebuilds = 0;

      final previousDebugHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is ResourceBody) bodyRebuilds++;
        if (w is RelatedResourceList) relatedRebuilds++;
        if (w is ResourceAuthorBar) authorRebuilds++;
        if (w is PlayerPanel) playerPanelRebuilds++;
        if (w is ListView &&
            w.key == const PageStorageKey('resource-overview')) {
          overviewRebuilds++;
        }
        previousDebugHook?.call(e, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousDebugHook;
      });

      final baselineAuthorIdCalls = comments.setArticleAuthorIdCalls;
      final baselineMetaCalls = mediaSession.updateMetadataCalls;
      final baselineStateCalls = mediaSession.updatePlaybackStateCalls;

      // 1. Danmaku settings slider tick: only PlayerPanel rebuilds; outer widgets & media session stay untouched.
      final updatedDanmaku = settings.danmakuSettings.copyWith(
        opacity: 0.45,
        fontSize: 18.0,
      );
      settings.setDanmakuSettings(updatedDanmaku);
      await tester.pump();

      expect(
        tester.widget<PlayerPanel>(find.byType(PlayerPanel)).danmakuSettings,
        updatedDanmaku,
      );
      expect(playerPanelRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(comments.setArticleAuthorIdCalls, baselineAuthorIdCalls);
      expect(mediaSession.updateMetadataCalls, baselineMetaCalls);
      expect(mediaSession.updatePlaybackStateCalls, baselineStateCalls);

      // 2. Unrelated setting (recordRecentSearch): neither outer widgets nor PlayerPanel rebuild.
      settings.recordRecentSearch('flutter');
      await tester.pump();

      expect(playerPanelRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(comments.setArticleAuthorIdCalls, baselineAuthorIdCalls);
      expect(mediaSession.updateMetadataCalls, baselineMetaCalls);
      expect(mediaSession.updatePlaybackStateCalls, baselineStateCalls);

      // 3. Auto-play next episode toggle: updates PlayerPanel without rebuilding outer screen widgets.
      settings.setAutoPlayNextEpisode(true);
      await tester.pump();

      expect(
        tester.widget<PlayerPanel>(find.byType(PlayerPanel)).autoPlayNext,
        isTrue,
      );
      expect(playerPanelRebuilds, 2);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
    },
  );

  testWidgets(
    'music screen: unrelated settings do not rebuild outer widgets or MusicPlayerPanel, while music playback settings update MusicPlayerPanel',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final settings = AppSettings();
      addTearDown(settings.dispose);

      final musicResource = Resource(
        id: 402,
        title: '音乐设置隔离测试',
        cover: '',
        author: '音乐作者',
        authorId: 10,
        avatar: '',
        kind: ResourceKind.music,
        views: 200,
        date: '2026-12-30',
        body: '<p>测试专辑简介</p>',
        episodes: [
          Episode('曲目 1', 'https://media.example/track-1.mp3', id: 701),
          Episode('曲目 2', 'https://media.example/track-2.mp3', id: 702),
        ],
      );
      final repo = _FixedResourceRepository(musicResource);
      final mediaSession = _SpyMediaSessionService();
      final comments = _SpyCommentsViewModel(
        deps.comments,
        musicResource.id,
        deps.session,
      );
      final player = _StubPlaybackAdapter();
      final vm = ResourceDetailViewModel(
        repo,
        musicResource,
        deps.session,
        profiles: _FixedProfileRepo(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            settings: settings,
            mediaSession: mediaSession,
            comments: comments,
            images: deps.images,
            player: player,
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

      await tester.tap(find.byKey(const ValueKey('resource-title')));
      await tester.pumpAndSettle();

      expect(find.byType(MusicPlayerPanel), findsOneWidget);
      expect(find.byType(ResourceBody), findsOneWidget);
      expect(find.byType(RelatedResourceList), findsOneWidget);
      expect(find.byType(ResourceAuthorBar), findsOneWidget);

      var bodyRebuilds = 0;
      var relatedRebuilds = 0;
      var authorRebuilds = 0;
      var overviewRebuilds = 0;
      var musicPanelRebuilds = 0;

      final previousDebugHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is ResourceBody) bodyRebuilds++;
        if (w is RelatedResourceList) relatedRebuilds++;
        if (w is ResourceAuthorBar) authorRebuilds++;
        if (w is MusicPlayerPanel) musicPanelRebuilds++;
        if (w is ListView &&
            w.key == const PageStorageKey('resource-overview')) {
          overviewRebuilds++;
        }
        previousDebugHook?.call(e, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousDebugHook;
      });

      final baselineAuthorIdCalls = comments.setArticleAuthorIdCalls;

      // 1. Unrelated settings: danmaku + recent search must not rebuild anything or run _syncMediaSession.
      settings.setDanmakuSettings(
        settings.danmakuSettings.copyWith(opacity: 0.5),
      );
      settings.recordRecentSearch('ost');
      await tester.pump();

      expect(musicPanelRebuilds, 0);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(comments.setArticleAuthorIdCalls, baselineAuthorIdCalls);

      // 2. Music playback settings: update MusicPlayerPanel without rebuilding outer screen widgets.
      settings.setMusicRepeatMode(MusicRepeatMode.all);
      settings.setAutoPlayNextEpisode(true);
      settings.setMusicShuffleEnabled(true);
      await tester.pump();

      final panel = tester.widget<MusicPlayerPanel>(
        find.byType(MusicPlayerPanel),
      );
      expect(panel.repeatMode, MusicRepeatMode.all);
      expect(panel.autoPlayNext, isTrue);
      expect(panel.shuffleEnabled, isTrue);
      expect(musicPanelRebuilds, greaterThanOrEqualTo(1));
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(
        comments.setArticleAuthorIdCalls,
        greaterThan(baselineAuthorIdCalls),
      );
    },
  );
}
