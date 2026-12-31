import 'dart:async';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/message_summary.dart';
import '../../domain/models/message_event.dart';
import '../../domain/repositories/message_repository.dart';

class MessagesViewModel extends SessionViewModel {
  MessagesViewModel(this.repository, Session session) : super(session) {
    conversations = PagedListViewModel(
      (page) => repository.page(page, private: true),
      (item) => item.id,
    );
    notices = PagedListViewModel(
      (page) => repository.page(page, private: false, folder: folder),
      (item) => item.id,
    );
    final realtime = repository;
    if (realtime is RealtimeMessageRepository) {
      _subscription = realtime.events.listen(_onEvent);
    }
    if (isLoggedIn) {
      unawaited(refreshUnreadCounts());
    }
  }
  StreamSubscription<MessageEvent>? _subscription;
  Timer? _refreshTimer;
  bool _refreshing = false, _needsRefresh = false;

  MessageUnreadCounts unreadCounts = const MessageUnreadCounts();
  int get unreadPrivateCount => unreadCounts.privateMessages;
  int get unreadNoticeCount => unreadCounts.notifications;
  int get totalUnread => unreadCounts.total;
  int unreadCountForFolder(MessageFolder value) =>
      unreadCounts.countForFolder(value);

  NotificationPreferences notificationPreferences =
      const NotificationPreferences();
  bool preferencesLoaded = false;
  bool loadingPreferences = false;
  bool savingPreferences = false;
  String? preferencesError;

  Future<void>? _badgeRefresh;
  bool _badgeDirty = false;
  Future<void> refreshUnreadCounts() {
    final counter = repository;
    if (disposed || !isLoggedIn || counter is! UnreadMessageCountRepository) {
      return Future.value();
    }
    final active = _badgeRefresh;
    if (active != null) {
      _badgeDirty = true;
      return active;
    }
    final token = revision;
    return _badgeRefresh = _readCounts(counter, token);
  }

  Future<void> _readCounts(
    UnreadMessageCountRepository counter,
    int token,
  ) async {
    try {
      do {
        _badgeDirty = false;
        try {
          final counts = await counter.fetchUnreadCounts();
          if (disposed || token != revision) return;
          if (_badgeDirty) continue;
          if (unreadCounts != counts) {
            unreadCounts = counts;
            notifyListeners();
          }
        } catch (_) {
          // Keep the last good badge while offline.
        }
      } while (!disposed && token == revision && _badgeDirty);
    } finally {
      if (token == revision) _badgeRefresh = null;
    }
  }

  void _onEvent(MessageEvent event) {
    if (disposed || !isLoggedIn) return;
    switch (event) {
      case MessageArrived(:final userId, :final message):
        final formatter = repository;
        final formattedText = formatter is MessageSmileyRepository
            ? formatter.messagePreview(message.text)
            : message.text;
        final preview = message.hasImage
            ? (formattedText.isEmpty ? '[图片]' : '[图片] $formattedText')
            : formattedText;
        final previous = conversations.items
            .where((item) => item.targetId == userId)
            .firstOrNull;
        if (!message.isMe) {
          unreadCounts = unreadCounts.copyWith(
            privateMessages: unreadCounts.privateMessages + 1,
          );
          notifyListeners();
        }
        if (conversations.started) {
          conversations.prepend(
            MessageSummary(
              '$userId',
              previous?.title ?? '用户 $userId',
              preview,
              message.date,
              avatar: previous?.avatar ?? '',
              targetId: userId,
              unread: !message.isMe || (previous?.unread ?? false),
            ),
          );
          _scheduleRefresh();
        }
        unawaited(refreshUnreadCounts());
      case MessageRecalled(:final userId, :final message):
        if (conversations.started) {
          final recallText = message.isMe ? '你撤回了一条消息' : '对方撤回了一条消息';
          conversations.updateItems(
            (item) => item.targetId == userId
                ? MessageSummary(
                    item.id,
                    item.title,
                    recallText,
                    item.date,
                    avatar: item.avatar,
                    targetId: item.targetId,
                    targetKind: item.targetKind,
                    targetSection: item.targetSection,
                    unread: item.unread,
                    contentHtml: item.contentHtml,
                  )
                : item,
          );
          _scheduleRefresh();
        }
        unawaited(refreshUnreadCounts());
      case NotificationArrived(:final notification):
        if (notification.unread) {
          unreadCounts = unreadCounts.copyWith(
            notifications: unreadCounts.notifications + 1,
          );
          notifyListeners();
        }
        if (notices.started && folder == MessageFolder.all) {
          notices.prepend(notification);
        }
        unawaited(refreshUnreadCounts());
      case ConversationRead(:final userId):
        conversations.updateItems(
          (item) => item.targetId == userId && item.unread
              ? MessageSummary(
                  item.id,
                  item.title,
                  item.body,
                  item.date,
                  avatar: item.avatar,
                  targetId: item.targetId,
                  targetKind: item.targetKind,
                  contentHtml: item.contentHtml,
                )
              : item,
        );
        unawaited(refreshUnreadCounts());
      case MessageConnectionChanged(:final state):
        if (state == MessageConnectionState.connected) {
          if (conversations.started) _scheduleRefresh();
          unawaited(refreshUnreadCounts());
        }
      case MessagesRead():
        break;
    }
  }

  void _scheduleRefresh() {
    _needsRefresh = true;
    if (_refreshing || _refreshTimer != null) return;
    _refreshTimer = Timer(const Duration(milliseconds: 250), () {
      _refreshTimer = null;
      unawaited(_refreshConversations());
    });
  }

  Future<void> _refreshConversations() async {
    if (disposed || !isLoggedIn || _refreshing) return;
    _refreshing = true;
    final request = revision;
    try {
      do {
        _needsRefresh = false;
        await conversations.refresh();
      } while (_needsRefresh && !disposed && request == revision);
    } finally {
      _refreshing = false;
    }
  }

  final MessageRepository repository;
  bool get canFilterNotifications =>
      repository is! MessageCapabilities ||
      (repository as MessageCapabilities).canFilterNotifications;
  bool get canHideConversation => repository is ConversationHideRepository;
  late final PagedListViewModel<MessageSummary> conversations, notices;
  MessageFolder folder = MessageFolder.all;
  bool privateSelected = true, marking = false;
  String? error;
  PagedListViewModel<MessageSummary> get selected =>
      privateSelected ? conversations : notices;
  void selectPrivate(bool value) {
    if (value == privateSelected) return;
    privateSelected = value;
    notifyListeners();
  }

  void selectFolder(MessageFolder value) {
    if (folder == value) return;
    folder = value;
    notices.refresh(discard: true);
    notifyListeners();
  }

  void removeConversationLocally(MessageSummary summary) {
    if (disposed) return;
    conversations.remove(summary.id);
    unawaited(refreshUnreadCounts());
  }

  Future<bool> hideConversation(
    MessageSummary summary, {
    bool removeLocally = true,
  }) async {
    final otherUserId = summary.targetId;
    final hider = repository;
    if (disposed ||
        !isLoggedIn ||
        otherUserId == null ||
        otherUserId <= 0 ||
        hider is! ConversationHideRepository) {
      return false;
    }
    final request = revision;
    error = null;
    try {
      await hider.hideConversation(otherUserId);
      if (disposed || request != revision) return false;
      if (removeLocally) {
        conversations.remove(summary.id);
      }
      unawaited(refreshUnreadCounts());
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '隐藏会话失败，请稍后重试');
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> loadNotificationPreferences({bool force = false}) async {
    if (disposed || !isLoggedIn || loadingPreferences) return;
    if (preferencesLoaded && !force) return;
    final request = revision;
    loadingPreferences = true;
    preferencesError = null;
    notifyListeners();
    try {
      final loaded = await repository.fetchNotificationPreferences();
      if (disposed || request != revision) return;
      notificationPreferences = loaded;
      preferencesLoaded = true;
    } catch (exception) {
      if (!disposed && request == revision) {
        preferencesError = formatUserError(
          exception,
          fallback: '加载通知偏好失败，请稍后重试',
        );
      }
    } finally {
      if (!disposed && request == revision) {
        loadingPreferences = false;
        notifyListeners();
      }
    }
  }

  Future<bool> updateNotificationPreferences(
    NotificationPreferences next,
  ) async {
    if (disposed || !isLoggedIn || savingPreferences) return false;
    final request = revision;
    final previous = notificationPreferences;
    savingPreferences = true;
    preferencesError = null;
    notificationPreferences = next;
    notifyListeners();
    try {
      final updated = await repository.updateNotificationPreferences(next);
      if (disposed || request != revision) return false;
      notificationPreferences = updated;
      preferencesLoaded = true;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        notificationPreferences = previous;
        preferencesError = formatUserError(
          exception,
          fallback: '保存通知偏好失败，请稍后重试',
        );
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        savingPreferences = false;
        notifyListeners();
      }
    }
  }

  MessageUnreadCounts _optimisticMarkReadCounts(MessageFolder target) {
    int clampSub(int current, int delta) =>
        current > delta ? current - delta : 0;
    return switch (target) {
      MessageFolder.all => MessageUnreadCounts(
        privateMessages: unreadCounts.privateMessages,
      ),
      MessageFolder.system => unreadCounts.copyWith(
        notifications: clampSub(
          unreadCounts.notifications,
          unreadCounts.systemUnreadCount,
        ),
        systemUnreadCount: 0,
      ),
      MessageFolder.interactions => unreadCounts.copyWith(
        notifications: clampSub(
          unreadCounts.notifications,
          unreadCounts.interactionsUnreadCount,
        ),
        interactionsUnreadCount: 0,
        repliesUnreadCount: 0,
        mentionsUnreadCount: 0,
        likesUnreadCount: 0,
      ),
      MessageFolder.replies => unreadCounts.copyWith(
        notifications: clampSub(
          unreadCounts.notifications,
          unreadCounts.repliesUnreadCount,
        ),
        interactionsUnreadCount: clampSub(
          unreadCounts.interactionsUnreadCount,
          unreadCounts.repliesUnreadCount,
        ),
        repliesUnreadCount: 0,
      ),
      MessageFolder.mentions => unreadCounts.copyWith(
        notifications: clampSub(
          unreadCounts.notifications,
          unreadCounts.mentionsUnreadCount,
        ),
        interactionsUnreadCount: clampSub(
          unreadCounts.interactionsUnreadCount,
          unreadCounts.mentionsUnreadCount,
        ),
        mentionsUnreadCount: 0,
      ),
      MessageFolder.likes => unreadCounts.copyWith(
        notifications: clampSub(
          unreadCounts.notifications,
          unreadCounts.likesUnreadCount,
        ),
        interactionsUnreadCount: clampSub(
          unreadCounts.interactionsUnreadCount,
          unreadCounts.likesUnreadCount,
        ),
        likesUnreadCount: 0,
      ),
    };
  }

  Future<void> markRead({String? id}) async {
    if (marking || disposed) return;
    final request = revision;
    final targetFolder = folder;
    marking = true;
    error = null;
    notifyListeners();
    try {
      await repository.markRead(id: id, folder: targetFolder);
      if (disposed || request != revision) return;
      if (id == null) {
        unreadCounts = _optimisticMarkReadCounts(targetFolder);
      } else if (unreadCounts.notifications > 0) {
        unreadCounts = unreadCounts.copyWith(
          notifications: unreadCounts.notifications - 1,
        );
      }
      await notices.refresh();
      unawaited(refreshUnreadCounts());
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '标记已读失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        marking = false;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _needsRefresh = false;
    _badgeRefresh = null;
    _badgeDirty = false;
    unreadCounts = const MessageUnreadCounts();
    notificationPreferences = const NotificationPreferences();
    preferencesLoaded = false;
    loadingPreferences = false;
    savingPreferences = false;
    preferencesError = null;
    final wasStarted = conversations.started || notices.started;
    conversations.reset();
    notices.reset();
    marking = false;
    error = null;
    if (isLoggedIn) {
      unawaited(refreshUnreadCounts());
      if (wasStarted) selected.loadNext();
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    unawaited(_subscription?.cancel());
    conversations.dispose();
    notices.dispose();
    super.dispose();
  }
}
