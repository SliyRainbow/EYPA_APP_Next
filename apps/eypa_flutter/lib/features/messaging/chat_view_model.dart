import 'dart:async';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/message_summary.dart';
import '../../domain/models/message_event.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/repositories/message_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/models/message_content.dart';

// `avatar` is the public constructor option and `_avatar` is mutable state
// that is refreshed from the profile repository.
// ignore_for_file: prefer_initializing_formals

class ChatViewModel extends SessionViewModel {
  ChatViewModel(
    this.repository,
    this.userId,
    Session session, {
    this.profiles,
    String avatar = '',
  }) : _avatar = avatar,
       super(session) {
    messages = PagedListViewModel(_loadMessages, (item) => item.id);
    final realtime = repository;
    if (realtime is RealtimeMessageRepository) {
      connectionState = realtime.connectionState;
      _subscription = realtime.events.listen(_onEvent);
    }
  }
  final MessageRepository repository;
  final int userId;
  final ProfileRepository? profiles;
  String _avatar;
  String get avatar => identityInvalid ? '' : _avatar;
  List<SmileyCategory> get smileys {
    final value = repository;
    return value is MessageSmileyRepository ? value.smileys : const [];
  }

  Future<void> _loadAvatar() async {
    final source = profiles;
    if (source == null || _avatar.isNotEmpty) return;
    final request = revision;
    try {
      final peer = await source.get(userId);
      if (disposed || request != revision || peer.id != userId) return;
      _avatar = peer.avatar;
      notifyListeners();
    } catch (_) {
      /* The avatar placeholder remains available offline. */
    }
  }

  late final PagedListViewModel<ChatMessage> messages;
  StreamSubscription<MessageEvent>? _subscription;
  final _live = <int, ChatMessage>{}, _readIds = <int>{};
  int _readThrough = 0;
  bool _active = false,
      _initialized = false,
      _initializing = false,
      _syncing = false,
      _needsSync = false,
      _marking = false;
  MessageConnectionState connectionState = MessageConnectionState.disconnected;
  bool sending = false, identityInvalid = false;
  String? error;

  ChatMessage _withRead(ChatMessage message) =>
      message.isMe &&
          (_readIds.contains(message.id) || message.id <= _readThrough)
      ? message.read
      : message;

  Future<PageSlice<ChatMessage>> _loadMessages(int page) async {
    final request = revision;
    final result = await repository.conversation(userId, page);
    if (disposed || request != revision) return result;
    final rows = {
      for (final message in result.items) message.id: _withRead(message),
    };
    if (page == 1) {
      final oldest = rows.isEmpty
          ? 0
          : rows.keys.reduce((a, b) => a < b ? a : b);
      for (final message in _live.values) {
        if (message.id >= oldest) {
          final latest = _withRead(message);
          rows[message.id] = rows[message.id]?.isRead == true
              ? latest.read
              : latest;
        }
      }
    }
    final sorted = rows.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    return PageSlice(sorted, result.hasMore);
  }

  void setActive(bool value) {
    if (disposed || identityInvalid || _active == value) return;
    _active = value;
    if (value && _initialized) unawaited(_markRead());
  }

  void _upsert(ChatMessage message) {
    var updated = _withRead(message);
    final previous = messages.items
        .where((item) => item.id == message.id)
        .firstOrNull;
    if (previous?.isRead == true) updated = updated.read;
    _live[updated.id] = updated;
    if (_live.length > 128) _live.remove(_live.keys.first);
    messages.prepend(updated, compare: (a, b) => b.id.compareTo(a.id));
  }

  void _onEvent(MessageEvent event) {
    if (disposed || identityInvalid || !isLoggedIn) return;
    switch (event) {
      case MessageArrived(:final userId, :final message):
        if (userId != this.userId) return;
        _upsert(message);
        final realtime = repository;
        if (_active && !message.isMe && realtime is RealtimeMessageRepository) {
          realtime.acknowledge(message.id, userId: userId);
        }
      case MessagesRead(:final ids, :final userId, :final throughId):
        if (userId != null && userId != this.userId) return;
        _readIds.addAll(ids);
        while (_readIds.length > 4096) {
          _readIds.remove(_readIds.first);
        }
        if (throughId != null && throughId > _readThrough) {
          _readThrough = throughId;
        }
        messages.updateItems(_withRead);
        _live.updateAll((_, value) => _withRead(value));
      case MessageConnectionChanged(:final state):
        connectionState = state;
        notifyListeners();
        if (state == MessageConnectionState.connected) {
          unawaited(_synchronize());
        }
      case ConversationRead() || NotificationArrived():
        break;
    }
  }

  bool get initialized => _initialized;

  Future<void> initialize() async {
    if (_initialized || _initializing || disposed || identityInvalid) return;
    _initializing = true;
    unawaited(_loadAvatar());
    final request = revision;
    await (messages.hasMore ? messages.loadNext() : messages.refresh());
    _initializing = false;
    if (disposed ||
        request != revision ||
        !isLoggedIn ||
        messages.error != null) {
      return;
    }
    _initialized = true;
    await _markRead();
    if (_needsSync) await _synchronize();
  }

  Future<void> _synchronize() async {
    if (disposed || identityInvalid || !isLoggedIn) return;
    if (!_initialized) {
      if (_initializing) {
        _needsSync = true;
      } else {
        _needsSync = false;
        await initialize();
      }
      return;
    }
    if (_syncing) {
      _needsSync = true;
      return;
    }
    final request = revision;
    _syncing = true;
    try {
      do {
        _needsSync = false;
        await messages.refresh();
        if (disposed || request != revision) return;
        if (messages.error == null) await _markRead();
      } while (_needsSync && !disposed && request == revision);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _markRead() async {
    if (!_active || _marking || disposed || identityInvalid || !isLoggedIn) {
      return;
    }
    final request = revision;
    final reader = repository;
    if (reader is ConversationReadRepository) {
      _marking = true;
      try {
        await reader.markConversationRead(userId);
        if (!disposed && request == revision && error == '消息已加载，但未能更新已读状态') {
          error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!disposed && request == revision) {
          error = '消息已加载，但未能更新已读状态';
          notifyListeners();
        }
      } finally {
        _marking = false;
      }
    }
  }

  Future<bool> send(String text) async {
    if (sending || disposed || identityInvalid || text.trim().isEmpty) {
      return false;
    }
    if (!isLoggedIn) {
      error = '请先登录';
      notifyListeners();
      return false;
    }
    final request = revision;
    sending = true;
    error = null;
    notifyListeners();
    try {
      final message = await repository.send(userId, text.trim());
      if (disposed || request != revision) return false;
      _upsert(message);
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '发送消息失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        sending = false;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    identityInvalid = true;
    _active = false;
    _avatar = '';
    _live.clear();
    _readIds.clear();
    _readThrough = 0;
    messages.reset();
    sending = false;
    error = '登录状态已改变，请返回后重新打开对话';
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    messages.dispose();
    super.dispose();
  }
}
