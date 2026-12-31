import 'dart:async';
import 'dart:math';
import '../../core/network/api_client.dart';
import '../../domain/models/message_event.dart';
import '../../domain/models/message_summary.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/message_repository.dart';
import 'next_client.dart';
import 'next_cursor_pager.dart';
import 'next_media_uploader.dart';
import 'next_message_connection.dart';
import 'next_response.dart';
import 'next_smilies.dart';
import 'next_smiley_catalog.dart';

class NextMessageRepository
    implements
        MessageRepository,
        MessageCapabilities,
        ConversationReadRepository,
        ConversationHideRepository,
        MessageMediaRepository,
        MessageRecallRepository,
        MessageSmileyRepository,
        UnreadMessageCountRepository,
        RealtimeMessageRepository {
  NextMessageRepository(
    this.client, {
    NextMessageConnection? connection,
    NextMediaUploader? uploader,
  }) : connection = connection ?? NextMessageConnection(client),
       _uploader = uploader ?? NextMediaUploader(client) {
    _subscription = this.connection.events.listen(_onEvent);
  }
  final NextClient client;
  final NextMessageConnection connection;
  final NextMediaUploader _uploader;
  @override
  List<SmileyCategory> get smileys => nextSmileyCategories;
  @override
  String messagePreview(String text) => nextMessagePreview(text);
  late final StreamSubscription<NextMessageEvent> _subscription;
  final _events =
      StreamController<({int owner, MessageEvent event})>.broadcast();
  final _latestMessageIds = <int, int>{};
  int _trackedGeneration = -1;
  bool _disposed = false;
  @override
  Stream<MessageEvent> get events => _events.stream
      .where((value) => !_disposed && value.owner == client.session.generation)
      .map((value) => value.event);
  @override
  MessageConnectionState get connectionState => connection.state;
  @override
  void setForeground(bool foreground) => connection.setForeground(foreground);

  void _syncGeneration() {
    if (_trackedGeneration == client.session.generation) return;
    _trackedGeneration = client.session.generation;
    _latestMessageIds.clear();
  }

  void _trackMessage(int peerId, int messageId) {
    _syncGeneration();
    final current = _latestMessageIds[peerId] ?? 0;
    if (messageId > current) {
      _latestMessageIds[peerId] = messageId;
      while (_latestMessageIds.length > 256) {
        _latestMessageIds.remove(_latestMessageIds.keys.first);
      }
    }
  }

  void _emit(MessageEvent event) {
    if (!_disposed) {
      _events.add((owner: client.session.generation, event: event));
    }
  }

  MessageSummary _decodeNotification(JsonMap value) {
    final payload = objectOrEmpty(value['payload']);
    final actorName = plainText(
      value['actorName'] ?? payload['actorName'],
    ).trim();
    final rawType = '${value['type'] ?? ''}'.trim().toUpperCase();
    final rawTargetType = '${value['targetType'] ?? ''}'.trim().toUpperCase();
    final rawLink = '${payload['link'] ?? ''}'.trim();
    final isModeration =
        rawLink == '/account/moderation' ||
        rawType.startsWith('MODERATION_') ||
        rawTargetType == 'REPORT' ||
        rawTargetType == 'SANCTION' ||
        rawTargetType == 'SANCTION_APPEAL';
    final targetKind = isModeration
        ? NotificationTargetKind.moderation
        : switch (rawTargetType) {
            'ARTICLE' => NotificationTargetKind.article,
            'TOPIC' => NotificationTargetKind.topic,
            'ORDER' => NotificationTargetKind.order,
            _ => NotificationTargetKind.none,
          };
    var targetSection = '${payload['section'] ?? ''}'.trim().toLowerCase();
    if (isModeration && targetSection.isEmpty) {
      if (rawType.startsWith('MODERATION_SANCTION_') ||
          rawType.startsWith('MODERATION_APPEAL_') ||
          rawTargetType == 'SANCTION' ||
          rawTargetType == 'SANCTION_APPEAL') {
        targetSection = 'sanctions';
      } else {
        targetSection = 'reports';
      }
    }
    final rawTargetId = value['targetId'];
    final parsedTargetId = rawTargetId == null
        ? null
        : int.tryParse('$rawTargetId');
    final subjectTitle = plainText(
      payload['topicTitle'] ?? payload['articleTitle'] ?? payload['title'],
    ).trim();
    final fallbackTitle = isModeration
        ? switch (rawType) {
            'MODERATION_REPORT_RESOLVED' ||
            'MODERATION_REPORT_DISMISSED' => '举报处理结果',
            'MODERATION_SANCTION_MUTED' => '禁言处罚通知',
            'MODERATION_SANCTION_UNMUTED' => '处罚解除通知',
            'MODERATION_APPEAL_APPROVED' ||
            'MODERATION_APPEAL_REJECTED' => '处罚申诉结果',
            _ => '社区治理通知',
          }
        : '社区通知';
    final title = subjectTitle.isNotEmpty
        ? (actorName.isNotEmpty ? '$actorName · $subjectTitle' : subjectTitle)
        : (actorName.isNotEmpty ? actorName : fallbackTitle);
    final rawBody = nextMessagePreview(
      plainText(
        payload['summary'] ??
            payload['content'] ??
            payload['excerpt'] ??
            payload['message'] ??
            payload['reason'] ??
            '',
      ),
    );
    final trimmedBody = rawBody.trim();
    final body = switch (rawType) {
      'ARTICLE_LIKE' =>
        trimmedBody.isNotEmpty
            ? '赞了你的作品：$trimmedBody'
            : (subjectTitle.isNotEmpty ? '赞了你的作品《$subjectTitle》' : '赞了你的作品'),
      'ARTICLE_COMMENT_LIKE' =>
        trimmedBody.isNotEmpty ? '赞了你的评论：$trimmedBody' : '赞了你的评论',
      _ => rawBody,
    };
    return MessageSummary(
      '${identifier(value['id'])}',
      title,
      body,
      '${value['createdAt'] ?? ''}',
      avatar: '${value['actorAvatar'] ?? ''}',
      targetId: parsedTargetId != null && parsedTargetId > 0
          ? parsedTargetId
          : null,
      targetKind: targetKind,
      targetSection: targetSection,
      unread: value['read'] != true,
    );
  }

  void _onEvent(NextMessageEvent event) {
    switch (event) {
      case NextChatEvent(:final value):
        final message = _message(value);
        final peerId = identifier(
          value[message.isMe ? 'receiverId' : 'senderId'],
        );
        _trackMessage(peerId, message.id);
        if (message.isRecalled) {
          _emit(MessageRecalled(peerId, message));
        } else {
          _emit(MessageArrived(peerId, message));
        }
      case NextNotificationEvent(:final value):
        try {
          _emit(NotificationArrived(_decodeNotification(value)));
        } on ApiException {
          // Ignore malformed push frames.
        }
      case NextReadEvent(:final ids, :final userId, :final throughId):
        _emit(MessagesRead(ids, userId: userId, throughId: throughId));
      case NextConnectionEvent(:final state):
        _emit(MessageConnectionChanged(state));
    }
  }

  @override
  bool acknowledge(int messageId, {required int userId}) {
    _trackMessage(userId, messageId);
    final sent = connection.acknowledge(messageId);
    if (sent) _emit(ConversationRead(userId));
    return sent;
  }

  @override
  Future<MessageUnreadCounts> fetchUnreadCounts() async {
    final results = await Future.wait([
      client.request('GET', '/api/v1/messages/unread', requireLogin: true),
      client.request(
        'GET',
        '/api/v1/messages/notifications/unread',
        requireLogin: true,
      ),
    ]);
    final noticeCounts = jsonObject(results[1]);
    return MessageUnreadCounts(
      privateMessages: number(jsonObject(results[0])['total']),
      notifications: number(noticeCounts['total']),
      systemUnreadCount: number(noticeCounts['systemUnreadCount']),
      interactionsUnreadCount: number(noticeCounts['interactionsUnreadCount']),
      repliesUnreadCount: number(noticeCounts['repliesUnreadCount']),
      mentionsUnreadCount: number(noticeCounts['mentionsUnreadCount']),
      likesUnreadCount: number(noticeCounts['likesUnreadCount']),
    );
  }

  final _notices = NextCursorPager<MessageSummary>();
  @override
  bool get canFilterNotifications => true;

  @override
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.all,
  }) async {
    if (private) {
      final values = objects(
        await client.request(
          'GET',
          '/api/v1/messages/conversations',
          query: {'page': '${page - 1}', 'size': '30'},
          requireLogin: true,
        ),
      );
      return PageSlice(
        values.map(
          (value) => MessageSummary(
            '${identifier(value['otherUserId'])}',
            '${value['otherUserName'] ?? ''}',
            nextMessagePreview(plainText(value['lastMessage'])),
            '${value['time'] ?? ''}',
            avatar: '${value['otherUserAvatar'] ?? ''}',
            targetId: identifier(value['otherUserId']),
            unread: number(value['unreadCount']) > 0,
          ),
        ),
        values.length == 30,
      );
    }
    final category = folder.apiValue;
    return _notices.page(
      '${client.session.generation}:notices:$category',
      page,
      (cursor) async {
        final value = jsonObject(
          await client.request(
            'GET',
            '/api/v1/messages/notifications',
            query: {'size': '30', 'category': category, 'cursor': ?cursor},
            requireLogin: true,
          ),
        );
        return {...value, 'items': value['list']};
      },
      _decodeNotification,
    );
  }

  ChatMessage _message(JsonMap value) {
    final rawRecalledAt = '${value['recalledAt'] ?? ''}'.trim();
    final recalledAt = rawRecalledAt.isEmpty ? null : rawRecalledAt;
    final rawMediaId = value['mediaAssetId'];
    final parsedMediaId = rawMediaId == null
        ? null
        : int.tryParse('$rawMediaId');
    final mediaAssetId =
        recalledAt == null && parsedMediaId != null && parsedMediaId > 0
        ? parsedMediaId
        : null;
    final mediaUrl = mediaAssetId != null
        ? '/api/v1/media/$mediaAssetId/content'
        : null;
    final text = recalledAt != null ? '' : plainText(value['content']);
    return ChatMessage(
      identifier(value['id']),
      text,
      '${value['createdAt'] ?? ''}',
      isMe: number(value['senderId']) == client.session.profile?.id,
      isRead: number(value['status']) == 2,
      parts: text.isEmpty ? const [] : nextMessageParts(text),
      mediaAssetId: mediaAssetId,
      mediaUrl: mediaUrl,
      recalledAt: recalledAt,
    );
  }

  @override
  Future<PageSlice<ChatMessage>> conversation(int userId, int page) async {
    final owner = client.session.generation;
    final value = jsonObject(
      await client.request(
        'GET',
        '/api/v1/messages/history',
        query: {'withUserId': '$userId', 'page': '${page - 1}', 'size': '30'},
        requireLogin: true,
      ),
    );
    if (value['hasMore'] is! bool) throw const ApiException('私信分页响应无效');
    final decoded = objects(
      value['list'],
    ).map(_message).toList(growable: false);
    if (owner == client.session.generation && decoded.isNotEmpty) {
      _trackMessage(userId, decoded.map((item) => item.id).reduce(max));
    }
    return PageSlice(decoded, value['hasMore'] == true);
  }

  @override
  Future<void> markConversationRead(int userId) async {
    _syncGeneration();
    final owner = client.session.generation;
    final throughId = _latestMessageIds[userId] ?? 0;
    if (throughId <= 0) {
      if (owner == client.session.generation) _emit(ConversationRead(userId));
      return;
    }
    await client.request(
      'POST',
      '/api/v1/messages/conversations/$userId/read',
      query: {'throughId': '$throughId'},
      requireLogin: true,
    );
    if (owner == client.session.generation) _emit(ConversationRead(userId));
  }

  @override
  Future<ChatMessage> send(int userId, String content) =>
      sendWithMedia(userId, content);

  @override
  Future<int> uploadPrivateImage(UploadableImage image) async {
    final uploaded = await _uploader.uploadPrivateImage(image);
    return uploaded.assetId;
  }

  @override
  Future<ChatMessage> sendWithMedia(
    int userId,
    String content, {
    int? mediaAssetId,
  }) async {
    final trimmed = content.trim();
    final hasMedia = mediaAssetId != null && mediaAssetId > 0;
    if (mediaAssetId != null && mediaAssetId <= 0) {
      throw const ApiException('图片附件参数无效');
    }
    if ((!hasMedia && trimmed.isEmpty) || trimmed.length > 2000) {
      throw const ApiException('私信长度须为 1–2000 字');
    }
    final sent = _message(
      await connection.send(userId, trimmed, mediaAssetId: mediaAssetId),
    );
    _trackMessage(userId, sent.id);
    return sent;
  }

  @override
  Future<ChatMessage> recallMessage(int messageId) async {
    if (messageId <= 0) throw const ApiException('消息 ID 无效');
    final owner = client.session.generation;
    final raw = jsonObject(
      await client.request(
        'POST',
        '/api/v1/messages/$messageId/recall',
        requireLogin: true,
      ),
    );
    final recalled = _message(raw);
    if (owner == client.session.generation) {
      final rawPeer = raw[recalled.isMe ? 'receiverId' : 'senderId'];
      final peerId = int.tryParse('$rawPeer');
      if (peerId != null && peerId > 0) {
        _emit(MessageRecalled(peerId, recalled));
      }
    }
    return recalled;
  }

  @override
  Future<void> hideConversation(int otherUserId) async {
    if (otherUserId <= 0) throw const ApiException('会话用户 ID 无效');
    await client.request(
      'DELETE',
      '/api/v1/messages/conversations/$otherUserId',
      requireLogin: true,
    );
    _syncGeneration();
    _latestMessageIds.remove(otherUserId);
  }

  NotificationPreferences _decodePreferences(JsonMap value) =>
      NotificationPreferences(
        muteReplies: value['muteReplies'] == true,
        muteMentions: value['muteMentions'] == true,
        muteLikes: value['muteLikes'] == true,
        muteSystem: value['muteSystem'] == true,
      );

  @override
  Future<NotificationPreferences> fetchNotificationPreferences() async {
    final value = jsonObject(
      await client.request(
        'GET',
        '/api/v1/messages/notifications/preferences',
        requireLogin: true,
      ),
    );
    return _decodePreferences(value);
  }

  @override
  Future<NotificationPreferences> updateNotificationPreferences(
    NotificationPreferences preferences,
  ) async {
    final value = jsonObject(
      await client.request(
        'PUT',
        '/api/v1/messages/notifications/preferences',
        body: {
          'muteReplies': preferences.muteReplies,
          'muteMentions': preferences.muteMentions,
          'muteLikes': preferences.muteLikes,
          'muteSystem': preferences.muteSystem,
        },
        requireLogin: true,
      ),
    );
    return _decodePreferences(value);
  }

  @override
  Future<void> markRead({
    String? id,
    MessageFolder folder = MessageFolder.all,
  }) async {
    if (id != null) identifier(id);
    await client.request(
      'POST',
      id == null
          ? '/api/v1/messages/notifications/read'
          : '/api/v1/messages/notifications/$id/read',
      query: id == null ? {'category': folder.apiValue} : null,
      requireLogin: true,
    );
    _notices.clear();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    connection.dispose();
    unawaited(_subscription.cancel());
    unawaited(_events.close());
    _notices.clear();
    _latestMessageIds.clear();
  }
}
