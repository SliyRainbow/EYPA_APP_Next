import 'dart:async';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/related_resource_list.dart';
import 'package:eypa/features/resources/resource_actions.dart';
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

class _ControlledResourceRepository extends DemoResourceRepository {
  _ControlledResourceRepository(
    this.detailResource, {
    this.relatedCompleter,
    this.lyricsCompleter,
  });

  final Resource detailResource;
  final Completer<List<Resource>>? relatedCompleter;
  final Completer<String>? lyricsCompleter;

  @override
  Future<Resource> detail(int id) async => detailResource;

  @override
  Future<List<Resource>> related(Resource resource) {
    final completer = relatedCompleter;
    if (completer != null) return completer.future;
    return Future.value([
      Resource(
        id: detailResource.id + 1,
        title: '相关推荐作品',
        cover: '',
        author: '其他作者',
        authorId: 11,
        avatar: '',
        kind: detailResource.kind,
      ),
    ]);
  }

  @override
  Future<String> fetchLyricsText(String source) {
    final completer = lyricsCompleter;
    if (completer != null) return completer.future;
    return Future.value('[00:01.00]测试歌词');
  }

  @override
  Future<LikeState> setLike(int id, bool like) async =>
      LikeState(like, detailResource.likes + (like ? 1 : 0));

  @override
  Future<bool> setFavorite(int id, bool favorite) async => favorite;

  @override
  Future<int> fetchEpisodeWatching(int episodeId) async => 12;

  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async => const [];
}

class _ControlledProfileRepo extends DemoProfileRepository {
  _ControlledProfileRepo({this.profileCompleter});

  final Completer<UserProfile>? profileCompleter;

  @override
  Future<UserProfile> get(int id) {
    final completer = profileCompleter;
    if (completer != null) return completer.future;
    return Future.value(
      const UserProfile(10, '测试作者', '', '简介', '', followers: 99, posts: 5),
    );
  }

  @override
  Future<bool> setFollowing(int userId, bool following) async => following;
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

  testWidgets(
    'video screen: toggling like/favorite and completing loadRelated/_loadAuthor rebuild only targeted slices with zero rebuilds of ResourceBody or PlayerPanel',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('tester', 'secret');
      final settings = AppSettings();
      addTearDown(settings.dispose);

      final relatedCompleter = Completer<List<Resource>>();
      final authorCompleter = Completer<UserProfile>();
      final videoResource = Resource(
        id: 403,
        title: '视频切片隔离测试',
        cover: '',
        author: '测试作者',
        authorId: 10,
        avatar: '',
        kind: ResourceKind.video,
        views: 100,
        likes: 5,
        favorites: 2,
        date: '2026-12-30',
        body: '<p>测试视频简介正文</p>',
        episodes: [
          Episode('第 1 集', 'https://media.example/video-ep1.mp4', id: 603),
        ],
      );
      final repo = _ControlledResourceRepository(
        videoResource,
        relatedCompleter: relatedCompleter,
      );
      final profiles = _ControlledProfileRepo(
        profileCompleter: authorCompleter,
      );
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
        profiles: profiles,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            settings: settings,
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Expand overview so ResourceBody is mounted before async slices resolve.
      await tester.tap(find.byKey(const ValueKey('resource-title')));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(PlayerPanel), findsOneWidget);
      expect(find.byType(ResourceBody), findsOneWidget);
      expect(find.byType(ResourceAuthorBar), findsOneWidget);

      var bodyRebuilds = 0;
      var playerPanelRebuilds = 0;
      var relatedRebuilds = 0;
      var authorRebuilds = 0;
      var actionButtonRebuilds = 0;
      var overviewRebuilds = 0;

      final previousDebugHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is ResourceBody) bodyRebuilds++;
        if (w is PlayerPanel) playerPanelRebuilds++;
        if (w is RelatedResourceList) relatedRebuilds++;
        if (w is ResourceAuthorBar) authorRebuilds++;
        if (w is ResourceActionButton) actionButtonRebuilds++;
        if (w is ListView &&
            w.key == const PageStorageKey('resource-overview')) {
          overviewRebuilds++;
        }
        previousDebugHook?.call(e, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousDebugHook;
      });

      // 1. Completing _loadAuthor rebuilds only ResourceAuthorBar.
      authorCompleter.complete(
        const UserProfile(10, '测试作者', '', '简介', '', followers: 120, posts: 8),
      );
      await tester.pump();

      expect(authorRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(playerPanelRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(actionButtonRebuilds, 0);
      expect(overviewRebuilds, 0);

      // 2. Completing loadRelated mounts RelatedResourceList without rebuilding body/player/author.
      relatedCompleter.complete([
        Resource(
          id: 404,
          title: '相关视频推荐',
          cover: '',
          author: '其他作者',
          authorId: 11,
          avatar: '',
          kind: ResourceKind.video,
        ),
      ]);
      await tester.pump();

      expect(find.byType(RelatedResourceList), findsOneWidget);
      expect(relatedRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(playerPanelRebuilds, 0);
      expect(authorRebuilds, 1);
      expect(actionButtonRebuilds, 0);
      expect(overviewRebuilds, 0);

      // 3. Toggling like rebuilds only the action toolbar, never body/player/related/author.
      await vm.toggleLike();
      await tester.pump();

      expect(vm.resource.isLiked, isTrue);
      expect(actionButtonRebuilds, greaterThan(0));
      expect(bodyRebuilds, 0);
      expect(playerPanelRebuilds, 0);
      expect(relatedRebuilds, 1);
      expect(authorRebuilds, 1);
      expect(overviewRebuilds, 0);

      // 4. Toggling favorite/collection membership rebuilds only the action toolbar.
      final actionsAfterLike = actionButtonRebuilds;
      vm.applyCollectionMembership(
        const ArticleCollectionMembership(collected: true, collectionIds: [1]),
      );
      await tester.pump();

      expect(vm.favorited, isTrue);
      expect(actionButtonRebuilds, greaterThan(actionsAfterLike));
      expect(bodyRebuilds, 0);
      expect(playerPanelRebuilds, 0);
      expect(relatedRebuilds, 1);
      expect(authorRebuilds, 1);
      expect(overviewRebuilds, 0);

      // 5. Toggling follow rebuilds only ResourceAuthorBar.
      final actionsAfterFavorite = actionButtonRebuilds;
      await vm.toggleFollow();
      await tester.pump();

      expect(vm.following, isTrue);
      expect(authorRebuilds, greaterThan(1));
      expect(actionButtonRebuilds, actionsAfterFavorite);
      expect(bodyRebuilds, 0);
      expect(playerPanelRebuilds, 0);
      expect(relatedRebuilds, 1);
      expect(overviewRebuilds, 0);
    },
  );

  testWidgets(
    'music screen: toggling like/favorite, completing loadRelated/_loadAuthor, and loading lyrics isolate rebuilds from ResourceBody and MusicPlayerPanel',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('tester', 'secret');
      final settings = AppSettings();
      addTearDown(settings.dispose);

      final relatedCompleter = Completer<List<Resource>>();
      final authorCompleter = Completer<UserProfile>();
      final lyricsCompleter = Completer<String>();
      final musicResource = Resource(
        id: 405,
        title: '音乐切片隔离测试',
        cover: '',
        author: '音乐作者',
        authorId: 10,
        avatar: '',
        kind: ResourceKind.music,
        views: 200,
        likes: 9,
        favorites: 4,
        date: '2026-12-30',
        body: '<p>测试专辑简介正文</p>',
        episodes: [
          Episode(
            '曲目 1',
            'https://media.example/track-1.mp3',
            id: 705,
            lyrics: const [
              MusicLyrics(
                id: 1,
                source: 'https://media.example/track-1.lrc',
                isDefault: true,
              ),
            ],
          ),
        ],
      );
      final repo = _ControlledResourceRepository(
        musicResource,
        relatedCompleter: relatedCompleter,
        lyricsCompleter: lyricsCompleter,
      );
      final profiles = _ControlledProfileRepo(
        profileCompleter: authorCompleter,
      );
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
        profiles: profiles,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            settings: settings,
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const ValueKey('resource-title')));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(MusicPlayerPanel), findsOneWidget);
      expect(find.byType(ResourceBody), findsOneWidget);

      var bodyRebuilds = 0;
      var musicPanelRebuilds = 0;
      var relatedRebuilds = 0;
      var authorRebuilds = 0;
      var actionButtonRebuilds = 0;

      final previousDebugHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is ResourceBody) bodyRebuilds++;
        if (w is MusicPlayerPanel) musicPanelRebuilds++;
        if (w is RelatedResourceList) relatedRebuilds++;
        if (w is ResourceAuthorBar) authorRebuilds++;
        if (w is ResourceActionButton) actionButtonRebuilds++;
        previousDebugHook?.call(e, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousDebugHook;
      });

      // 1. Author & related completions do not rebuild ResourceBody or MusicPlayerPanel.
      authorCompleter.complete(
        const UserProfile(10, '音乐作者', '', '简介', '', followers: 88, posts: 6),
      );
      relatedCompleter.complete([
        Resource(
          id: 406,
          title: '相关专辑推荐',
          cover: '',
          author: '其他作者',
          authorId: 12,
          avatar: '',
          kind: ResourceKind.music,
        ),
      ]);
      await tester.pump();

      expect(authorRebuilds, 1);
      expect(find.byType(RelatedResourceList), findsOneWidget);
      expect(relatedRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(musicPanelRebuilds, 0);

      // 2. Like & favorite do not rebuild ResourceBody or MusicPlayerPanel.
      await vm.toggleLike();
      await vm.toggleFavorite();
      await tester.pump();

      expect(vm.resource.isLiked, isTrue);
      expect(vm.favorited, isTrue);
      expect(actionButtonRebuilds, greaterThan(0));
      expect(bodyRebuilds, 0);
      expect(musicPanelRebuilds, 0);
      expect(relatedRebuilds, 1);
      expect(authorRebuilds, 1);

      // 3. Completing lyrics load rebuilds MusicPlayerPanel only.
      final actionsBeforeLyrics = actionButtonRebuilds;
      lyricsCompleter.complete('[00:01.00]第一句歌词\n[00:05.00]第二句歌词');
      await tester.pump();

      expect(musicPanelRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 1);
      expect(authorRebuilds, 1);
      expect(actionButtonRebuilds, actionsBeforeLyrics);
    },
  );

  testWidgets(
    'article screen: toggling like/favorite and completing loadRelated/_loadAuthor rebuild only targeted slices with zero rebuilds of ResourceBody',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('tester', 'secret');
      final settings = AppSettings();
      addTearDown(settings.dispose);

      final relatedCompleter = Completer<List<Resource>>();
      final authorCompleter = Completer<UserProfile>();
      final articleResource = Resource(
        id: 407,
        title: '图文切片隔离测试',
        cover: '',
        author: '图文作者',
        authorId: 10,
        avatar: '',
        kind: ResourceKind.article,
        views: 50,
        likes: 3,
        favorites: 1,
        date: '2026-12-30',
        body: '<p>测试文章正文内容</p>',
      );
      final repo = _ControlledResourceRepository(
        articleResource,
        relatedCompleter: relatedCompleter,
      );
      final profiles = _ControlledProfileRepo(
        profileCompleter: authorCompleter,
      );
      final comments = _SpyCommentsViewModel(
        deps.comments,
        articleResource.id,
        deps.session,
      );
      final player = _StubPlaybackAdapter();
      final vm = ResourceDetailViewModel(
        repo,
        articleResource,
        deps.session,
        profiles: profiles,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            settings: settings,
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(ResourceBody), findsOneWidget);
      expect(find.byType(ResourceInteractionBar), findsOneWidget);
      expect(find.byType(ResourceAuthorBar), findsOneWidget);

      var bodyRebuilds = 0;
      var interactionBarRebuilds = 0;
      var relatedRebuilds = 0;
      var authorRebuilds = 0;

      final previousDebugHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is ResourceBody) bodyRebuilds++;
        if (w is ResourceInteractionBar) interactionBarRebuilds++;
        if (w is RelatedResourceList) relatedRebuilds++;
        if (w is ResourceAuthorBar) authorRebuilds++;
        previousDebugHook?.call(e, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousDebugHook;
      });

      // 1. Completing _loadAuthor rebuilds only ResourceAuthorBar.
      authorCompleter.complete(
        const UserProfile(10, '图文作者', '', '简介', '', followers: 77, posts: 4),
      );
      await tester.pump();

      expect(authorRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(interactionBarRebuilds, 0);
      expect(relatedRebuilds, 0);

      // 2. Completing loadRelated mounts RelatedResourceList without rebuilding body/bar/author.
      relatedCompleter.complete([
        Resource(
          id: 408,
          title: '相关图文推荐',
          cover: '',
          author: '其他作者',
          authorId: 13,
          avatar: '',
          kind: ResourceKind.article,
        ),
      ]);
      await tester.pump();

      expect(find.byType(RelatedResourceList), findsOneWidget);
      expect(relatedRebuilds, 1);
      expect(bodyRebuilds, 0);
      expect(interactionBarRebuilds, 0);
      expect(authorRebuilds, 1);

      // 3. Toggling like and favorite rebuilds only ResourceInteractionBar.
      await vm.toggleLike();
      await tester.pump();
      expect(vm.resource.isLiked, isTrue);
      expect(interactionBarRebuilds, greaterThan(0));
      expect(bodyRebuilds, 0);
      expect(authorRebuilds, 1);
      expect(relatedRebuilds, 1);

      final barAfterLike = interactionBarRebuilds;
      await vm.toggleFavorite();
      await tester.pump();
      expect(vm.favorited, isTrue);
      expect(interactionBarRebuilds, greaterThan(barAfterLike));
      expect(bodyRebuilds, 0);
      expect(authorRebuilds, 1);
      expect(relatedRebuilds, 1);
    },
  );
}
