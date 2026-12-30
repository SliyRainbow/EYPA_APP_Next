import 'dart:async';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/repositories/resource_repository.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/playback/danmaku_control_pill.dart';
import 'package:eypa/features/playback/danmaku_overlay.dart';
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
import '../support/ui_dependencies.dart';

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

class _StubVideoPlayer extends PlaybackAdapter {
  bool _initialized = false;
  bool _playing = false;
  Duration _position = const Duration(seconds: 3);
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
  Duration get duration => const Duration(minutes: 10);
  @override
  Duration get bufferedPosition => const Duration(minutes: 2);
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
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Widget surface() =>
      const SizedBox.expand(key: ValueKey('stub-video-surface'));
}

class _MockRoomSession implements VideoEpisodeRoomSession {
  final _danmaku = StreamController<VideoDanmakuItem>.broadcast();
  final _watching = StreamController<int>.broadcast();
  bool disposed = false;

  @override
  Stream<VideoDanmakuItem> get danmakuStream => _danmaku.stream;

  @override
  Stream<int> get watchingStream => _watching.stream;

  void emitDanmaku(VideoDanmakuItem item) {
    if (!disposed) _danmaku.add(item);
  }

  void emitWatching(int count) {
    if (!disposed) _watching.add(count);
  }

  @override
  Future<void> sendDanmaku(VideoDanmakuItem item) async {
    emitDanmaku(item);
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    unawaited(_danmaku.close());
    unawaited(_watching.close());
  }
}

class _MockRoomGateway implements VideoEpisodeRoomGateway {
  _MockRoomSession? lastSession;

  @override
  VideoEpisodeRoomSession connectEpisodeRoom(int episodeId) {
    final session = _MockRoomSession();
    lastSession = session;
    return session;
  }
}

class _LiveRoomVideoRepository extends DemoResourceRepository {
  static final Resource videoResource = Resource(
    id: 301,
    title: '视频详情页隔离测试',
    cover: '',
    author: '测试作者',
    authorId: 10,
    avatar: '',
    kind: ResourceKind.video,
    views: 1234,
    date: '2026-12-30',
    body: '<p>这是一段用于验证不重复构建的视频简介内容。</p>',
    episodes: [
      Episode('第 1 集', 'https://media.example/video-ep1.mp4', id: 501),
    ],
  );

  @override
  Future<Resource> detail(int id) async => videoResource;

  @override
  Future<List<Resource>> related(Resource resource) async => [
    Resource(
      id: 302,
      title: '相关推荐视频 A',
      cover: '',
      author: '其他作者',
      authorId: 11,
      avatar: '',
      kind: ResourceKind.video,
    ),
  ];

  @override
  Future<int> fetchEpisodeWatching(int episodeId) async => 10;

  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async {
    if ((fromMs ?? 0) >= 200000) {
      return const [
        VideoDanmakuItem(
          text: '窗口弹幕 240s',
          timeSeconds: 245.0,
          messageId: 'window-240',
        ),
      ];
    }
    return const [
      VideoDanmakuItem(text: '初始弹幕', timeSeconds: 3.0, messageId: 'init-1'),
    ];
  }
}

class _FixedProfileRepo extends DemoProfileRepository {
  @override
  Future<UserProfile> get(int id) async =>
      const UserProfile(10, '测试作者', '', '简介', '', followers: 99, posts: 5);
}

void main() {
  testWidgets(
    'live danmaku, watching count, 120s window load, and DanmakuControlPill toggle cause zero rebuilds of unrelated subtrees or _syncMediaSession',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final repo = _LiveRoomVideoRepository();
      final gateway = _MockRoomGateway();
      final mediaSession = _SpyMediaSessionService();
      final player = _StubVideoPlayer();
      final vm = ResourceDetailViewModel(
        repo,
        _LiveRoomVideoRepository.videoResource,
        deps.session,
        profiles: _FixedProfileRepo(),
        videoRoomGateway: gateway,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: vm,
            sharing: deps.sharing,
            mediaSession: mediaSession,
            comments: CommentsViewModel(
              deps.comments,
              _LiveRoomVideoRepository.videoResource.id,
              deps.session,
            ),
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

      expect(find.byType(ResourceBody), findsOneWidget);
      expect(find.byType(RelatedResourceList), findsOneWidget);
      expect(find.byType(ResourceAuthorBar), findsOneWidget);
      expect(find.textContaining('10 人正在看'), findsWidgets);

      var bodyRebuilds = 0;
      var relatedRebuilds = 0;
      var authorRebuilds = 0;
      var interactionBarRebuilds = 0;
      var overviewRebuilds = 0;
      var vmNotifyCount = 0;

      final previousDebugHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is ResourceBody) bodyRebuilds++;
        if (w is RelatedResourceList) relatedRebuilds++;
        if (w is ResourceAuthorBar) authorRebuilds++;
        if (w is ResourceInteractionBar) interactionBarRebuilds++;
        if (w is ListView &&
            w.key == const PageStorageKey('resource-overview')) {
          overviewRebuilds++;
        }
        previousDebugHook?.call(e, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousDebugHook;
      });

      vm.addListener(() => vmNotifyCount++);
      final baselineMetaCalls = mediaSession.updateMetadataCalls;
      final baselineStateCalls = mediaSession.updatePlaybackStateCalls;

      final room = gateway.lastSession!;

      // Burst of live danmaku messages + viewer count updates (including duplicates).
      for (var i = 0; i < 5; i++) {
        room.emitDanmaku(
          VideoDanmakuItem(
            text: '实时弹幕 $i',
            timeSeconds: 3.0 + i * 0.2,
            messageId: 'burst-$i',
          ),
        );
      }
      room.emitWatching(42);
      room.emitWatching(42);
      room.emitWatching(58);
      await tester.pump();
      await tester.pump();

      // Trigger 120s window load.
      vm.updateDanmakuPosition(const Duration(seconds: 250));
      await tester.pump();
      await tester.pump();

      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(interactionBarRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(vmNotifyCount, 0);
      expect(mediaSession.updateMetadataCalls, baselineMetaCalls);
      expect(mediaSession.updatePlaybackStateCalls, baselineStateCalls);

      // _metadata reflects updated watching count and danmaku window loaded.
      expect(find.textContaining('58 人正在看'), findsOneWidget);
      expect(vm.danmakuItems.any((e) => e.messageId == 'window-240'), isTrue);

      // Toggle DanmakuControlPill -> updates pill & PlayerPanel (inline + fullscreen) with 0 _overview rebuilds.
      expect(find.byType(DanmakuOverlay), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('video-danmaku-toggle')));
      await tester.pump();
      expect(vm.danmakuEnabled, isFalse);
      expect(
        tester
            .widget<DanmakuControlPill>(
              find.byKey(const ValueKey('video-danmaku-pill')),
            )
            .enabled,
        isFalse,
      );
      expect(find.byType(DanmakuOverlay), findsNothing);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(vmNotifyCount, 0);

      // Enter fullscreen -> PlayerPanel shows watching count and danmaku toggles without _overview rebuilds.
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('fullscreen-video-stage')),
        findsOneWidget,
      );
      expect(find.text('58 人正在看'), findsOneWidget);
      expect(find.byType(DanmakuOverlay), findsNothing);

      vm.toggleDanmakuEnabled();
      await tester.pump();
      expect(find.byType(DanmakuOverlay), findsOneWidget);
      expect(bodyRebuilds, 0);
      expect(relatedRebuilds, 0);
      expect(authorRebuilds, 0);
      expect(overviewRebuilds, 0);
      expect(vmNotifyCount, 0);

      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pumpAndSettle();

      // Switch to comments tab so ResourceInteractionBar is mounted, then emit live events.
      await tester.tap(find.widgetWithText(Tab, '评论'));
      await tester.pumpAndSettle();
      expect(find.byType(ResourceInteractionBar), findsOneWidget);
      interactionBarRebuilds = 0;

      room.emitWatching(73);
      room.emitDanmaku(
        const VideoDanmakuItem(
          text: '评论页实时弹幕',
          timeSeconds: 4.0,
          messageId: 'comments-tab-dm',
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(interactionBarRebuilds, 0);
      expect(vmNotifyCount, 0);
    },
  );
}
