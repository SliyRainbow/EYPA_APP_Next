import 'dart:async';
import 'dart:collection';
import 'package:eypa/app/app_router.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_commerce_repository.dart';
import 'package:eypa/data/next/next_community_repository.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/community/community_view_model.dart';
import 'package:http/http.dart' as http;
import 'package:eypa/data/next/next_video_room_gateway.dart';
import 'package:eypa/design_system/components/sliver_masonry_grid.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/features/mall/cart_checkout_screen.dart';
import 'package:eypa/features/messaging/messages_view_model.dart';
import 'package:eypa/features/resources/music_player_panel.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/platform/playback/video_player_adapter.dart';
import 'package:eypa/platform/playback/media_session_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    as vp;
import '../support/ui_dependencies.dart';
import '../support/next_fixture.dart';
import '../support/message_socket_fixture.dart';
import '../support/realtime_message_fixture.dart';
import '../ui/player_panel_test.dart' show TestPlayer;
import '../platform/video_player_adapter_test.dart'
    show PendingTransport, TestSource;

const quote = OrderQuote(
  merchantId: 1,
  cashPayable: true,
  pointsPayable: false,
  totalAmount: '12.00',
);

class Store extends DemoCommerceRepository {
  int cartReads = 0;
  final orderReads = <int>[];
  @override
  Future<List<CartItem>> cart() async {
    cartReads++;
    return [];
  }

  @override
  Future<List<OrderQuote>> quoteOrders({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
  }) async => [
    quote,
    const OrderQuote(
      merchantId: 2,
      cashPayable: true,
      pointsPayable: false,
      totalAmount: '12.00',
    ),
  ];
  @override
  Future<List<ShippingAddress>> addresses() async => [
    const ShippingAddress(
      id: 1,
      receiverName: 'sample',
      receiverPhone: '-',
      province: '-',
      city: '-',
      detail: 'fixture-address',
    ),
  ];
  @override
  Future<List<CheckoutReceipt>> checkout({
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    int? addressId,
    required List<OrderQuote> quotes,
  }) async => [
    for (final q in quotes)
      CheckoutReceipt(
        id: q.merchantId,
        orderNo: 'order-${q.merchantId}',
        merchantId: q.merchantId,
        status: OrderStatus.pendingPayment,
      ),
  ];
  @override
  Future<ShopOrder> orderDetail(int orderId) async {
    orderReads.add(orderId);
    return ShopOrder(
      id: orderId,
      orderNo: 'order-$orderId',
      merchantId: orderId,
      status: OrderStatus.pendingPayment,
    );
  }
}

class Counts extends RealtimeMessageFixture
    implements UnreadMessageCountRepository {
  final calls = <Completer<MessageUnreadCounts>>[];
  @override
  Future<MessageUnreadCounts> fetchUnreadCounts() {
    final c = Completer<MessageUnreadCounts>();
    calls.add(c);
    return c.future;
  }
}

class PlayerPlatform extends vp.VideoPlayerPlatform {
  final events = StreamController<vp.VideoEvent>.broadcast(sync: true);
  int releases = 0;
  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<int?> createWithOptions(vp.VideoCreationOptions options) async => 1;
  @override
  Stream<vp.VideoEvent> videoEventsFor(int playerId) => events.stream;
  @override
  Future<void> dispose(int playerId) async {
    releases++;
  }

  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  void initialize() => events.add(
    vp.VideoEvent(
      eventType: vp.VideoEventType.initialized,
      duration: const Duration(minutes: 5),
      size: const Size(512, 288),
    ),
  );
}

class Rows extends ListBase<LrcLine> {
  int reads = 0;
  final data = List.generate(
    300,
    (i) => LrcLine(Duration(seconds: i), 'fixture-$i'),
  );
  @override
  int get length => data.length;
  @override
  set length(int value) => throw UnsupportedError('fixed');
  @override
  LrcLine operator [](int index) {
    reads++;
    return data[index];
  }

  @override
  void operator []=(int index, LrcLine value) =>
      throw UnsupportedError('fixed');
}

void main() {
  testWidgets('R01 cart should load after returning from login', (t) async {
    final store = Store();
    final d = testDependencies(commerce: store);
    addTearDown(d.dispose);
    final router = AppRouter(d);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => router.cart(ctx),
            child: const Text('cart'),
          ),
        ),
      ),
    );
    await t.tap(find.text('cart'));
    await t.pumpAndSettle();
    await t.tap(find.text('登录'));
    await t.pumpAndSettle();
    await t.tap(find.text('账号登录'));
    await t.pumpAndSettle();
    expect(d.session.isLoggedIn, isTrue);
    expect(find.byType(CartScreen), findsOneWidget);
    expect(store.cartReads, 1);
  });
  testWidgets('R02 checkout must discard address when session ends', (t) async {
    final store = Store();
    final d = testDependencies(commerce: store);
    addTearDown(d.dispose);
    await d.session.authorize();
    await t.pumpWidget(
      MaterialApp(
        home: CheckoutScreen(
          repository: store,
          session: d.session,
          cartItemIds: const [1, 2],
          onOrderCreated: (_) {},
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('fixture-address'), findsOneWidget);
    await d.session.logout();
    await t.pumpAndSettle();
    final count = find.textContaining('fixture-address').evaluate().length;
    expect(count, 0);
  });
  testWidgets(
    'R03 two receipts should have two visible outcomes and preserve original page',
    (t) async {
      final store = Store();
      final d = testDependencies(commerce: store);
      addTearDown(d.dispose);
      await d.session.authorize();
      final router = AppRouter(d);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: TextButton(
                      onPressed: () =>
                          router.checkout(ctx, cartItemIds: [1, 2]),
                      child: const Text('origin'),
                    ),
                  ),
                ),
              ),
              child: const Text('home'),
            ),
          ),
        ),
      );
      await t.tap(find.text('home'));
      await t.pumpAndSettle();
      await t.tap(find.text('origin'));
      await t.pumpAndSettle();
      await t.tap(find.text('提交订单'));
      await t.pumpAndSettle();
      expect(store.orderReads, isEmpty);
      expect(find.textContaining('order-1'), findsOneWidget);
      await t.tap(find.textContaining('order-2'));
      await t.pumpAndSettle();
      expect(store.orderReads, [2]);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.textContaining('order-1'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('origin'), findsOneWidget);
    },
  );
  test(
    'R04 identical checkout retry after ambiguous timeout should retain its operation id',
    () async {
      final f = NextFixture((request) {
        throw TimeoutException('simulated response loss');
      });
      addTearDown(f.dispose);
      await f.session.authorize();
      final repo = NextCommerceRepository(f.client);
      for (var i = 0; i < 2; i++) {
        await expectLater(
          repo.checkout(
            items: [(skuId: 1, quantity: 1)],
            addressId: 1,
            quotes: [quote],
          ),
          throwsA(isA<Exception>()),
        );
      }
      expect(f.requests.length, 2);
      expect(f.requests.first.body, f.requests.last.body);
      final keys = f.requests
          .map((r) => r.headers['Idempotency-Key'])
          .whereType<String>()
          .toSet();
      expect(keys.length, 1);
    },
  );
  test('R05 unknown server status should disable order writes', () async {
    final f = NextFixture(
      (request) => {
        'id': '1',
        'merchantId': '2',
        'orderNo': 'mock',
        'status': 'FUTURE_STATUS',
        'lines': [
          {'id': '1', 'unitPriceAmount': '1.00', 'quantity': 1},
        ],
      },
    );
    addTearDown(f.dispose);
    await f.session.authorize();
    final order = await NextCommerceRepository(f.client).orderDetail(1);
    expect(order.canPay || order.canCancel, isFalse);
  });
  test(
    'R06 latest unread count must win if older request finishes late',
    () async {
      final counts = Counts();
      final d = testDependencies(messages: counts);
      addTearDown(d.dispose);
      await d.session.authorize();
      final vm = MessagesViewModel(counts, d.session);
      addTearDown(vm.dispose);
      counts.emit(
        const NotificationArrived(
          MessageSummary('1', 'title', 'body', 'today', unread: true),
        ),
      );
      await pumpEventQueue();
      expect(counts.calls, hasLength(1));
      counts.calls.first.complete(const MessageUnreadCounts());
      await pumpEventQueue();
      expect(counts.calls, hasLength(2));
      expect(vm.totalUnread, 1);
      counts.calls.last.complete(const MessageUnreadCounts(notifications: 1));
      await pumpEventQueue();
      expect(vm.totalUnread, 1);
    },
  );

  test(
    'R07 disposing during native init should promptly close the stream',
    () async {
      final d = testDependencies();
      addTearDown(d.dispose);
      final old = vp.VideoPlayerPlatform.instance;
      final platform = PlayerPlatform();
      vp.VideoPlayerPlatform.instance = platform;
      addTearDown(() {
        vp.VideoPlayerPlatform.instance = old;
      });
      final route = TestSource();
      final transport = PendingTransport()..ready.complete(route);
      final player = VideoPlayerAdapter(transport, d.session);
      final opening = player.open('fixture');
      await pumpEventQueue();
      expect(platform.events.hasListener, isTrue);
      player.dispose();
      await pumpEventQueue();
      final early = route.closed;
      expect(platform.releases, 1);
      platform.initialize();
      await opening.timeout(const Duration(seconds: 3));
      unawaited(platform.events.close());
      expect([early, route.closed], [true, true]);
    },
  );
  for (final music in [true, false]) {
    testWidgets(
      music
          ? 'R08 music should continue in the background'
          : 'video should still pause in the background',
      (t) async {
        final d = testDependencies();
        addTearDown(d.dispose);
        final old = vp.VideoPlayerPlatform.instance;
        final platform = PlayerPlatform();
        vp.VideoPlayerPlatform.instance = platform;
        addTearDown(() {
          vp.VideoPlayerPlatform.instance = old;
        });
        final transport = PendingTransport()..ready.complete(TestSource());
        final player = VideoPlayerAdapter(
          transport,
          d.session,
          backgroundAudio: music,
        );
        unawaited(player.open('fixture'));
        await t.pump();
        platform.initialize();
        await t.pump();
        expect(player.initialized, isTrue);
        await player.play();
        await t.pump();
        expect(player.playing, isTrue);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await t.pump();
        final playing = player.playing;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        player.dispose();
        await t.pump();
        unawaited(platform.events.close());
        expect(playing, music);
      },
    );
  }
  testWidgets(
    'R09 progress in the same line should not read all 300 lyrics rows',
    (t) async {
      final d = testDependencies();
      addTearDown(d.dispose);
      final player = TestPlayer();
      addTearDown(player.dispose);
      final rows = Rows();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MusicPlayerPanel(
              player: player,
              source: 'fixture',
              cover: '',
              trackTitle: 'fixture',
              artistLabel: 'fixture',
              images: d.images,
              lrcLines: rows,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('歌词'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('music-stage-lyrics-lrc')),
        findsOneWidget,
      );
      rows.reads = 0;
      await player.seek(const Duration(milliseconds: 100));
      await t.pump();
      expect(rows.reads, lessThan(20));
      await player.seek(const Duration(seconds: 280));
      await t.pumpAndSettle();
      expect(find.text('fixture-280'), findsOneWidget);
      await player.seek(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('fixture-1'), findsOneWidget);
    },
  );
  testWidgets(
    'R10 one jump into a deep grid should not mount the whole prefix',
    (t) async {
      var builds = 0;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverMasonryGrid.builder(
                crossAxisCount: 2,
                itemCount: 2000,
                itemBuilder: (_, i) {
                  builds++;
                  return SizedBox(key: ValueKey(i), height: 100);
                },
              ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      final start = builds;
      builds = 0;
      scroll.jumpTo(50000);
      await t.pump();
      expect(start, lessThan(60));
      expect(builds, lessThan(100));
      expect(
        t.getTopLeft(find.byKey(const ValueKey(1000))).dy,
        closeTo(0, 0.1),
      );
      scroll.jumpTo(49800);
      await t.pump();
      expect(t.getTopLeft(find.byKey(const ValueKey(996))).dy, closeTo(0, 0.1));
      scroll.jumpTo(0);
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const ValueKey(0))).dy, closeTo(0, 0.1));
    },
  );
  testWidgets('R11 a late room connection after timeout must close', (t) async {
    final f = NextFixture((_) => {});
    addTearDown(f.dispose);
    final socket = SocketFixture(autoReceipt: false);
    final connect = Completer<SocketFixture>();
    final room = NextVideoRoomGateway(
      f.client,
      connect: (_) => connect.future,
      timeout: const Duration(seconds: 1),
    ).connectEpisodeRoom(7);
    await t.pump(const Duration(seconds: 2));
    connect.complete(socket);
    await t.pump();
    room.dispose();
    await t.pump();
    final closed = socket.closed;
    if (!closed) unawaited(socket.close());
    expect(closed, isTrue);
  });
  test(
    'R12 favoriting a topic must not invalidate the next feed page',
    () async {
      final f = NextFixture((req) {
        if (req.method == 'PUT') return {'active': true, 'count': 1};
        final next = req.url.queryParameters['cursor'] == 'next';
        return cursorPage(
          [
            {'id': next ? '2' : '1', 'title': 'item'},
          ],
          more: !next,
          cursor: next ? null : 'next',
        );
      });
      addTearDown(f.dispose);
      await f.session.authorize();
      final repo = NextCommunityRepository(f.client);
      final vm = CommunityViewModel(repo, session: f.session);
      addTearDown(vm.dispose);
      await vm.loadNext();
      expect(vm.items.length, 1);
      expect(vm.hasMore, isTrue);
      await repo.setTopicFavorite(1, true);
      await vm.loadNext();
      expect(vm.items.length, 2);
    },
  );
  test(
    'R13 one danmaku delivered by both history and socket should display once',
    () async {
      final pending = Completer<Object>();
      final f = NextFixture(
        (req) => req.url.path.endsWith('watching')
            ? {'watching': 1}
            : pending.future,
      );
      addTearDown(f.dispose);
      final socket = SocketFixture(autoReceipt: false);
      final gateway = NextVideoRoomGateway(
        f.client,
        connect: (_) async => socket,
      );
      final video = Resource(
        id: 5,
        title: 'fixture',
        cover: '',
        author: '',
        authorId: 1,
        avatar: '',
        kind: ResourceKind.video,
        episodes: [Episode('test', 'fixture', id: 7)],
      );
      final vm = ResourceDetailViewModel(
        NextResourceRepository(f.client),
        video,
        f.session,
        profiles: DemoProfileRepository(),
        videoRoomGateway: gateway,
      );
      addTearDown(vm.dispose);
      final load = vm.loadEpisodeDanmaku();
      await pumpEventQueue();
      final event = {
        'episodeId': '7',
        'messageId': 'mock-id',
        'text': 'fixture',
        'time': 3.0,
        'mode': 0,
      };
      socket.message('dm-7', event);
      await pumpEventQueue();
      expect(vm.danmakuItems.length, 1);
      pending.complete(cursorPage([event]));
      await load;
      expect(vm.danmakuItems.length, 1);
      socket.message('dm-7', event);
      socket.message('dm-7', {...event, 'messageId': 'distinct-id'});
      await pumpEventQueue();
      expect(vm.danmakuItems.map((item) => item.messageId), [
        'mock-id',
        'distinct-id',
      ]);
    },
  );
  test(
    'R14 a 503 on collection status should not hide the fetched article',
    () async {
      var failing = true;
      final f = NextFixture((req) {
        if (req.url.path.endsWith('/status')) {
          if (req.url.path.contains('/collections/')) {
            if (failing) return http.Response('{}', 503);
            return {'collected': true};
          }
          return {'liked': false};
        }
        return nextCard(1);
      });
      addTearDown(f.dispose);
      await f.session.authorize();
      final video = Resource(
        id: 1,
        title: 'summary',
        cover: '',
        author: '',
        authorId: 1,
        avatar: '',
        kind: ResourceKind.video,
      );
      final vm = ResourceDetailViewModel(
        NextResourceRepository(f.client),
        video,
        f.session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(vm.dispose);
      await vm.load();
      await pumpEventQueue();
      expect(vm.error, isNull);
      expect(vm.reactionsFailed, isTrue);
      expect(await vm.toggleFavorite(), isFalse);
      expect(f.requests.every((r) => r.method == 'GET'), isTrue);
      failing = false;
      await vm.refreshReactions();
      expect(vm.reactionsReady, isTrue);
      expect(vm.favorited, isTrue);
      expect(
        f.requests.where((r) => r.url.path.endsWith('/articles/1')),
        hasLength(1),
      );
    },
  );
  testWidgets(
    'R15 a visible tall column must survive when the last column is short',
    (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const tall = ValueKey('visible-tall');
      await t.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverMasonryGrid.builder(
                crossAxisCount: 2,
                itemCount: 2,
                itemBuilder: (_, i) => i == 0
                    ? const SizedBox(key: tall, height: 1200)
                    : const SizedBox(height: 100),
              ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(tall), findsOneWidget);
      scroll.jumpTo(500);
      await t.pump();
      final found = find.byKey(tall).evaluate().length;
      expect(found, 1);
    },
  );

  testWidgets(
    'music is retained after pop, can be controlled, and stops on identity change',
    (t) async {
      final player = TestPlayer(playing: true);
      final d = testDependencies(playerFactory: () => player);
      addTearDown(d.dispose);
      await d.session.authorize();
      final router = AppRouter(d);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    router.resource(ctx, DemoResourceRepository.resources[2]),
                child: const Text('play'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('play'));
      await t.pumpAndSettle();
      expect(find.byType(MusicPlayerPanel), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(player.disposed, isFalse);
      expect(d.backgroundMusic.active, isTrue);
      d.backgroundMusic.toggle();
      await t.pump();
      expect(player.playing, isFalse);
      await d.session.logout();
      await t.pump();
      expect(player.disposed, isTrue);
      expect(d.backgroundMusic.active, isFalse);
    },
  );

  test(
    'new playback stops the previous music and switching tracks keeps ownership',
    () async {
      final d = testDependencies();
      addTearDown(d.dispose);
      final player = TestPlayer(playing: true);
      final other = TestPlayer();
      addTearDown(other.dispose);
      final music = d.backgroundMusic;
      final tracks = [
        Episode('one', 'fixture1', id: 5),
        Episode('two', 'fixture2', id: 6),
      ];
      expect(
        music.retain(
          player,
          const MediaSessionMetadata(
            assetId: '1:5',
            title: 'one',
            artist: 'artist',
          ),
          tracks,
          0,
        ),
        isTrue,
      );
      music.next();
      await pumpEventQueue();
      expect(music.title, 'two');
      expect(music.hasNext, isFalse);
      music.opening(player);
      expect(music.active, isTrue);
      music.opening(other);
      expect(music.active, isFalse);
      expect(player.disposed, isTrue);
    },
  );

  test(
    'rapid seeks coalesce danmaku requests and discard stale responses',
    () async {
      final pending = Completer<Object>();
      final windows = <Map<String, String>>[];
      final f = NextFixture((request) {
        if (request.url.path.endsWith('/watching')) {
          return http.Response('{}', 503);
        }
        windows.add(request.url.queryParameters);
        if (windows.length == 1) return pending.future;
        return cursorPage([
          {'messageId': 'after', 'time': 601.5, 'text': 'after seek'},
        ]);
      });
      addTearDown(f.dispose);
      final vm = ResourceDetailViewModel(
        NextResourceRepository(f.client),
        Resource(
          id: 5,
          title: 'test',
          cover: '',
          author: '',
          authorId: 1,
          avatar: '',
          kind: ResourceKind.video,
          episodes: [Episode('demo', 'fixture', id: 7)],
        ),
        f.session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(vm.dispose);
      final loading = vm.loadEpisodeDanmaku();
      await pumpEventQueue();
      vm.updateDanmakuPosition(const Duration(minutes: 4));
      vm.updateDanmakuPosition(const Duration(minutes: 10));
      pending.complete(
        cursorPage([
          {'messageId': 'before', 'time': 5, 'text': 'stale'},
        ]),
      );
      await loading;
      await pumpEventQueue();
      expect(windows, hasLength(2));
      expect(windows.first['fromMs'], '0');
      expect(int.parse(windows.last['fromMs']!), lessThanOrEqualTo(600000));
      expect(int.parse(windows.last['toMs']!), greaterThan(600000));
      expect(
        int.parse(windows.last['toMs']!) - int.parse(windows.last['fromMs']!),
        lessThanOrEqualTo(300000),
      );
      expect(vm.danmakuItems.single.messageId, 'after');
      vm.updateDanmakuPosition(const Duration(seconds: 601));
      await pumpEventQueue();
      expect(windows, hasLength(2));
    },
  );

  testWidgets(
    'a dropped room subscribes again once and stops retrying on dispose',
    (t) async {
      final f = NextFixture((_) => {});
      addTearDown(f.dispose);
      final sockets = <SocketFixture>[];
      final room = NextVideoRoomGateway(
        f.client,
        connect: (_) async {
          final socket = SocketFixture(autoReceipt: false);
          sockets.add(socket);
          return socket;
        },
      ).connectEpisodeRoom(7);
      addTearDown(room.dispose);
      await t.pump();
      unawaited(sockets.single.close());
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(sockets, hasLength(2));
      expect(
        sockets.last.frames.where((frame) => frame.startsWith('SUBSCRIBE')),
        hasLength(2),
      );
      room.dispose();
      await t.pump(const Duration(seconds: 31));
      expect(sockets, hasLength(2));
      expect(sockets.last.closed, isTrue);
    },
  );

  testWidgets(
    'variable grid keeps the visible range populated across deep jumps, relayout and append',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      Widget grid(int columns, int count) => MaterialApp(
        home: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverMasonryGrid.builder(
              crossAxisCount: columns,
              itemCount: count,
              mainAxisSpacing: 6,
              itemBuilder: (_, index) => SizedBox(
                key: ValueKey('row-$index'),
                height: (index % 5 + 1) * 50.0,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(grid(2, 1200));
      for (final offset in [
        800.0,
        2600.0,
        5000.0,
        20000.0,
        20200.0,
        19700.0,
        500.0,
        0.0,
      ]) {
        scroll.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find
              .byWidgetPredicate(
                (w) => w is SizedBox && w.key is ValueKey<String>,
              )
              .hitTestable(),
          findsWidgets,
        );
      }
      scroll.jumpTo(32000);
      await tester.pumpAndSettle();
      await tester.pumpWidget(grid(2, 1240));
      await tester.pumpWidget(grid(3, 1240));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('row-0'))).dy,
        closeTo(0, 0.1),
      );
    },
  );
}
