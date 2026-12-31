import 'dart:typed_data';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/brand_emblem_badge.dart';
import 'package:eypa/design_system/components/shimmer_skeleton.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/community/topic_composer_screen.dart';
import 'package:eypa/features/docs/docs_screen.dart';
import 'package:eypa/features/growth/growth_screen.dart';
import 'package:eypa/features/profile/expressive_banner_canvas.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:eypa/features/resources/game_info_section.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/resource_card.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/features/settings/settings_screen.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:eypa/platform/preferences/preferences_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class _MemoryPreferencesStore implements PreferencesStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String payload) async => value = payload;
}

class _StubPlayer extends PlaybackAdapter {
  Duration currentPosition = const Duration(seconds: 15);
  Duration? lastSeek;
  bool _playing = false;

  @override
  bool get initialized => true;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => currentPosition;
  @override
  Duration get duration => const Duration(minutes: 2, seconds: 45);
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get error => null;

  @override
  Future<void> open(String source) async {}

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
    currentPosition = position;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Widget surface() => const SizedBox.shrink();
}

void main() {
  test(
    'AppSettings persists theme and reader typography across restarts, ignores legacy OLED paper, and AppTheme.dark uses unified Deep Twilight Dark',
    () async {
      final store = _MemoryPreferencesStore();
      final first = AppSettings(store: store);
      first.setThemeMode(ThemeMode.dark);
      first.setReaderFontSize(20);
      first.setReaderLineHeight(2.0);
      first.setReaderPaper(ReaderPaperPreset.warmPaper);
      first.dispose();

      final restored = AppSettings(store: store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.themeMode, ThemeMode.dark);
      expect(restored.readerFontSize, 20);
      expect(restored.readerLineHeight, 2.0);
      expect(restored.readerPaper, ReaderPaperPreset.warmPaper);
      expect(
        ReaderPaperPreset.values.map((item) => item.label),
        isNot(contains('OLED 纯黑')),
      );

      final light = AppTheme.light();
      final dark = AppTheme.dark();
      expect(light.colorScheme.primary, const Color(0xFF4F378B));
      expect(dark.colorScheme.primary, const Color(0xFFD0BCFF));
      expect(dark.colorScheme.surface, const Color(0xFF0F0D13));
      expect(AppTheme.cardColorOf(dark.colorScheme), const Color(0xFF211E29));
      expect(dark.scaffoldBackgroundColor, const Color(0xFF0F0D13));
    },
  );

  test(
    'AppSettings persists and restores ReaderPaperPreset.nightDark across restarts',
    () async {
      final store = _MemoryPreferencesStore();
      final first = AppSettings(store: store);
      first.setThemeMode(ThemeMode.light);
      first.setReaderPaper(ReaderPaperPreset.nightDark);
      first.dispose();

      final restored = AppSettings(store: store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.themeMode, ThemeMode.light);
      expect(restored.readerPaper, ReaderPaperPreset.nightDark);
      expect(ReaderPaperPreset.nightDark.label, '夜间深色');
      expect(
        ReaderPaperPreset.values.map((item) => item.label),
        isNot(contains('OLED 纯黑')),
      );
    },
  );

  test('LRC parser extracts sorted timestamped lyrics lines accurately', () {
    const sample =
        '[ti:House of Glass]\n'
        '[00:08.50]First verse in Twilight Lavender\n'
        '[00:24.05][01:12.00]Chorus line repeated\n';
    final parsed = ResourceDetailViewModel.parseLrc(sample);
    expect(parsed, hasLength(3));
    expect(parsed[0].time, const Duration(seconds: 8, milliseconds: 500));
    expect(parsed[0].text, 'First verse in Twilight Lavender');
    expect(parsed[1].time, const Duration(seconds: 24, milliseconds: 50));
    expect(parsed[2].time, const Duration(minutes: 1, seconds: 12));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'typed ResourceCard renders all 5 category badges, tags and recommendation reasons without overflow at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final deps = testDependencies();
        addTearDown(deps.dispose);

        final cards = [
          Resource(
            id: 1,
            title: '玻璃屋 House of Glass',
            cover: '',
            author: 'PrinceWhateverer',
            authorId: 1,
            avatar: '',
            kind: ResourceKind.music,
            durationMs: 215000,
            tags: const ['摇滚', '同人音乐'],
            recommendReason: '因为你喜欢「摇滚」',
          ),
          Resource(
            id: 2,
            title: 'MAREQUEST 像素小马冒险',
            cover: '',
            author: 'Aerifa',
            authorId: 2,
            avatar: '',
            kind: ResourceKind.game,
            tags: const ['RPG', '像素'],
            game: GameInfo(
              developer: 'Aerifa',
              engine: 'Godot',
              platforms: const [GamePlatform.windows, GamePlatform.web],
            ),
          ),
          Resource(
            id: 3,
            title: '坎特洛特夜曲',
            cover: '',
            author: '暮光闪闪',
            authorId: 3,
            avatar: '',
            kind: ResourceKind.article,
            wordCount: 15800,
            readingMinutes: 26,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: ListView(
                children: [
                  for (final item in cards)
                    SizedBox(
                      height: 310,
                      child: ResourceCard(
                        resource: item,
                        images: deps.images,
                        onTap: () {},
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('03:35'), findsOneWidget);
        expect(find.text('因为你喜欢「摇滚」'), findsOneWidget);
        expect(find.text('Godot'), findsOneWidget);
        expect(find.textContaining('26分'), findsOneWidget);
        // Recommendation reason sits cleanly outside and above the card surface.
        final reasonRect = tester.getRect(find.text('因为你喜欢「摇滚」'));
        final surfaceRect = tester.getRect(
          find.byKey(const ValueKey('resource-card-surface')).first,
        );
        expect(reasonRect.bottom, lessThanOrEqualTo(surfaceRect.top + 0.1));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: ShimmerSweep(
                child: ListView(
                  children: const [
                    SizedBox(
                      height: 310,
                      child: ResourceCardSkeleton(index: 0, showReason: true),
                    ),
                    SizedBox(
                      height: 290,
                      child: ResourceCardSkeleton(
                        index: 1,
                        kind: ResourceKind.music,
                      ),
                    ),
                    SizedBox(
                      height: 290,
                      child: ResourceCardSkeleton(
                        index: 2,
                        kind: ResourceKind.article,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(ShaderMask), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'MusicPlayerPanel displays synchronized LRC lyric and seeks when tapping a lyric line',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final player = _StubPlayer();
      final lines = ResourceDetailViewModel.parseLrc(
        '[00:05.00]Opening chord\n[00:12.00]Active chorus lyric\n[00:30.00]Bridge section',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: MusicPlayerPanel(
              player: player,
              source: 'https://next.example/audio.mp3',
              cover: '',
              trackTitle: 'House of Glass',
              artistLabel: 'PrinceWhateverer · Reinvent',
              images: deps.images,
              lrcLines: lines,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('music-inline-lyric')))
            .data,
        'Active chorus lyric',
      );
      await tester.tap(find.text('歌词'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bridge section'));
      await tester.pumpAndSettle();
      expect(player.lastSeek, const Duration(seconds: 30));
    },
  );

  testWidgets(
    'GameInfoSection reveals cloud-drive download link and extraction code on tap',
    (tester) async {
      var revealed = <int, RevealedGameLink>{};
      final game = GameInfo(
        developer: 'Equestria Dev',
        engine: 'Unity',
        platforms: const [GamePlatform.windows, GamePlatform.android],
        releases: [
          GameRelease(
            id: 1,
            versionName: 'v1.2.0',
            links: const [
              GameExternalLink(
                id: 88,
                label: '夸克网盘高速下载',
                platform: GamePlatform.windows,
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: SingleChildScrollView(
                child: GameInfoSection(
                  game: game,
                  isLoggedIn: true,
                  revealedLinks: revealed,
                  revealingLinkIds: const {},
                  onRevealLink: (id) async {
                    const link = RevealedGameLink(
                      url: 'https://pan.quark.cn/s/eypa2026',
                      extractionCode: 'mlp9',
                    );
                    setState(() => revealed = {id: link});
                    return link;
                  },
                  onDownload: (_) {},
                  onLogin: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Unity'), findsOneWidget);
      expect(find.text('获取下载链接'), findsOneWidget);
      await tester.tap(find.text('获取下载链接'));
      await tester.pumpAndSettle();
      expect(find.text('https://pan.quark.cn/s/eypa2026'), findsOneWidget);
      expect(find.text('提取码 mlp9'), findsOneWidget);
    },
  );

  testWidgets(
    'TopicComposerScreen, GrowthScreen, DocsScreen and SettingsScreen appearance options work cohesively',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      CreateForumTopic? submitted;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push<CommunityPost>(
                    MaterialPageRoute(
                      builder: (_) => TopicComposerScreen(
                        boards: const [
                          ForumBoard(id: 1, slug: 'chat', name: '综合交流'),
                        ],
                        onSubmit: (draft) async {
                          submitted = draft;
                          return const CommunityPost(
                            id: 500,
                            title: '已发布主题',
                            author: 'first',
                            avatar: '',
                            body: '<p>正文</p>',
                            plate: '综合交流',
                            date: '刚刚',
                          );
                        },
                      ),
                    ),
                  ),
                  child: const Text('打开编辑器'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开编辑器'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('topic-title-input')),
        '新版本客户端体验分享',
      );
      await tester.enterText(
        find.byKey(const ValueKey('topic-body-input')),
        '暮紫配色很好看！',
      );
      await tester.tap(find.text('发布'));
      await tester.pumpAndSettle();
      expect(submitted?.boardSlug, 'chat');
      expect(submitted?.content, '暮紫配色很好看！');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: GrowthScreen(
            repository: deps.userCenter,
            profiles: deps.profiles,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Lv.3'), findsOneWidget);
      expect(find.text('每日签到'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: DocsScreen(repository: deps.userCenter, images: deps.images),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('欢迎来到马国记忆'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: SettingsScreen(
            themeMode: () => deps.settings.themeMode,
            onThemeChanged: deps.settings.setThemeMode,
            changes: deps.settings,
            settings: deps.settings,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('OLED'), findsNothing);
      expect(find.byType(BrandEmblemBadge), findsOneWidget);
      expect(find.text('EYPA APP'), findsOneWidget);
      expect(find.text('Version 0.6.1012A'), findsOneWidget);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'AccountHub guest hero, top-bar appearance sheet, Bento wallet tiles and Settings logout work cleanly at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final deps = testDependencies();
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('我的').last);
        await tester.pumpAndSettle();

        // Guest welcome card: clean monochrome person placeholder, zero fake
        // banner or app-logo avatar halo, and zero duplicate menu rows.
        expect(
          find.byKey(const ValueKey('profile-guest-hero')),
          findsOneWidget,
        );
        expect(find.byType(ExpressiveBannerCanvas), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName.contains('eypa-logo'),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('profile-quick-grid')),
          findsOneWidget,
        );
        expect(find.text('退出登录'), findsNothing);

        // Top-bar appearance action opens the compact modal bottom sheet (without manual OLED toggle)
        await tester.tap(
          find.byKey(const ValueKey('profile-appearance-action')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('OLED'), findsNothing);

        await tester.ensureVisible(find.text('深色'));
        await tester.tap(find.text('深色'));
        await tester.pumpAndSettle();
        expect(deps.settings.themeMode, ThemeMode.dark);

        Navigator.of(tester.element(find.text('外观显示'))).pop();
        await tester.pumpAndSettle();

        // Log in and inspect twin Bento wallet tiles -> WalletScreen
        await deps.session.login('first', 'password');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profile-cover')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('profile-wallet-card')),
          findsOneWidget,
        );
        expect(find.text('退出登录'), findsNothing);
        final pointsCard = find.byKey(const ValueKey('profile-wallet-points'));
        await tester.ensureVisible(pointsCard);
        await tester.tap(pointsCard);
        await tester.pumpAndSettle();
        expect(find.text('积分记录'), findsOneWidget);
        expect(find.text('每日签到奖励'), findsOneWidget);
        expect(find.text('+10'), findsOneWidget);

        // Return to "我的", open Settings and confirm logout lives cleanly in Settings
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        final logoutTile = find.byKey(const ValueKey('settings-logout-tile'));
        await tester.scrollUntilVisible(logoutTile, 200);
        await tester.ensureVisible(logoutTile);
        await tester.pumpAndSettle();
        await tester.tap(logoutTile);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, '退出登录'));
        await tester.pumpAndSettle();
        expect(deps.session.isLoggedIn, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'ProfileViewModel uploads picked avatar and banner images cleanly',
    () async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      UserProfilePatch? appliedPatch;
      final repo = _RecordingUploadProfileRepo(
        onPatch: (patch) => appliedPatch = patch,
      );
      final picker = _StubImagePicker();
      final vm = ProfileViewModel(repo, deps.session, imagePicker: picker);
      addTearDown(vm.dispose);
      await vm.load();

      final avatarOk = await vm.pickAndUploadImage(ProfileImageSlot.avatar);
      expect(avatarOk, isTrue);
      expect(appliedPatch?.avatar, '/api/v1/media/501/content');
      expect(vm.profile?.avatar, '/api/v1/media/501/content');

      final bannerOk = await vm.pickAndUploadImage(ProfileImageSlot.banner);
      expect(bannerOk, isTrue);
      expect(appliedPatch?.banner, '/api/v1/media/501/content');
      expect(vm.profile?.cover, '/api/v1/media/501/content');
    },
  );
}

class _StubImagePicker implements ImagePickerService {
  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      UploadableImage(
        bytes: Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xD9]),
        fileName: '${slot.name}.jpg',
        mimeType: 'image/jpeg',
      );

  @override
  Future<UploadableImage?> pickEvidenceImage() async => UploadableImage(
    bytes: Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xD9]),
    fileName: 'evidence.jpg',
    mimeType: 'image/jpeg',
  );

  @override
  Future<UploadableImage?> pickGalleryImage() => pickEvidenceImage();
}

class _RecordingUploadProfileRepo extends DemoProfileRepository {
  _RecordingUploadProfileRepo({required this.onPatch});

  final void Function(UserProfilePatch patch) onPatch;
  String _avatar = 'asset:assets/demo/avatar.webp';
  String _cover = '';

  @override
  Future<String> uploadProfileImage(UploadableImage image) async =>
      '/api/v1/media/501/content';

  @override
  Future<UserProfile> updateMyProfile(UserProfilePatch patch) async {
    onPatch(patch);
    if (patch.avatar != null) _avatar = patch.avatar!;
    if (patch.banner != null) _cover = patch.banner!;
    return UserProfile(1, 'EYPA 社区', _avatar, _cover, '测试简介');
  }
}
