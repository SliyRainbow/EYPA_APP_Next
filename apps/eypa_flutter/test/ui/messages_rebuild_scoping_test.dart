import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eypa/app/app_shell.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/paged_list.dart';
import 'package:eypa/domain/models/message_event.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/features/messaging/messages_screen.dart';
import 'package:eypa/features/messaging/messages_view_model.dart';

import '../support/realtime_message_fixture.dart';
import '../support/ui_dependencies.dart';

class _ScopingTestMessageRepository extends RealtimeMessageFixture
    implements UnreadMessageCountRepository, MessageCapabilities {
  MessageUnreadCounts unreadCounts = const MessageUnreadCounts(
    privateMessages: 1,
    notifications: 2,
    systemUnreadCount: 1,
    interactionsUnreadCount: 1,
    repliesUnreadCount: 1,
  );
  NotificationPreferences preferences = const NotificationPreferences();

  @override
  bool get canFilterNotifications => true;

  @override
  Future<MessageUnreadCounts> fetchUnreadCounts() async => unreadCounts;

  @override
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.all,
  }) async {
    if (page > 1) return PageSlice([], false);
    if (private) {
      return PageSlice([
        const MessageSummary('dm-1', '测试联系人', '私信首条内容', '今天', targetId: 10),
      ], false);
    }
    return PageSlice([
      MessageSummary(
        'notice-${folder.apiValue}',
        '通知标题',
        '通知-${folder.apiValue}',
        '今天',
      ),
    ], false);
  }

  @override
  Future<NotificationPreferences> fetchNotificationPreferences() async =>
      preferences;

  @override
  Future<NotificationPreferences> updateNotificationPreferences(
    NotificationPreferences next,
  ) async {
    preferences = next;
    return next;
  }

  @override
  Future<void> markRead({
    String? id,
    MessageFolder folder = MessageFolder.all,
  }) async {}
}

void main() {
  test(
    'MessagesViewModel notifies only affected ValueListenable slices and disposes cleanly',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      addTearDown(session.dispose);
      await session.login('demo', 'secret');

      final repo = _ScopingTestMessageRepository();
      addTearDown(repo.dispose);

      final model = MessagesViewModel(repo, session);
      await pumpEventQueue();

      expect(model.totalUnreadListenable.value, 3);
      expect(model.unreadCountsListenable.value, repo.unreadCounts);
      expect(model.isLoggedInListenable.value, isTrue);
      expect(model.privateSelectedListenable.value, isTrue);

      var totalUnreadCount = 0;
      var unreadCountsCount = 0;
      var isLoggedInCount = 0;
      var privateSelectedCount = 0;
      var preferencesCount = 0;
      var appBarCount = 0;
      var noticeFilterCount = 0;
      var errorCount = 0;

      model.totalUnreadListenable.addListener(() => totalUnreadCount++);
      model.unreadCountsListenable.addListener(() => unreadCountsCount++);
      model.isLoggedInListenable.addListener(() => isLoggedInCount++);
      model.privateSelectedListenable.addListener(() => privateSelectedCount++);
      model.preferencesListenable.addListener(() => preferencesCount++);
      model.appBarStateListenable.addListener(() => appBarCount++);
      model.noticeFilterListenable.addListener(() => noticeFilterCount++);
      model.errorListenable.addListener(() => errorCount++);

      void resetCounters() {
        totalUnreadCount = 0;
        unreadCountsCount = 0;
        isLoggedInCount = 0;
        privateSelectedCount = 0;
        preferencesCount = 0;
        appBarCount = 0;
        noticeFilterCount = 0;
        errorCount = 0;
      }

      // 1. Preference load + toggle notifies ONLY preferencesListenable.
      await model.loadNotificationPreferences(force: true);
      await model.updateNotificationPreferences(
        const NotificationPreferences(muteReplies: true),
      );
      expect(preferencesCount, greaterThanOrEqualTo(2));
      expect(model.preferencesListenable.value.preferences.muteReplies, isTrue);
      expect(totalUnreadCount, 0);
      expect(unreadCountsCount, 0);
      expect(isLoggedInCount, 0);
      expect(privateSelectedCount, 0);
      expect(appBarCount, 0);
      expect(noticeFilterCount, 0);
      expect(errorCount, 0);

      // 2. Non-unread NotificationArrived & outgoing MessageArrived do not
      //    notify unread/header/preference/tab slices while still updating lists.
      await model.conversations.loadNext();
      await model.notices.loadNext();
      resetCounters();

      repo.emit(
        const NotificationArrived(
          MessageSummary('notice-read', '已读通知', '正文', '刚刚', unread: false),
        ),
      );
      repo.emit(
        const MessageArrived(
          10,
          ChatMessage(99, '我发的消息', '刚刚', isMe: true, isRead: true),
        ),
      );
      await pumpEventQueue();

      expect(model.notices.items.first.id, 'notice-read');
      expect(model.conversations.items.first.body, '我发的消息');
      expect(totalUnreadCount, 0);
      expect(unreadCountsCount, 0);
      expect(isLoggedInCount, 0);
      expect(privateSelectedCount, 0);
      expect(preferencesCount, 0);
      expect(appBarCount, 0);
      expect(noticeFilterCount, 0);
      expect(errorCount, 0);

      // 3. Unread NotificationArrived updates unread + notice filter slices only.
      resetCounters();
      repo.unreadCounts = repo.unreadCounts.copyWith(
        notifications: repo.unreadCounts.notifications + 1,
      );
      repo.emit(
        const NotificationArrived(
          MessageSummary('notice-unread', '未读通知', '正文', '刚刚', unread: true),
        ),
      );
      await pumpEventQueue();

      expect(model.totalUnreadListenable.value, 4);
      expect(totalUnreadCount, 1);
      expect(unreadCountsCount, 1);
      expect(noticeFilterCount, 1);
      expect(isLoggedInCount, 0);
      expect(privateSelectedCount, 0);
      expect(preferencesCount, 0);
      expect(appBarCount, 0);
      expect(errorCount, 0);

      // 4. Tab switch updates privateSelected + appBar only.
      resetCounters();
      model.selectPrivate(false);
      expect(privateSelectedCount, 1);
      expect(appBarCount, 1);
      expect(totalUnreadCount, 0);
      expect(unreadCountsCount, 0);
      expect(noticeFilterCount, 0);
      expect(preferencesCount, 0);

      // 5. Folder switch updates appBar + noticeFilter only.
      resetCounters();
      model.selectFolder(MessageFolder.replies);
      await pumpEventQueue();
      expect(appBarCount, 1);
      expect(noticeFilterCount, 1);
      expect(totalUnreadCount, 0);
      expect(unreadCountsCount, 0);
      expect(privateSelectedCount, 0);
      expect(preferencesCount, 0);

      // 6. Identity logout updates isLoggedIn and resets slices.
      resetCounters();
      await session.logout();
      await pumpEventQueue();
      expect(model.isLoggedInListenable.value, isFalse);
      expect(model.totalUnreadListenable.value, 0);
      expect(isLoggedInCount, 1);
      expect(totalUnreadCount, 1);
      expect(unreadCountsCount, 1);
      expect(appBarCount, 1);
      expect(preferencesCount, 1);

      model.dispose();
    },
  );

  testWidgets(
    'MessagesScreen does not rebuild PagedList subtrees on preference toggles or non-unread notifications',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final repo = _ScopingTestMessageRepository();
      final deps = testDependencies(messages: repo);
      addTearDown(deps.dispose);
      await deps.session.login('demo', 'secret');

      final model = MessagesViewModel(repo, deps.session);

      var privateListRebuilds = 0;
      var noticeListRebuilds = 0;
      final previousHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        final widget = element.widget;
        if (widget is PagedList<MessageSummary>) {
          if (widget.key == const PageStorageKey('private-messages')) {
            privateListRebuilds++;
          } else if (widget.key == const PageStorageKey('community-notices')) {
            noticeListRebuilds++;
          }
        }
        previousHook?.call(element, builtOnce);
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = previousHook;
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: MessagesScreen(
              model: model,
              images: deps.images,
              onLogin: () {},
              onConversation: (_) {},
              onNotice: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to 通知 tab so both PagedList subtrees are mounted in IndexedStack.
      await tester.tap(find.text('通知'));
      await tester.pumpAndSettle();

      expect(find.text('通知-all'), findsOneWidget);
      expect(find.byTooltip('全部标为已读'), findsOneWidget);
      expect(find.byTooltip('通知偏好设置'), findsOneWidget);

      // Reset rebuild counters once both lists are mounted.
      privateListRebuilds = 0;
      noticeListRebuilds = 0;
      var totalUnreadNotifications = 0;
      model.totalUnreadListenable.addListener(() => totalUnreadNotifications++);

      // 1. Open preferences sheet and toggle a mute switch.
      await tester.tap(find.byTooltip('通知偏好设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('静音回复通知'));
      await tester.pumpAndSettle();

      expect(model.notificationPreferences.muteReplies, isTrue);
      expect(privateListRebuilds, 0);
      expect(noticeListRebuilds, 0);
      expect(totalUnreadNotifications, 0);

      // Close the modal sheet.
      Navigator.of(tester.element(find.text('通知偏好设置'))).pop();
      await tester.pumpAndSettle();

      // 2. Non-unread notification updates notice items without rebuilding
      //    either outer PagedList widget or notifying totalUnreadListenable.
      privateListRebuilds = 0;
      noticeListRebuilds = 0;
      repo.emit(
        const NotificationArrived(
          MessageSummary(
            'notice-non-unread',
            '静默通知',
            '非未读通知内容',
            '刚刚',
            unread: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('静默通知'), findsOneWidget);
      expect(privateListRebuilds, 0);
      expect(noticeListRebuilds, 0);
      expect(totalUnreadNotifications, 0);

      // 3. Unread notification updates chip badge without rebuilding either
      //    outer PagedList widget.
      repo.unreadCounts = repo.unreadCounts.copyWith(notifications: 5);
      repo.emit(
        const NotificationArrived(
          MessageSummary(
            'notice-unread-new',
            '新未读通知',
            '未读通知内容',
            '刚刚',
            unread: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('新未读通知'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(privateListRebuilds, 0);
      expect(noticeListRebuilds, 0);
      expect(totalUnreadNotifications, greaterThanOrEqualTo(1));

      // 4. Switching back to 私信 keeps the private PagedList widget intact.
      privateListRebuilds = 0;
      await tester.tap(find.text('私信'));
      await tester.pumpAndSettle();
      expect(privateListRebuilds, 0);
      expect(find.text('测试联系人'), findsOneWidget);
    },
  );

  testWidgets('AppShell nav badge rebuilds only when totalUnread changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repo = _ScopingTestMessageRepository();
    final deps = testDependencies(messages: repo);
    addTearDown(deps.dispose);
    await deps.session.login('demo', 'secret');

    var navBadgeBuilderRebuilds = 0;
    final previousHook = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
      if (element.widget is ValueListenableBuilder<int>) {
        navBadgeBuilderRebuilds++;
      }
      previousHook?.call(element, builtOnce);
    };
    addTearDown(() {
      debugOnRebuildDirtyWidget = previousHook;
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(dependencies: deps),
      ),
    );
    await tester.pumpAndSettle();

    // Initial unread badge shows totalUnread == 3.
    final navBar = find.byType(NavigationBar);
    expect(
      find.descendant(of: navBar, matching: find.text('3')),
      findsOneWidget,
    );

    // Navigate to 消息 tab, then to 通知 tab.
    await tester.tap(find.descendant(of: navBar, matching: find.text('消息')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MessagesScreen),
        matching: find.text('通知'),
      ),
    );
    await tester.pumpAndSettle();

    // Reset counter now that we are on the Messages -> Notices screen.
    navBadgeBuilderRebuilds = 0;

    // 1. Toggle a notification preference -> nav badge must NOT rebuild.
    await tester.tap(find.byTooltip('通知偏好设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('静音点赞通知'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('通知偏好设置'))).pop();
    await tester.pumpAndSettle();
    expect(navBadgeBuilderRebuilds, 0);

    // 2. Switch notice folder -> nav badge must NOT rebuild.
    final repliesChip = find.widgetWithText(ChoiceChip, '回复');
    await tester.ensureVisible(repliesChip);
    await tester.pumpAndSettle();
    await tester.tap(repliesChip);
    await tester.pumpAndSettle();
    expect(find.text('通知-replies'), findsOneWidget);
    expect(navBadgeBuilderRebuilds, 0);

    // 3. Emit a non-unread notification -> nav badge must NOT rebuild.
    repo.emit(
      const NotificationArrived(
        MessageSummary('n-read-shell', '已读系统通知', '内容', '刚刚', unread: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(navBadgeBuilderRebuilds, 0);
    expect(
      find.descendant(of: navBar, matching: find.text('3')),
      findsOneWidget,
    );

    // 4. Emit an unread notification -> nav badge updates to 4.
    repo.unreadCounts = repo.unreadCounts.copyWith(notifications: 3);
    repo.emit(
      const NotificationArrived(
        MessageSummary('n-unread-shell', '未读系统通知', '内容', '刚刚', unread: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(navBadgeBuilderRebuilds, greaterThan(0));
    expect(
      find.descendant(of: navBar, matching: find.text('4')),
      findsOneWidget,
    );
  });
}
