import 'package:eypa/app/app_settings.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/playback/episode_picker.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/ui_dependencies.dart';

class _TestEpisodeController extends ChangeNotifier {
  _TestEpisodeController(this.episodes);

  List<Episode> episodes;
  int activeIndex = 0;
  int unrelatedCounter = 0;

  void selectEpisode(int index) {
    activeIndex = index;
    notifyListeners();
  }

  void fireUnrelatedNotification({bool copyListWrapper = false}) {
    unrelatedCounter++;
    if (copyListWrapper) {
      episodes = List<Episode>.unmodifiable(episodes);
    }
    notifyListeners();
  }
}

class _FixedResourceRepository extends DemoResourceRepository {
  _FixedResourceRepository(this.detailResource);

  final Resource detailResource;

  @override
  Future<Resource> detail(int id) async => detailResource;

  @override
  Future<List<Resource>> related(Resource resource) async => const [];

  @override
  Future<int> fetchEpisodeWatching(int episodeId) async => 12;

  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async => const [];
}

class _StubPlaybackAdapter extends PlaybackAdapter {
  bool _initialized = false;
  bool _playing = false;

  @override
  bool get initialized => _initialized;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => const Duration(seconds: 3);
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
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Widget surface() => const SizedBox.expand();
}

List<Episode> _buildEpisodes(int count) => List<Episode>.generate(
  count,
  (i) => Episode(
    '第 ${i + 1} 集：测试剧集标题',
    'https://example.com/ep-${i + 1}.mp4',
    id: i + 1,
    durationMs: (180 + i) * 1000,
  ),
);

void main() {
  testWidgets(
    'long episode list virtualizes off-screen items, scrolls, and selects episode',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = _TestEpisodeController(_buildEpisodes(100));
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showEpisodePickerSheet(
                  context,
                  listenable: controller,
                  episodesBuilder: () => controller.episodes,
                  activeIndexBuilder: () => controller.activeIndex,
                  onSelect: controller.selectEpisode,
                ),
                child: const Text('打开选集'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开选集'));
      await tester.pumpAndSettle();

      expect(find.text('共 100 集'), findsOneWidget);
      expect(find.text('第 1 集：测试剧集标题'), findsOneWidget);

      // Virtualization: ListView does not use shrinkWrap and off-screen items
      // near the end of the 100-item list are not eagerly built.
      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(listView.shrinkWrap, isFalse);
      expect(find.text('第 100 集：测试剧集标题'), findsNothing);

      // Scroll to the end and select the last episode.
      await tester.scrollUntilVisible(
        find.text('第 100 集：测试剧集标题'),
        400,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(find.text('第 100 集：测试剧集标题'), findsOneWidget);
      await tester.tap(find.text('第 100 集：测试剧集标题'));
      await tester.pumpAndSettle();

      expect(controller.activeIndex, 99);
      expect(find.text('共 100 集'), findsNothing);
    },
  );

  testWidgets(
    'toggling autoplay and firing unrelated notifications do not rebuild episode rows',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = _TestEpisodeController(_buildEpisodes(80));
      final settings = AppSettings();
      addTearDown(() {
        controller.dispose();
        settings.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showEpisodePickerSheet(
                  context,
                  listenable: controller,
                  episodesBuilder: () => controller.episodes,
                  activeIndexBuilder: () => controller.activeIndex,
                  onSelect: controller.selectEpisode,
                  autoPlayNextListenable: settings,
                  autoPlayNextBuilder: () => settings.autoPlayNextEpisode,
                  onToggleAutoPlayNext: settings.setAutoPlayNextEpisode,
                ),
                child: const Text('打开选集'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开选集'));
      await tester.pumpAndSettle();

      final row1Before = tester.widget<Text>(find.text('第 1 集：测试剧集标题'));
      final row2Before = tester.widget<Text>(find.text('第 2 集：测试剧集标题'));

      // 1. Toggle autoplay switch: switch updates, episode rows do NOT rebuild.
      expect(settings.autoPlayNextEpisode, isFalse);
      await tester.tap(find.byKey(const ValueKey('episode-autoplay-switch')));
      await tester.pump();
      expect(settings.autoPlayNextEpisode, isTrue);
      expect(
        identical(tester.widget<Text>(find.text('第 1 集：测试剧集标题')), row1Before),
        isTrue,
      );
      expect(
        identical(tester.widget<Text>(find.text('第 2 集：测试剧集标题')), row2Before),
        isTrue,
      );

      // 2. Unrelated model notifications (including copied unmodifiable list
      // wrapper like Resource.copyWith) do NOT rebuild episode rows.
      controller.fireUnrelatedNotification();
      controller.fireUnrelatedNotification(copyListWrapper: true);
      await tester.pump();
      expect(
        identical(tester.widget<Text>(find.text('第 1 集：测试剧集标题')), row1Before),
        isTrue,
      );
      expect(
        identical(tester.widget<Text>(find.text('第 2 集：测试剧集标题')), row2Before),
        isTrue,
      );

      // 3. Changing active episode DOES rebuild rows and updates highlight.
      controller.selectEpisode(1);
      await tester.pump();
      expect(
        identical(tester.widget<Text>(find.text('第 1 集：测试剧集标题')), row1Before),
        isFalse,
      );
      expect(
        identical(tester.widget<Text>(find.text('第 2 集：测试剧集标题')), row2Before),
        isFalse,
      );
    },
  );

  testWidgets(
    'sheet height adapts cleanly for short (1-3) and long (50+) episode lists',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final maxSheetHeight = 844 * 0.65;

      Future<double> measureListHeight(int count) async {
        final controller = _TestEpisodeController(_buildEpisodes(count));
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showEpisodePickerSheet(
                    context,
                    listenable: controller,
                    episodesBuilder: () => controller.episodes,
                    activeIndexBuilder: () => controller.activeIndex,
                    onSelect: controller.selectEpisode,
                  ),
                  child: const Text('打开选集'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开选集'));
        await tester.pumpAndSettle();

        final listHeight = tester.getSize(find.byType(ListView)).height;
        Navigator.of(tester.element(find.byType(ListView))).pop();
        await tester.pumpAndSettle();
        return listHeight;
      }

      final oneEpHeight = await measureListHeight(1);
      final threeEpHeight = await measureListHeight(3);
      final sixtyEpHeight = await measureListHeight(60);

      // Short lists stay compact and grow proportionally with count.
      expect(oneEpHeight, greaterThan(40));
      expect(oneEpHeight, lessThan(100));
      expect(threeEpHeight, greaterThan(oneEpHeight));
      expect(threeEpHeight, lessThan(maxSheetHeight * 0.5));

      // Long lists expand up to the bounded 65% sheet height cap (minus header).
      expect(sixtyEpHeight, greaterThan(threeEpHeight));
      expect(sixtyEpHeight, lessThanOrEqualTo(maxSheetHeight));
      expect(sixtyEpHeight, greaterThan(maxSheetHeight * 0.7));
    },
  );

  testWidgets(
    'ResourceDetailScreen episode picker virtualizes and ignores unrelated updates and autoplay toggles',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      final settings = AppSettings();
      final episodes = _buildEpisodes(60);
      final resource = Resource(
        id: 9001,
        title: '长篇测试剧集',
        cover: '',
        author: '测试作者',
        authorId: 42,
        avatar: '',
        kind: ResourceKind.video,
        episodes: episodes,
        body: '简介内容',
      );
      final repo = _FixedResourceRepository(resource);
      final comments = CommentsViewModel(
        deps.comments,
        resource.id,
        deps.session,
      );
      final player = _StubPlaybackAdapter();
      final model = ResourceDetailViewModel(
        repo,
        resource,
        deps.session,
        profiles: deps.profiles,
        settings: settings,
      );
      addTearDown(() {
        settings.dispose();
        deps.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: model,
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
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('episode-section-header')));
      await tester.pumpAndSettle();

      expect(find.text('共 60 集'), findsOneWidget);
      expect(find.text('第 60 集：测试剧集标题'), findsNothing);

      final row1Before = tester.widget<Text>(find.text('第 1 集：测试剧集标题'));

      // Toggle autoplay via the sheet switch.
      await tester.tap(find.byKey(const ValueKey('episode-autoplay-switch')));
      await tester.pump();
      expect(settings.autoPlayNextEpisode, isTrue);
      expect(
        identical(tester.widget<Text>(find.text('第 1 集：测试剧集标题')), row1Before),
        isTrue,
      );

      // Fire unrelated ResourceDetailViewModel updates (reaction copyWith +
      // direct notifyListeners).
      model.resource = model.resource.copyWith(
        favorites: model.resource.favorites + 1,
      );
      model.notifyListeners();
      await tester.pump();
      expect(
        identical(tester.widget<Text>(find.text('第 1 集：测试剧集标题')), row1Before),
        isTrue,
      );
    },
  );
}
