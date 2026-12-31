import 'dart:async';
import 'dart:math';
import '../../core/network/api_client.dart';
import '../../domain/models/message_event.dart';
import '../../domain/models/message_summary.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/message_repository.dart';
import 'next_client.dart';
import 'next_cursor_pager.dart';
import 'next_media_uploader.dart';
import 'next_message_connection.dart';
import 'next_response.dart';
import 'next_smilies.dart';
import 'next_smiley_catalog.dart';
import 'resource_mapper.dart';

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

  static const _buyerAfterSaleEvents = {
    'AFTER_SALE_APPROVED',
    'AFTER_SALE_REJECTED',
    'AFTER_SALE_CLOSED',
    'ORDER_REFUNDED',
  };

  static int? _positiveInt(dynamic value) {
    if (value == null) return null;
    final parsed = int.tryParse('$value'.trim());
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static String _payloadText(JsonMap payload, String key) =>
      plainText(payload[key]).trim();

  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static String _previewText(dynamic value) => nextMessagePreview(
    plainText(value),
  ).replaceAll(_whitespacePattern, ' ').trim();

  static String _firstPreviewText(JsonMap payload, List<String> keys) {
    for (final key in keys) {
      final text = _previewText(payload[key]);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  static String _titled(String prefix, String subject) =>
      subject.isNotEmpty ? '$prefix · $subject' : prefix;

  static ({String title, String body})? _forumOrCommentCopy(
    String rawType,
    JsonMap payload,
    String subjectTitle,
  ) {
    final reason = _previewText(payload['reason']);
    switch (rawType) {
      case 'FORUM_TOPIC_APPROVED':
        return (title: _titled('帖子审核通过', subjectTitle), body: '你的帖子已通过审核，已经公开');
      case 'FORUM_TOPIC_REJECTED':
        return (
          title: _titled('帖子未通过审核', subjectTitle),
          body: reason.isNotEmpty
              ? '你的帖子未通过审核，修改后可以重新提交 · 原因：$reason'
              : '你的帖子未通过审核，修改后可以重新提交',
        );
      case 'FORUM_TOPIC_FEATURED':
        return (title: _titled('帖子已被设为精华', subjectTitle), body: '你的帖子已被设为精华');
      case 'FORUM_TOPIC_MOVED':
        final boardName = _previewText(payload['boardName']);
        return (
          title: _titled('帖子已被移动板块', subjectTitle),
          body: boardName.isNotEmpty
              ? '你的帖子已被移动至「$boardName」板块'
              : '你的帖子已被移动至其他板块',
        );
      case 'FORUM_ACCEPT':
        return (title: _titled('回复已被采纳', subjectTitle), body: '你的回复已被采纳为最佳答案');
      case 'FORUM_TOPIC_SCORED':
        return (title: _titled('帖子收到评分', subjectTitle), body: '你的帖子收到了新的评分');
      case 'FORUM_REPLY_HIGHLIGHTED':
        return (title: _titled('回复已被高亮', subjectTitle), body: '你的回复已被设为高亮');
      case 'FORUM_MODERATOR_APPROVED':
        final boardTitle = subjectTitle.isNotEmpty
            ? subjectTitle
            : _previewText(payload['boardName']);
        final lead = boardTitle.isNotEmpty
            ? '你申请成为「$boardTitle」版主已通过'
            : '你的版主申请已通过';
        return (
          title: _titled('版主申请已通过', boardTitle),
          body: reason.isNotEmpty ? '$lead · 原因：$reason' : lead,
        );
      case 'FORUM_MODERATOR_REJECTED':
        final boardTitle = subjectTitle.isNotEmpty
            ? subjectTitle
            : _previewText(payload['boardName']);
        final lead = boardTitle.isNotEmpty
            ? '你申请成为「$boardTitle」版主未通过'
            : '你的版主申请未通过';
        return (
          title: _titled('版主申请未通过', boardTitle),
          body: reason.isNotEmpty ? '$lead · 原因：$reason' : lead,
        );
      case 'COMMENT_DELETED':
        final excerpt = _previewText(payload['excerpt']);
        final parts = <String>[
          '你的评论已被管理员删除',
          if (reason.isNotEmpty) '原因：$reason',
          if (excerpt.isNotEmpty) '评论内容：$excerpt',
        ];
        return (
          title: _titled('评论已被删除', subjectTitle),
          body: parts.join(' · '),
        );
      default:
        return null;
    }
  }

  static ({String title, String lead})? _commerceOrReviewCopy(
    String rawType,
    String rawTargetType,
  ) => switch (rawType) {
    'ORDER_SHIPPED' => (title: '订单已发货', lead: '你的订单已发货'),
    'ORDER_TIMEOUT_CANCELLED' => (title: '订单已自动取消', lead: '你的订单超时没有付款，已自动取消'),
    'ORDER_AUTO_CONFIRMED' => (
      title: '订单已自动确认收货',
      lead: '你的订单超过了确认期限，系统已代你确认收货',
    ),
    'ORDER_PAYMENT_UNAPPLIED' => (
      title: '付款未入账提醒',
      lead: '收到你的一笔付款，但订单当时已经不能支付，这笔钱没有入账，会原路退回',
    ),
    'ORDER_PAYMENT_RETURNED' => (title: '未入账付款已退回', lead: '那笔没有入账的付款已经原路退回'),
    'ORDER_REFUNDED' => (title: '售后退款已退回', lead: '你的售后退款已原路退回'),
    'AFTER_SALE_APPROVED' => (title: '售后申请已通过', lead: '店主同意了你的退货，请把商品寄回'),
    'AFTER_SALE_REJECTED' => (
      title: '售后申请被拒绝',
      lead: '店主拒绝了你的售后申请，如有异议可以申请平台介入',
    ),
    'AFTER_SALE_CLOSED' => (title: '售后已关闭', lead: '你的售后已关闭'),
    'MERCHANT_ORDER_PAID' => (title: '新订单已付款', lead: '买家已付款，请尽快发货'),
    'MERCHANT_ORDER_COMPLETED' => (title: '订单已完成', lead: '有一张订单已完成'),
    'MERCHANT_AFTER_SALE_REQUESTED' => (
      title: '买家申请了售后',
      lead: '买家申请了售后，请在 48 小时内答复',
    ),
    'MERCHANT_AFTER_SALE_RETURN_SHIPPED' => (
      title: '买家已寄回退货',
      lead: '买家已寄回退货，收到后请确认',
    ),
    'MERCHANT_WITHDRAWAL_PAID' ||
    'WITHDRAWAL_PAID' => (title: '提现已打款', lead: '你的提现已打款，请留意到账'),
    'MERCHANT_WITHDRAWAL_REJECTED' ||
    'WITHDRAWAL_REJECTED' => (title: '提现申请被驳回', lead: '你的提现被驳回，钱已回到可提现'),
    'CONTENT_APPROVED' => (title: '作品审核通过', lead: '你的作品已通过审核，已经公开'),
    'CONTENT_REJECTED' => (title: '作品未通过审核', lead: '你的作品未通过审核，改好后可以重新提交'),
    'CONTENT_REVISION_APPROVED' => (
      title: '作品修改审核通过',
      lead: '你对作品的修改已通过审核，线上内容已更新',
    ),
    'CONTENT_REVISION_REJECTED' => (
      title: '作品修改未通过审核',
      lead: '你对作品的修改未通过审核，线上版本保持不变',
    ),
    'CONTENT_TAKEN_DOWN' => (title: '作品已被下架退回', lead: '你的作品被下架退回，改好后可以重新提交'),
    'CONTENT_DELETED' => (title: '作品已被删除', lead: '你的作品已被管理员删除'),
    _ =>
      rawType.startsWith('ORDER_')
          ? (title: '订单通知', lead: '')
          : rawType.startsWith('AFTER_SALE_')
          ? (title: '售后通知', lead: '')
          : rawType.startsWith('WITHDRAWAL_') || rawTargetType == 'WITHDRAWAL'
          ? (title: '提现通知', lead: '')
          : rawType.startsWith('MERCHANT_')
          ? (title: '商户通知', lead: '')
          : null,
  };

  static List<String> _commerceDetails(
    String rawType,
    String rawTargetType,
    JsonMap payload,
  ) {
    final details = <String>[];
    final orderNo = _payloadText(payload, 'orderNo');
    if (orderNo.isNotEmpty) details.add('订单号 $orderNo');
    final withdrawalNo = _payloadText(payload, 'withdrawalNo');
    if (withdrawalNo.isNotEmpty) details.add('提现单号 $withdrawalNo');
    final carrier = _payloadText(payload, 'carrier');
    final trackingNo = _payloadText(payload, 'trackingNo');
    if (carrier.isNotEmpty && trackingNo.isNotEmpty) {
      details.add('物流：$carrier $trackingNo');
    } else if (carrier.isNotEmpty) {
      details.add('物流：$carrier');
    } else if (trackingNo.isNotEmpty) {
      details.add('运单号：$trackingNo');
    }
    final amount = _payloadText(payload, 'amount');
    if (amount.isNotEmpty) details.add('金额：¥$amount');
    final points = _payloadText(payload, 'points');
    if (points.isNotEmpty) details.add('积分：$points');
    final tradeNo = _payloadText(payload, 'tradeNo');
    if (tradeNo.isNotEmpty) details.add('支付流水号：$tradeNo');
    final paymentReference = _payloadText(payload, 'paymentReference');
    if (paymentReference.isNotEmpty) details.add('打款流水号：$paymentReference');
    final reason = _payloadText(payload, 'reason');
    if (reason.isNotEmpty &&
        (rawTargetType == 'WITHDRAWAL' ||
            rawType.contains('WITHDRAWAL') ||
            rawType.startsWith('CONTENT_'))) {
      details.add(
        rawTargetType == 'WITHDRAWAL' || rawType.contains('WITHDRAWAL')
            ? '驳回原因：$reason'
            : '原因：$reason',
      );
    }
    final note = _payloadText(payload, 'note');
    if (note.isNotEmpty) {
      details.add(rawType == 'AFTER_SALE_REJECTED' ? '拒绝原因：$note' : '说明：$note');
    }
    return details;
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
    final isMerchant =
        rawType.startsWith('MERCHANT_') || rawTargetType == 'WITHDRAWAL';
    final isContentDeleted = rawType == 'CONTENT_DELETED';
    final parsedTargetId = _positiveInt(value['targetId']);
    final parsedAfterSaleId = _positiveInt(payload['afterSaleId']);
    final useAfterSaleTarget =
        !isMerchant &&
        rawTargetType == 'ORDER' &&
        _buyerAfterSaleEvents.contains(rawType) &&
        parsedAfterSaleId != null;
    final targetKind = isModeration
        ? NotificationTargetKind.moderation
        : (isMerchant || isContentDeleted)
        ? NotificationTargetKind.none
        : useAfterSaleTarget
        ? NotificationTargetKind.afterSale
        : switch (rawTargetType) {
            'ARTICLE' => NotificationTargetKind.article,
            'TOPIC' => NotificationTargetKind.topic,
            'ORDER' => NotificationTargetKind.order,
            _ => NotificationTargetKind.none,
          };
    final effectiveTargetId = useAfterSaleTarget
        ? parsedAfterSaleId
        : parsedTargetId;
    final targetResourceKind = targetKind == NotificationTargetKind.article
        ? contentKindOrDefault(payload['articleType'])
        : ResourceKind.article;
    final targetCommentId =
        targetKind == NotificationTargetKind.article &&
            rawType != 'COMMENT_DELETED'
        ? _positiveInt(payload['commentId'])
        : null;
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
    final subjectTitle = _firstPreviewText(payload, const [
      'topicTitle',
      'articleTitle',
      'title',
    ]);
    final commerceOrReview = _commerceOrReviewCopy(rawType, rawTargetType);
    final forumOrComment = _forumOrCommentCopy(rawType, payload, subjectTitle);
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
        : rawType == 'FORUM_REPLY_LIKE'
        ? '回复收到点赞'
        : forumOrComment?.title ?? commerceOrReview?.title ?? '社区通知';
    final title = forumOrComment != null
        ? forumOrComment.title
        : rawType.startsWith('CONTENT_') && commerceOrReview != null
        ? (subjectTitle.isNotEmpty
              ? '${commerceOrReview.title} · $subjectTitle'
              : commerceOrReview.title)
        : subjectTitle.isNotEmpty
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
    final String formattedBody;
    if (forumOrComment != null) {
      formattedBody = forumOrComment.body;
    } else if (commerceOrReview != null) {
      final parts = <String>[
        if (commerceOrReview.lead.isNotEmpty) commerceOrReview.lead,
        ..._commerceDetails(rawType, rawTargetType, payload),
      ];
      if (parts.length <= 1 &&
          trimmedBody.isNotEmpty &&
          !rawType.startsWith('CONTENT_') &&
          rawTargetType != 'WITHDRAWAL') {
        parts.add(trimmedBody);
      }
      formattedBody = parts.isNotEmpty ? parts.join(' · ') : rawBody;
    } else {
      formattedBody = switch (rawType) {
        'ARTICLE_LIKE' =>
          trimmedBody.isNotEmpty
              ? '赞了你的作品：$trimmedBody'
              : (subjectTitle.isNotEmpty ? '赞了你的作品《$subjectTitle》' : '赞了你的作品'),
        'ARTICLE_COMMENT_LIKE' =>
          trimmedBody.isNotEmpty ? '赞了你的评论：$trimmedBody' : '赞了你的评论',
        'FORUM_REPLY_LIKE' => () {
          final replyExcerpt = _firstPreviewText(payload, const [
            'excerpt',
            'summary',
            'content',
            'message',
          ]);
          return replyExcerpt.isNotEmpty ? '赞了你的回复：$replyExcerpt' : '赞了你的回复';
        }(),
        _ => rawBody,
      };
    }
    final body = formattedBody.trim().isNotEmpty ? formattedBody : '请查看通知详情';
    return MessageSummary(
      '${identifier(value['id'])}',
      title,
      body,
      '${value['createdAt'] ?? ''}',
      avatar: '${value['actorAvatar'] ?? ''}',
      targetId: effectiveTargetId,
      targetKind: targetKind,
      targetSection: targetSection,
      targetResourceKind: targetResourceKind,
      targetCommentId: targetCommentId,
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
