import '../support/ui_dependencies.dart';
import 'package:eypa/features/comments/comment_editor.dart';
import 'package:eypa/features/comments/comments_view_model.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/features/playback/player_panel.dart';
import 'package:eypa/features/profile/profile_header.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:eypa/features/resources/resource_gallery_pager.dart';
import 'package:eypa/features/resources/gallery_screen.dart';
import 'package:eypa/features/resources/resource_author_bar.dart';
import 'package:eypa/features/comments/comments_panel.dart';
import 'package:eypa/features/messaging/message_list_tile.dart';
import 'package:eypa/features/messaging/messages_screen.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class ArticleResources extends DemoResourceRepository {
  @override
  Future<Resource> detail(int id) async => Resource(
    id: id,
    title: '阅读与分享：让喜欢的作品被更多人看到',
    cover: 'asset:assets/demo/gallery.webp',
    author: 'EYPA 社区',
    authorId: 1,
    avatar: 'asset:assets/demo/avatar.webp',
    kind: ResourceKind.article,
    date: '2026-09-20 17:46:58',
    views: 48,
    body:
        '<h2>作品介绍</h2><p>分享你喜欢的作品，以及它带给你的感受。</p>'
        '<p>来源：<a href="https://www.youtube.com/watch?v=example">https://www.youtube.com/watch?v=example</a></p>',
  );
}

class GalleryResources extends DemoResourceRepository {
  @override
  Future<Resource> detail(int id) async => Resource(
    id: id,
    title: '静谧时光',
    cover: '',
    author: 'EYPA 社区',
    authorId: 1,
    avatar: '',
    kind: ResourceKind.gallery,
    gallery: [
      'asset:assets/demo/gallery.webp',
      'asset:assets/demo/wonderbolt.webp',
    ],
    body: '<p>图片介绍</p>',
  );
}

void smallScreen(WidgetTester tester, {double scale = 1}) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

class PreviewPlayer extends PlaybackAdapter {
  int opens = 0, pauses = 0;
  String? source;
  bool _playing = false;
  @override
  bool get initialized => true;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => false;
  @override
  Duration get position => const Duration(seconds: 12);
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  double get aspectRatio => 16 / 9;
  @override
  String? get error => null;
  @override
  Future<void> open(String source) async {
    this.source = source;
    opens++;
  }

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauses++;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {}
  @override
  Widget surface() => const ColoredBox(color: Colors.blueGrey);
}

class CountingComments extends DemoCommentRepository {
  int reads = 0;
  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async {
    reads++;
    return PageSlice([Comment(90, '评论作者', '', '这是一条评论', '今天')], false);
  }
}

class CountingMessageLists extends PreviewMessages {
  int privateReads = 0, noticeReads = 0;
  @override
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.unread,
  }) async {
    if (private) {
      privateReads++;
    } else {
      noticeReads++;
    }
    return PageSlice(
      private
          ? [
              for (var index = 0; index < 25; index++)
                MessageSummary(
                  '$index',
                  '联系人 $index',
                  '这是一条用于列表测试的消息摘要',
                  '昨天',
                  targetId: index + 1,
                  unread: index == 0,
                ),
            ]
          : [const MessageSummary('notice', '社区通知', '通知内容', '今天')],
      false,
    );
  }
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('message tabs retain list position and adapt at scale $scale', (
      tester,
    ) async {
      smallScreen(tester, scale: scale);
      final lists = CountingMessageLists();
      final deps = testDependencies(messages: lists);
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('消息').last);
      await tester.pumpAndSettle();
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      expect(find.widgetWithText(Tab, '私信'), findsOneWidget);
      expect(find.widgetWithText(Tab, '通知'), findsOneWidget);
      expect(find.byType(MessageListTile), findsWidgets);
      expect(lists.privateReads, 1);
      expect(lists.noticeReads, 0);
      final scroll = find
          .descendant(
            of: find.byType(MessagesScreen),
            matching: find.byType(ListView),
          )
          .first;
      await tester.drag(scroll, const Offset(0, -220));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
      );
      final offset = scrollable.position.pixels;
      expect(offset, greaterThan(0));
      await tester.tap(find.widgetWithText(Tab, '通知'));
      await tester.pumpAndSettle();
      expect(find.text('社区通知'), findsOneWidget);
      expect(find.byTooltip('全部标为已读'), findsOneWidget);
      await tester.tap(find.widgetWithText(Tab, '私信'));
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, closeTo(offset, .1));
      expect(lists.privateReads, 1);
      expect(lists.noticeReads, 1);
      expect(find.byTooltip('全部标为已读'), findsNothing);
      await deps.session.logout();
      await tester.pumpAndSettle();
      expect(find.byType(MessageListTile), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'system gesture bar updates across root tabs, routes and theme changes',
    (tester) async {
      smallScreen(tester);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(() {
        tester.view.resetPadding();
        tester.view.resetViewPadding();
      });
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      expect(
        SystemChrome.latestStyle!.systemNavigationBarColor,
        Colors.transparent,
      );
      expect(
        SystemChrome.latestStyle!.systemNavigationBarIconBrightness,
        Brightness.dark,
      );
      deps.settings.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      await tester.tap(find.text('消息').last);
      await tester.pumpAndSettle();
      expect(
        SystemChrome.latestStyle!.systemNavigationBarColor,
        Colors.transparent,
      );
      expect(
        SystemChrome.latestStyle!.systemNavigationBarIconBrightness,
        Brightness.light,
      );
      await tester.tap(find.text('我的').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(
        SystemChrome.latestStyle!.systemNavigationBarColor,
        Colors.transparent,
      );
      expect(
        SystemChrome.latestStyle!.systemNavigationBarIconBrightness,
        Brightness.light,
      );
      expect(
        SystemChrome.latestStyle!.systemNavigationBarContrastEnforced,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'video gesture area follows the $themeMode page without losing its safe inset',
      (tester) async {
        smallScreen(tester);
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
        tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
        addTearDown(() {
          tester.view.resetPadding();
          tester.view.resetViewPadding();
        });
        final deps = testDependencies(playerFactory: PreviewPlayer.new);
        addTearDown(deps.dispose);
        await tester.pumpWidget(
          EypaApp(
            dependencies: deps,
            restoreSession: false,
            themeMode: themeMode,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('小马驹和朋友：梦游之行'));
        await tester.pumpAndSettle();
        final background = find.byKey(
          const ValueKey('resource-page-background'),
        );
        final theme = Theme.of(tester.element(background));
        expect(
          tester.widget<ColoredBox>(background).color,
          theme.colorScheme.surface,
        );
        expect(
          SystemChrome.latestStyle!.systemNavigationBarColor,
          Colors.transparent,
        );
        expect(
          SystemChrome.latestStyle!.systemNavigationBarIconBrightness,
          themeMode == ThemeMode.dark ? Brightness.light : Brightness.dark,
        );
        expect(
          SystemChrome.latestStyle!.statusBarIconBrightness,
          Brightness.light,
        );
        final overview = tester.getRect(
          find.byKey(const PageStorageKey('resource-overview')),
        );
        expect(overview.bottom, lessThanOrEqualTo(776));
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('gallery pager advances and opens the selected full-size image', (
    tester,
  ) async {
    smallScreen(tester);
    final deps = testDependencies(resources: GalleryResources());
    addTearDown(deps.dispose);
    await tester.pumpWidget(EypaApp(dependencies: deps, restoreSession: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小马驹和朋友：梦游之行'));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.byType(GalleryScreen), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets('video tabs keep playback alive and load inline comments once', (
    tester,
  ) async {
    smallScreen(tester);
    final player = PreviewPlayer();
    final comments = CountingComments();
    final deps = testDependencies(
      playerFactory: () => player,
      comments: comments,
    );
    addTearDown(deps.dispose);
    await deps.session.login('first', 'fixture-only');
    await tester.pumpWidget(EypaApp(dependencies: deps, restoreSession: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小马驹和朋友：梦游之行'));
    await tester.pumpAndSettle();
    final origin = tester.getRect(find.byType(PlayerPanel));
    expect(player.opens, 1);
    expect(comments.reads, 0);
    await tester.tap(find.widgetWithText(Tab, '评论'));
    await tester.pumpAndSettle();
    expect(find.byType(CommentsPanel), findsOneWidget);
    expect(find.text('这是一条评论'), findsOneWidget);
    expect(tester.getRect(find.byType(PlayerPanel)), origin);
    expect(player.opens, 1);
    expect(comments.reads, 1);
    await tester.tap(find.text('说点什么…'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byType(CommentEditor), findsOneWidget);
    expect(
      tester
          .getRect(find.byKey(const ValueKey('comment-composer-surface')))
          .bottom,
      500,
    );
    expect(
      tester.getRect(find.byType(PlayerPanel)).bottom,
      lessThanOrEqualTo(
        tester
            .getRect(find.byKey(const ValueKey('comment-composer-surface')))
            .top,
      ),
    );
    expect(player.opens, 1);
    await tester.tap(find.byTooltip('收起评论'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, '简介'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, '评论'));
    await tester.pumpAndSettle();
    expect(player.opens, 1);
    expect(comments.reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'expanded video introduction and episode switch preserve the player instance',
    (tester) async {
      smallScreen(tester, scale: 2);
      final player = PreviewPlayer();
      final deps = testDependencies(playerFactory: () => player);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('小马驹和朋友：梦游之行'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('展开简介'));
      await tester.pumpAndSettle();
      final episodes = find.textContaining('1/2 · 第一集');
      await tester.ensureVisible(episodes);
      await tester.pumpAndSettle();
      expect(find.byType(ResourceBody), findsOneWidget);
      await tester.tap(episodes);
      await tester.pumpAndSettle();
      await tester.tap(find.text('第二集'));
      await tester.pumpAndSettle();
      expect(player.opens, 2);
      expect(player.source, 'demo:journey-2');
      expect(tester.takeException(), isNull);
    },
  );
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'article places author and gallery before title at scale $scale',
      (tester) async {
        smallScreen(tester, scale: scale);
        final deps = testDependencies(resources: ArticleResources());
        addTearDown(deps.dispose);
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('小马驹和朋友：梦游之行'));
        await tester.pumpAndSettle();
        expect(find.byType(PlayerPanel), findsNothing);
        final author = tester.getTopLeft(find.byType(ResourceAuthorBar));
        final gallery = tester.getRect(find.byType(ResourceGalleryPager));
        final title = tester.getTopLeft(
          find.byKey(const ValueKey('resource-title')),
        );
        expect(author.dy, lessThan(gallery.top));
        expect(gallery.bottom, lessThan(title.dy));
        expect(find.text('简介'), findsNothing);
        expect(find.textContaining('17:46:58'), findsNothing);
        await tester.ensureVisible(find.byType(ResourceBody));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'an editor never displays the previous identity draft after logout',
    (tester) async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final model = CommentsViewModel(DemoCommentRepository(), 1, session);
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentEditor(
              model: model,
              identityGeneration: session.generation,
              editing: Comment(
                1,
                'author',
                '',
                'private draft',
                '',
                rawText: 'private draft',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('private draft'), findsOneWidget);
      await session.logout();
      await tester.pumpAndSettle();
      expect(find.text('private draft'), findsNothing);
      expect(find.text('登录状态已改变'), findsOneWidget);
    },
  );

  testWidgets(
    'account route validates and returns to shared favorites after a successful login',
    (tester) async {
      smallScreen(tester, scale: 2);
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('我的收藏'));
      await tester.tap(find.text('我的收藏'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, '账号登录');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(deps.session.isLoggedIn, isTrue);
      expect(find.text('还没有收藏的资源'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'profile cover, overlapping avatar and collections route at scale $scale',
      (tester) async {
        smallScreen(tester, scale: scale);
        final deps = testDependencies();
        addTearDown(deps.dispose);
        await deps.session.login('first', 'password');
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(
          bar.destinations.whereType<NavigationDestination>().map(
            (item) => item.label,
          ),
          ['首页', '社区', '商城', '消息', '我的'],
        );
        await tester.tap(find.text('我的').last);
        await tester.pumpAndSettle();
        final cover = tester.getRect(
          find.byKey(const ValueKey('profile-cover')),
        );
        final avatar = tester.getRect(
          find.byKey(const ValueKey('profile-avatar')),
        );
        expect(avatar.center.dy, closeTo(cover.bottom, .1));
        if (scale == 1) {
          // 40% of the 340 px card width (360 px phone minus 2 * 10 px margins).
          expect(cover.height, closeTo(136.0, .1));
        }
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(find.text('外观与关于'), findsNothing);
        expect(find.text('我的作品'), findsNothing);
        await tester.ensureVisible(find.text('我的收藏'));
        await tester.tap(find.text('我的收藏'));
        await tester.pumpAndSettle();
        expect(find.text('还没有收藏的资源'), findsOneWidget);
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.byType(ProfileHeader), findsOneWidget);
        await tester.ensureVisible(find.text('6 作品'));
        await tester.tap(find.text('6 作品'));
        await tester.pumpAndSettle();
        expect(find.text('EYPA 社区的作品'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'private chat clears rows and the unsent draft when an identity ends',
    (tester) async {
      smallScreen(tester, scale: 2);
      final deps = testDependencies();
      addTearDown(deps.dispose);
      await deps.session.login('first', 'password');
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('消息').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('测试联系人'));
      await tester.pumpAndSettle();
      expect(find.text('只有当前账号可见的内容'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '未发送的私人草稿');
      await deps.session.logout();
      await tester.pumpAndSettle();
      expect(find.text('只有当前账号可见的内容'), findsNothing);
      expect(find.text('未发送的私人草稿'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'changing Material theme while a detail is open does not recreate its player',
    (tester) async {
      var created = 0;
      final deps = testDependencies(onPlayerCreated: () => created++);
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('小马驹和朋友：梦游之行'));
      await tester.pumpAndSettle();
      expect(find.byType(PlayerPanel), findsOneWidget);
      expect(created, 1);
      deps.settings.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(created, 1);
      expect(find.byType(PlayerPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
