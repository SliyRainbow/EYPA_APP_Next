import 'dart:async';

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/core/paging/paged_list_view_model.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/download_request.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/features/auth/login_screen.dart';
import 'package:eypa/features/auth/login_view_model.dart';
import 'package:eypa/features/community/community_screen.dart';
import 'package:eypa/features/community/community_view_model.dart';
import 'package:eypa/features/decorations/decorations_screen.dart';
import 'package:eypa/features/mall/product_detail_screen.dart';
import 'package:eypa/features/mall/product_detail_sections.dart';
import 'package:eypa/features/pass/access_pass_screen.dart';
import 'package:eypa/features/playback/danmaku_overlay.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/features/resources/resource_actions.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:eypa/features/resources/resource_card.dart';
import 'package:eypa/features/resources/resource_feed.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/related_resource_list.dart';
import 'package:eypa/features/resources/resource_detail_screen.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/features/settings/open_source_licenses_screen.dart';
import 'package:eypa/features/settings/privacy_settings_screen.dart';
import 'package:eypa/features/settings/settings_screen.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _BadgeMessageRepository extends PreviewMessages
    implements UnreadMessageCountRepository, RealtimeMessageRepository {
  final controller = StreamController<MessageEvent>.broadcast();
  int privateUnread = 2;
  int noticeUnread = 3;

  @override
  Stream<MessageEvent> get events => controller.stream;

  @override
  MessageConnectionState get connectionState =>
      MessageConnectionState.connected;

  @override
  void setForeground(bool foreground) {}

  @override
  bool acknowledge(int messageId, {required int userId}) => true;

  @override
  Future<MessageUnreadCounts> fetchUnreadCounts() async => MessageUnreadCounts(
    privateMessages: privateUnread,
    notifications: noticeUnread,
  );

  @override
  void dispose() {
    unawaited(controller.close());
  }
}

class _ShorteningUserCenter extends DemoUserCenterRepository {
  int purchaseCalls = 0;
  bool lastAcceptedShorter = false;

  @override
  Future<AccessPassOverview> passOverview() async => AccessPassOverview(
    pass: const MyAccessPass(
      rating: PassRating.teen,
      name: '全年龄会员年卡',
      expiresAt: '2027-06-01',
      active: true,
    ),
    plans: const [
      AccessPassPlan(
        id: 2,
        name: '成人通行证月卡',
        description: '升级解锁完整分级内容',
        rating: PassRating.adult,
        durationDays: 30,
        priceAmount: '18.00',
        change: PassChangeKind.upgrade,
        currentExpiresAt: '2027-06-01',
        resultingExpiresAt: '2027-01-20',
        shortensCurrent: true,
      ),
    ],
  );

  @override
  Future<WalletPurchaseReceipt> purchasePass({
    required int planId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
    required bool acceptShorterPass,
    required bool ageAttested,
  }) async {
    purchaseCalls++;
    lastAcceptedShorter = acceptShorterPass;
    return WalletPurchaseReceipt(
      purchaseNo: 'PASS-OK-1',
      itemOrPlanId: planId,
      paymentMethod: method,
      paidAmount: confirmedPrice,
    );
  }
}

class _DanmakuStubPlayer extends PlaybackAdapter {
  Duration currentPosition = const Duration(seconds: 2);
  bool isPlaying = false;

  @override
  bool get initialized => true;
  @override
  bool get playing => isPlaying;
  @override
  bool get buffering => false;
  @override
  Duration get position => currentPosition;
  @override
  Duration get duration => const Duration(minutes: 2);
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get error => null;

  void advanceTo(Duration next) {
    currentPosition = next;
    notifyListeners();
  }

  @override
  Future<void> open(String source) async {}
  @override
  Future<void> toggle() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async => advanceTo(position);
  @override
  Widget surface() => const ColoredBox(color: Colors.black);
}

void main() {
  testWidgets(
    '5-tab AppShell displays unread badge on 消息 tab and navigates through Mall product detail',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final msgRepo = _BadgeMessageRepository();
      final deps = testDependencies(messages: msgRepo);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      // Unread count = 2 + 3 = 5 rendered in NavigationBar Badge
      expect(find.text('5'), findsOneWidget);

      // Switch to 商城 tab and inspect storefront products
      await tester.tap(find.text('商城').last);
      await tester.pumpAndSettle();
      expect(find.text('小马谷纪念徽章套装'), findsOneWidget);

      await tester.tap(find.text('小马谷纪念徽章套装'));
      await tester.pumpAndSettle();
      expect(find.text('暮光闪闪款'), findsOneWidget);
      expect(find.text('买家评价 (12)'), findsOneWidget);
      expect(find.text('好评率 100%'), findsOneWidget);
      expect(find.textContaining('加入购物车'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LoginScreen omits protocol jargon and CommunityScreen collapses pinned topics cleanly',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: LoginScreen(model: LoginViewModel(deps.session)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('登录马国记忆'), findsOneWidget);
      expect(find.text('账号登录'), findsOneWidget);
      expect(find.textContaining('PKCE'), findsNothing);
      expect(find.textContaining('OAuth'), findsNothing);

      final vm = CommunityViewModel(deps.community, session: deps.session);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CommunityScreen(model: vm, images: deps.images, onOpen: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('#作品安利'), findsOneWidget);
      expect(find.text('最近看了哪些喜欢的作品？'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AccessPassScreen requires explicit checkbox confirmation when shortensCurrent is true',
    (tester) async {
      final userCenter = _ShorteningUserCenter();
      final deps = testDependencies(userCenter: userCenter);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccessPassScreen(
            repository: userCenter,
            profiles: deps.profiles,
            session: deps.session,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('内容通行证'), findsOneWidget);
      expect(find.text('成人通行证月卡'), findsOneWidget);

      await tester.tap(find.text('升级'));
      await tester.pumpAndSettle();

      expect(find.text('升级期限变更提醒'), findsOneWidget);
      final confirmButton = find.byKey(const ValueKey('pass-confirm-purchase'));
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);

      await tester.tap(find.text('我已知晓升级后有效期缩短并确认继续'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);

      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(userCenter.purchaseCalls, 1);
      expect(userCenter.lastAcceptedShorter, isTrue);
    },
  );

  testWidgets(
    'DecorationsScreen and PrivacySettingsScreen load and render cleanly',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: DecorationsScreen(
            repository: deps.userCenter,
            profiles: deps.profiles,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('个性装扮'), findsOneWidget);
      expect(find.text('友谊学者'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: PrivacySettingsScreen(
            profiles: deps.profiles,
            resources: deps.resources,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('隐私与黑名单'), findsOneWidget);
      expect(find.textContaining('私信'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ResourceBody renders data-hide-locked card and inline smiley, and DanmakuOverlay settles cleanly',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final player = _DanmakuStubPlayer();
      addTearDown(player.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  width: 360,
                  height: 200,
                  child: DanmakuOverlay(
                    player: player,
                    items: const [
                      VideoDanmakuItem(
                        timeSeconds: 1.5,
                        text: '友谊就是魔法！',
                        colorHex: '#FFD700',
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: ResourceBody(
                      images: deps.images,
                      content:
                          '<p>欢迎 <img data-eypa-smiley="assets/smilies/classic/aini.gif" alt="aini.gif"></p>'
                          '<div data-hide-locked="reply">回复后可见隐藏资源</div>',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('友谊就是魔法！'), findsOneWidget);
      expect(find.textContaining('需回复后查看'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guest home recommendation feed collapses empty recommendReason slot so cards have no dead top gap',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();

      final cardOuter = tester.getRect(find.byType(ResourceCard).first);
      final cardSurface = tester.getRect(
        find.byKey(const ValueKey('resource-card-surface')).first,
      );
      // Without recommendReason, outer card top equals surface top (0px wasted reason header).
      expect(cardSurface.top, closeTo(cardOuter.top, 0.1));
    },
  );

  testWidgets(
    'ProductDetailScreen shows points strikethrough, SKU image linkage, merchant reply, shop summary and de-duplicated bottom bar',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final repo = _DiscountedProductCommerce();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ProductDetailScreen(
            repository: repo,
            summary: _DiscountedProductCommerce.sampleProduct,
            session: deps.session,
            images: deps.images,
            onLogin: () {},
            onOpenCart: () {},
            onBuyNow: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Points discount banner + strikethrough + savings pill
      expect(find.text('5折'), findsOneWidget);
      expect(find.text('4000 积分'), findsOneWidget);
      expect(find.text('已省 2000 积分'), findsOneWidget);

      // Single shopping cart icon in bottom bar (no duplicate in AppBar)
      expect(find.byIcon(Icons.shopping_cart_outlined), findsOneWidget);
      expect(find.text('收藏'), findsOneWidget);

      // Sold-out SKU shows 售罄 badge and cannot override active in-stock SKU
      await tester.ensureVisible(find.text('AJ小型挂饰'));
      await tester.pumpAndSettle();
      expect(find.text('售罄'), findsOneWidget);
      await tester.tap(find.text('AJ小型挂饰'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.textContaining('已选「PP小型挂饰」'), findsOneWidget);

      // Selecting second in-stock SKU with distinct imageUrl updates stage preview
      await tester.ensureVisible(find.text('TS小型挂饰'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TS小型挂饰'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已选「TS小型挂饰」'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, 320));
      await tester.pumpAndSettle();
      expect(find.text('当前款式预览'), findsOneWidget);

      // Merchant reply & shop summary rendered
      await tester.drag(find.byType(ListView).first, const Offset(0, -480));
      await tester.pumpAndSettle();
      expect(find.textContaining('掌柜回复：感谢返图支持'), findsOneWidget);
      expect(find.text('专注同人挂饰与徽章手作'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ResourceInteractionBar shows reactions and download button in video comment tab and gallery detail',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      DownloadRequest? selectedDownload;

      final videoSummary = DemoResourceRepository.resources.first;
      final videoVm = ResourceDetailViewModel(
        deps.resources,
        videoSummary,
        deps.session,
        profiles: deps.profiles,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: ResourceDetailScreen(
            model: videoVm,
            sharing: deps.sharing,
            comments: CommentsViewModel(
              deps.comments,
              videoSummary.id,
              deps.session,
            ),
            images: deps.images,
            player: _DanmakuStubPlayer(),
            onAuthor: (_) {},
            onComments: (_) {},
            onLogin: () {},
            onGallery: (_, _) {},
            onDownload: (req) => selectedDownload = req,
            onOpenResource: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to 评论 tab on Video detail: bottom bar has 点赞, 收藏, 下载, 分享
      await tester.tap(find.widgetWithText(Tab, '评论'));
      await tester.pumpAndSettle();
      final bar = find.byType(ResourceInteractionBar);
      expect(bar, findsOneWidget);
      expect(
        find.descendant(of: bar, matching: find.byTooltip('点赞')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.byTooltip('收藏')),
        findsOneWidget,
      );
      final downloadBtn = find.descendant(
        of: bar,
        matching: find.byTooltip('下载'),
      );
      expect(downloadBtn, findsOneWidget);

      await tester.tap(downloadBtn);
      await tester.pumpAndSettle();
      expect(find.text('下载资源'), findsOneWidget);
      expect(find.text('第一集.mp4'), findsOneWidget);
      await tester.tap(find.text('第一集.mp4'));
      await tester.pumpAndSettle();
      expect(selectedDownload?.name, '第一集.mp4');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SettingsScreen visual theme cards, playback toggles, reader preview and cache clear work cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      var cached = 4 * 1024 * 1024;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SettingsScreen(
            themeMode: () => deps.settings.themeMode,
            onThemeChanged: deps.settings.setThemeMode,
            changes: deps.settings,
            settings: deps.settings,
            cacheBytes: () => cached,
            onClearCache: () => cached = 0,
            onDocs: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Visual theme preview selector
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(deps.settings.themeMode, ThemeMode.dark);

      // Playback switches persist into AppSettings
      expect(deps.settings.defaultDanmakuEnabled, isTrue);
      await tester.tap(find.byKey(const ValueKey('settings-danmaku-switch')));
      await tester.pumpAndSettle();
      expect(deps.settings.defaultDanmakuEnabled, isFalse);

      // Reader live preview & paper swatch
      await tester.ensureVisible(find.text('羊皮暖纸'));
      await tester.tap(find.text('羊皮暖纸'));
      await tester.pumpAndSettle();
      expect(deps.settings.readerPaper, ReaderPaperPreset.warmPaper);

      // Cache clear row updates formatted size and shows feedback
      final clearRow = find.byKey(const ValueKey('settings-clear-cache-tile'));
      await tester.ensureVisible(clearRow);
      expect(find.textContaining('4.0 MB'), findsOneWidget);
      await tester.tap(clearRow);
      await tester.pumpAndSettle();
      expect(find.text('当前无图片缓存占用'), findsOneWidget);

      // Tapping About card opens OpenSourceLicensesScreen directly without intermediate dialog
      final aboutTile = find.byKey(const ValueKey('settings-about-tile'));
      await tester.ensureVisible(aboutTile);
      await tester.tap(aboutTile);
      await tester.pumpAndSettle();
      expect(find.byType(AboutDialog), findsNothing);
      expect(find.byType(OpenSourceLicensesScreen), findsOneWidget);
      expect(find.text('基于 Flutter 构建'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'single-line video title aligns optically with expand introduction chevron and music uses dedicated MusicPlayerPanel',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final singleLineVideo =
          DemoResourceRepository.resources[1]; // 'Snowdrop · 雪花莲'
      final videoVm = ResourceDetailViewModel(
        deps.resources,
        singleLineVideo,
        deps.session,
        profiles: deps.profiles,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: videoVm,
            sharing: deps.sharing,
            comments: CommentsViewModel(
              deps.comments,
              singleLineVideo.id,
              deps.session,
            ),
            images: deps.images,
            player: _DanmakuStubPlayer(),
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

      final titleRect = tester.getRect(
        find.byKey(const ValueKey('resource-title')),
      );
      final chevronRect = tester.getRect(find.byTooltip('展开简介'));
      expect((titleRect.center.dy - chevronRect.center.dy).abs(), lessThan(2));

      // Music detail shares streaming-media pinned top stage + 简介/评论 tabs with dedicated MusicPlayerPanel
      final musicSummary =
          DemoResourceRepository.resources[2]; // 'Winter Wrap Up'
      final musicVm = ResourceDetailViewModel(
        deps.resources,
        musicSummary,
        deps.session,
        profiles: deps.profiles,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ResourceDetailScreen(
            model: musicVm,
            sharing: deps.sharing,
            comments: CommentsViewModel(
              deps.comments,
              musicSummary.id,
              deps.session,
            ),
            images: deps.images,
            player: _DanmakuStubPlayer(),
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
      final stageRect = tester.getRect(find.byType(MusicPlayerPanel));
      expect(find.widgetWithText(Tab, '简介'), findsOneWidget);
      expect(find.widgetWithText(Tab, '评论'), findsOneWidget);
      expect(find.byTooltip('快退 10 秒'), findsOneWidget);

      // Switching to 评论 tab keeps the pinned MusicPlayerPanel stage in place
      await tester.tap(find.widgetWithText(Tab, '评论'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(MusicPlayerPanel)), stageRect);
      expect(find.byType(ResourceInteractionBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CommentsPanel places more menu top-right, reply bottom-left, like bottom-right, and renders inline child replies',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies(comments: _NestedPreviewComments());
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');
      final vm = CommentsViewModel(
        deps.comments,
        1,
        deps.session,
        profiles: deps.profiles,
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CommentsPanel(
              model: vm,
              images: deps.images,
              onLogin: () {},
              showComposer: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final authorRect = tester.getRect(find.text('每日锐评家'));
      final moreRect = tester.getRect(find.byTooltip('评论操作'));
      final replyRect = tester.getRect(find.text('回复'));
      final likeRect = tester.getRect(find.byTooltip('点赞'));

      // More menu sits flush on the top-right of the author header row, aligned with Like
      expect((authorRect.center.dy - moreRect.center.dy).abs(), lessThan(6));
      expect(moreRect.left, greaterThan(340));
      expect((moreRect.right - likeRect.right).abs(), lessThan(2));
      // Reply sits on the left of the footer, Like sits flush on the far right
      expect(likeRect.left, greaterThan(replyRect.right + 30));
      expect(likeRect.right, closeTo(376, 1));
      expect((replyRect.center.dy - likeRect.center.dy).abs(), lessThan(6));
      // Inline nested reply preview rendered directly
      expect(find.textContaining('感谢分享！'), findsOneWidget);
      expect(find.text('共 2 条回复'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'parseLrc applies offsetMs and [offset] tags, merges duplicate-timestamp bilingual lines, and preserves >=10s interludes',
    () {
      const raw =
          '\uFEFF[offset:500]\r\n'
          '{"t":0,"c":[{"tx":"作词: "},{"tx":"Cloudrider"}]}\r\n'
          '[00:05.00]Could it be, all because of my lies\n'
          '[00:05.00]又或许，是谎言酿下大错\n'
          '[00:08.00]\n'
          '[00:10.00]Short gap ignores blank marker\n'
          '[00:13.00]\n'
          '[00:26.00]After long instrumental solo\n';
      final lines = ResourceDetailViewModel.parseLrc(raw, offsetMs: 1000);
      // Total offset = +1500ms
      expect(lines, hasLength(5));
      expect(lines[0].isCredit, isTrue);
      expect(lines[0].text, '作词: Cloudrider');
      expect(lines[0].time, const Duration(milliseconds: 1500));

      // Duplicate timestamp merged into one bilingual block
      expect(lines[1].time, const Duration(milliseconds: 6500));
      expect(lines[1].text, 'Could it be, all because of my lies\n又或许，是谎言酿下大错');

      // 2s blank marker at 00:08 before 00:10 was stripped
      expect(lines[2].text, 'Short gap ignores blank marker');
      expect(lines[2].time, const Duration(milliseconds: 11500));

      // 13s blank gap (00:13 -> 00:26) preserved as instrumental interlude
      expect(lines[3].isInterlude, isTrue);
      expect(lines[3].time, const Duration(milliseconds: 14500));
      expect(lines[4].text, 'After long instrumental solo');
    },
  );

  testWidgets(
    'MusicPlayerPanel centers wrapped multiline bilingual active lyric accurately mid-song without drift',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final player = _DanmakuStubPlayer()
        ..currentPosition = const Duration(minutes: 2, seconds: 31);

      final rawBuffer = StringBuffer();
      for (var i = 0; i < 32; i++) {
        final totalSec = i * 6;
        final mm = (totalSec ~/ 60).toString().padLeft(2, '0');
        final ss = (totalSec % 60).toString().padLeft(2, '0');
        rawBuffer.writeln(
          '[$mm:$ss.00]Line $i Could it be all because of my lies 又或许是谎言酿下大错第$i句双语长歌词',
        );
      }
      final lrc = ResourceDetailViewModel.parseLrc(rawBuffer.toString());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: MusicPlayerPanel(
              player: player,
              source: 'https://next.example/house.mp3',
              cover: '',
              trackTitle: 'House of Glass (2017)',
              artistLabel: 'Cloudrider驭霄',
              images: deps.images,
              lrcLines: lrc,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch from 封面 to 歌词 at 02:31 (line 25 of 32 multiline lyrics)
      await tester.tap(find.text('歌词'));
      await tester.pumpAndSettle();

      final stageRect = tester.getRect(
        find.byKey(const ValueKey('music-stage-lyrics-lrc')),
      );
      final activeTextFinder = find.byKey(
        const ValueKey('music-active-lyric-text'),
      );
      expect(activeTextFinder, findsOneWidget);
      expect(tester.widget<Text>(activeTextFinder).data, contains('Line 25'));
      final activeRect = tester.getRect(activeTextFinder);
      // Active multiline lyric is centered inside the lyrics stage viewport
      expect((activeRect.center.dy - stageRect.center.dy).abs(), lessThan(10));
      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'RelatedResourceList renders duration/spec pills, 同作者 and cross-kind badges cleanly at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final deps = testDependencies();
        addTearDown(deps.dispose);
        Resource? opened;

        final items = [
          Resource(
            id: 201,
            title: '【合作动画】难以置信的小马12周年祭',
            cover: '',
            author: 'Cloudrider驭霄',
            authorId: 42,
            avatar: '',
            kind: ResourceKind.video,
            views: 669,
            likes: 28,
            comments: 5,
            durationMs: 271000,
          ),
          Resource(
            id: 202,
            title: '【同人画集】暮光城堡星夜插画集',
            cover: '',
            author: 'Wh1t3',
            authorId: 99,
            avatar: '',
            kind: ResourceKind.gallery,
            views: 12500,
            imageCount: 12,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: RelatedResourceList(
                  items: items,
                  images: deps.images,
                  currentAuthorId: 42,
                  currentKind: ResourceKind.music,
                  onOpen: (r) => opened = r,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('04:31'), findsOneWidget);
        expect(find.text('12P'), findsOneWidget);
        expect(find.text('同作者'), findsOneWidget);
        expect(find.text('图集'), findsOneWidget);
        expect(find.text('1.3万'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.textContaining('难以置信的小马12周年祭'));
        await tester.pumpAndSettle();
        expect(opened?.id, 201);
      },
    );
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'ResourceFeed masonry waterfall renders bespoke Video, Music, Gallery, Game and Literature cards cleanly at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 960);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final deps = testDependencies();
        addTearDown(deps.dispose);

        final mixedItems = [
          Resource(
            id: 301,
            title: '【手书动画】暮光星辰序曲',
            cover: '',
            author: 'TwilightStudio',
            authorId: 10,
            avatar: '',
            kind: ResourceKind.video,
            durationMs: 255000,
            tags: const ['动画', '同人'],
          ),
          Resource(
            id: 302,
            title: 'Reinvent · 重塑之声',
            cover: '',
            author: 'Wh1t3',
            authorId: 11,
            avatar: '',
            kind: ResourceKind.music,
            durationMs: 215000,
            music: const MusicInfo(
              albumArtist: 'PrinceWhateverer',
              albumTitle: 'Reinvent',
            ),
            tags: const ['摇滚'],
          ),
          Resource(
            id: 303,
            title: '星夜坎特洛特插画集',
            cover: '',
            author: 'AuroraArt',
            authorId: 12,
            avatar: '',
            kind: ResourceKind.gallery,
            imageCount: 9,
            coverAspectRatio: 0.78,
          ),
          Resource(
            id: 304,
            title: '小马谷奇遇记',
            cover: '',
            author: 'PonyDev',
            authorId: 13,
            avatar: '',
            kind: ResourceKind.game,
            excerpt: '横版像素解谜冒险',
            game: GameInfo(
              engine: 'Godot 4',
              platforms: const [GamePlatform.windows, GamePlatform.android],
            ),
          ),
          Resource(
            id: 305,
            title: '图书馆的冬夜来信',
            cover: '',
            author: '紫悦书屋',
            authorId: 14,
            avatar: '',
            kind: ResourceKind.article,
            excerpt: '当雪花落在橡木图书馆的窗台上，一封来自远方的信悄然抵达。',
            wordCount: 24000,
            readingMinutes: 35,
          ),
        ];

        final feedModel = PagedListViewModel<Resource>(
          (_) async => PageSlice(mixedItems, false),
          (item) => item.id,
        );
        addTearDown(feedModel.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ResourceFeed(
                model: feedModel,
                images: deps.images,
                onOpen: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('04:15'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('music-card-play-badge')),
          findsOneWidget,
        );
        expect(find.textContaining('PrinceWhateverer'), findsOneWidget);
        expect(find.text('9P'), findsOneWidget);

        await tester.drag(find.byType(CustomScrollView), const Offset(0, -480));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('game-card-spec-bar')),
          findsOneWidget,
        );
        expect(find.text('Godot 4'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('literature-card-sheet')),
          findsOneWidget,
        );
        expect(find.textContaining('2.4万字'), findsOneWidget);
        expect(find.textContaining('约35分'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Product evaluations sheet renders filter chips with counts, resets pagination, handles empty state and discards stale responses',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deps = testDependencies();
      addTearDown(deps.dispose);
      final repo = _FilterableEvaluationCommerce();
      const summary = ProductEvaluationSummary(
        total: 12,
        averageScore: 4.5,
        positive: 8,
        neutral: 2,
        negative: 0,
        withImages: 3,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showProductEvaluationsSheet(
                  context,
                  repository: repo,
                  productId: 99,
                  summary: summary,
                  initialItems: const [],
                  images: deps.images,
                ),
                child: const Text('打开评价'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开评价'));
      await tester.pumpAndSettle();

      // Five filter chips with counts from summary
      expect(find.text('全部 (12)'), findsOneWidget);
      expect(find.text('有图 (3)'), findsOneWidget);
      expect(find.text('好评 (8)'), findsOneWidget);
      expect(find.text('中评 (2)'), findsOneWidget);
      expect(find.text('差评 (0)'), findsOneWidget);
      expect(find.text('全部评价第一条'), findsOneWidget);
      expect(repo.calls, [(page: 1, filter: ProductEvaluationFilter.all)]);

      // Scroll down to trigger page 2 load
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('全部评价第二页'), findsOneWidget);
      expect(repo.calls.last, (page: 2, filter: ProductEvaluationFilter.all));

      // Switch to 有图 chip: resets pagination to page 1 and loads filtered items
      await tester.tap(
        find.byKey(const ValueKey('evaluation-filter-with_images')),
      );
      await tester.pumpAndSettle();
      expect(repo.calls.last, (
        page: 1,
        filter: ProductEvaluationFilter.withImages,
      ));
      expect(find.text('有图返图评价'), findsOneWidget);
      expect(find.text('全部评价第二页'), findsNothing);

      // Switch to 差评 chip: shows filtered empty state
      final negativeChip = find.byKey(
        const ValueKey('evaluation-filter-negative'),
      );
      await tester.ensureVisible(negativeChip);
      await tester.tap(negativeChip);
      await tester.pumpAndSettle();
      expect(repo.calls.last, (
        page: 1,
        filter: ProductEvaluationFilter.negative,
      ));
      expect(find.text('暂无差评评价'), findsOneWidget);

      // Rapid chip switching: stale response for 好评 resolves after 中评 and is discarded
      final positiveCompleter = Completer<PageSlice<ProductEvaluationItem>>();
      final neutralCompleter = Completer<PageSlice<ProductEvaluationItem>>();
      repo.pending[ProductEvaluationFilter.positive] = positiveCompleter;
      repo.pending[ProductEvaluationFilter.neutral] = neutralCompleter;

      final positiveChip = find.byKey(
        const ValueKey('evaluation-filter-positive'),
      );
      await tester.ensureVisible(positiveChip);
      await tester.tap(positiveChip);
      await tester.pump();

      final neutralChip = find.byKey(
        const ValueKey('evaluation-filter-neutral'),
      );
      await tester.ensureVisible(neutralChip);
      await tester.tap(neutralChip);
      await tester.pump();

      neutralCompleter.complete(
        PageSlice([
          ProductEvaluationItem(id: 301, score: 3, content: '最新中评内容'),
        ], false),
      );
      await tester.pumpAndSettle();
      expect(find.text('最新中评内容'), findsOneWidget);

      positiveCompleter.complete(
        PageSlice([
          ProductEvaluationItem(id: 201, score: 5, content: '过期的好评内容'),
        ], false),
      );
      await tester.pumpAndSettle();
      expect(find.text('最新中评内容'), findsOneWidget);
      expect(find.text('过期的好评内容'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Product evaluations sheet omits counts on filter chips when summary is null',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);
      final repo = _FilterableEvaluationCommerce();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showProductEvaluationsSheet(
                  context,
                  repository: repo,
                  productId: 99,
                  summary: null,
                  initialItems: const [],
                  images: deps.images,
                ),
                child: const Text('打开无汇总评价'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开无汇总评价'));
      await tester.pumpAndSettle();

      expect(find.text('全部'), findsOneWidget);
      expect(find.text('有图'), findsOneWidget);
      expect(find.text('好评'), findsOneWidget);
      expect(find.text('中评'), findsOneWidget);
      expect(find.text('差评'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _NestedPreviewComments extends DemoCommentRepository {
  @override
  Future<PageSlice<Comment>> page(
    int postId,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async => PageSlice([
    Comment(
      10,
      '每日锐评家',
      '',
      '编曲很有层次感',
      '2024-05-18 23:48',
      authorId: 99,
      authorLevel: 3,
      likes: 6,
      remainingReplies: 1,
      children: [Comment(11, '云宝', '', '感谢分享！', '2024-05-19', parentId: 10)],
    ),
  ], false);
}

class _DiscountedProductCommerce extends DemoCommerceRepository {
  static final sampleProduct = StorefrontProduct(
    id: 99,
    title: 'FoE系列挂件',
    subtitle: '由夜流工作室赞助的一批精美小挂件',
    coverUrl: 'asset:assets/demo/wonderbolt.webp',
    imageUrls: const ['asset:assets/demo/wonderbolt.webp'],
    merchantId: 7,
    merchantName: '夜流的小铺',
    minPricePoints: 2000,
    originalPoints: 4000,
    discount: const ProductDiscount(rate: '0.5', name: '马聚特惠'),
    skus: const [
      ProductSku(
        id: 101,
        displayName: 'PP小型挂饰',
        imageUrl: 'asset:assets/demo/wonderbolt.webp',
        pricePoints: 2000,
        regularPricePoints: 4000,
        stockQuantity: 8,
        acceptsPoints: true,
      ),
      ProductSku(
        id: 102,
        displayName: 'TS小型挂饰',
        imageUrl: 'asset:assets/demo/gallery.webp',
        pricePoints: 2000,
        regularPricePoints: 4000,
        stockQuantity: 5,
        acceptsPoints: true,
      ),
      ProductSku(
        id: 103,
        displayName: 'AJ小型挂饰',
        pricePoints: 2000,
        regularPricePoints: 4000,
        stockQuantity: 0,
        acceptsPoints: true,
      ),
    ],
  );

  @override
  Future<StorefrontProduct> productDetail(int productId) async => sampleProduct;

  @override
  Future<StorefrontShop?> shopProfile(int merchantId) async =>
      const StorefrontShop(id: 7, displayName: '夜流的小铺', summary: '专注同人挂饰与徽章手作');

  @override
  Future<ProductEvaluationSummary> evaluationSummary(int productId) async =>
      const ProductEvaluationSummary(total: 5, averageScore: 5.0, positive: 5);

  @override
  Future<List<ProductEvaluationItem>> topEvaluations(int productId) async => [
    ProductEvaluationItem(
      id: 1,
      score: 5,
      authorName: '暮光闪闪',
      content: '亚克力很通透！',
      skuName: 'PP小型挂饰',
      replyContent: '感谢返图支持！',
    ),
  ];

  @override
  Future<PageSlice<ProductEvaluationItem>> evaluations(
    int productId,
    int page, {
    ProductEvaluationFilter filter = ProductEvaluationFilter.all,
  }) async => PageSlice(await topEvaluations(productId), false);
}

class _FilterableEvaluationCommerce extends DemoCommerceRepository {
  final List<({int page, ProductEvaluationFilter filter})> calls = [];
  final Map<
    ProductEvaluationFilter,
    Completer<PageSlice<ProductEvaluationItem>>
  >
  pending = {};

  @override
  Future<PageSlice<ProductEvaluationItem>> evaluations(
    int productId,
    int page, {
    ProductEvaluationFilter filter = ProductEvaluationFilter.all,
  }) async {
    calls.add((page: page, filter: filter));
    final completer = pending.remove(filter);
    if (completer != null) return completer.future;
    if (filter == ProductEvaluationFilter.all) {
      if (page == 1) {
        return PageSlice(
          List.generate(
            8,
            (i) => ProductEvaluationItem(
              id: i + 1,
              score: 5,
              content: i == 0 ? '全部评价第一条' : '全部评价第${i + 1}条',
            ),
          ),
          true,
        );
      }
      return PageSlice([
        ProductEvaluationItem(id: 99, score: 5, content: '全部评价第二页'),
      ], false);
    }
    if (filter == ProductEvaluationFilter.withImages) {
      return PageSlice([
        ProductEvaluationItem(
          id: 201,
          score: 5,
          content: '有图返图评价',
          imageUrls: const ['asset:assets/demo/wonderbolt.webp'],
        ),
      ], false);
    }
    if (filter == ProductEvaluationFilter.negative) {
      return PageSlice(const [], false);
    }
    return PageSlice([
      ProductEvaluationItem(id: 301, score: 4, content: '${filter.label}评价内容'),
    ], false);
  }
}
