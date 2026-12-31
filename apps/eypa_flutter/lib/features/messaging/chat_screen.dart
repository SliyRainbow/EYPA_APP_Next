import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/message_summary.dart';
import '../../domain/models/message_event.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/images/image_picker_service.dart';
import 'chat_view_model.dart';
import 'message_time.dart';
import 'chat_message_text.dart';
import 'smiley_picker.dart';

enum _ChatHeaderAction { toggleBlock }

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.model,
    required this.title,
    required this.images,
    this.profiles,
    this.demo = false,
    this.imagePicker,
    this.orderContext,
    this.shopName,
  });
  final ChatViewModel model;
  final String title;
  final MediaImageCache images;
  final ProfileRepository? profiles;
  final bool demo;
  final ImagePickerService? imagePicker;
  final ShopContactOrder? orderContext;
  final String? shopName;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _draft = TextEditingController(), _scroll = ScrollController();
  late int _identity;
  bool _foreground = true;
  bool _showSmileys = false;
  bool _blocked = false;
  bool _blockBusy = false;
  bool _orderContextDismissed = false;
  int _blockLoadRevision = 0;
  final _inputFocus = FocusNode();

  ProfileRepository? get _profiles => widget.profiles ?? widget.model.profiles;

  bool get _isSelfChat =>
      widget.model.session.profile?.id == widget.model.userId;

  bool get _canManageBlock =>
      widget.model.isLoggedIn &&
      !widget.model.identityInvalid &&
      !_isSelfChat &&
      _profiles != null;

  void _toggleSmileys() {
    setState(() => _showSmileys = !_showSmileys);
    if (_showSmileys) {
      _inputFocus.unfocus();
    } else {
      _inputFocus.requestFocus();
    }
  }

  void _insertSmiley(Smiley smiley) {
    if (!widget.model.isLoggedIn ||
        widget.model.identityInvalid ||
        widget.model.sending) {
      return;
    }
    final inserted = insertSmileyIntoController(
      _draft,
      smiley,
      canInsert: (nextText) => nextText.length <= 2000,
    );
    if (!inserted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('私信最多 2000 字，请缩短后再添加表情')));
    }
  }

  void _insertOrderReference(ShopContactOrder order) {
    if (!widget.model.isLoggedIn ||
        widget.model.identityInvalid ||
        widget.model.sending ||
        _isSelfChat) {
      return;
    }
    final detailParts = <String>[
      if (order.summaryTitle.isNotEmpty) order.summaryTitle,
      order.status.label,
    ];
    final suffix = detailParts.isEmpty ? '' : '（${detailParts.join('，')}）';
    final reference = '咨询订单 ${order.orderNo}$suffix';
    final current = _draft.text;
    final nextText = current.trim().isEmpty
        ? reference
        : '$current\n$reference';
    if (nextText.length > 2000) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('私信最多 2000 字，请缩短后再插入订单信息')));
      return;
    }
    _draft.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _inputFocus.requestFocus();
  }

  Widget _buildOrderContextBanner(
    BuildContext context,
    ShopContactOrder order,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canInsert =
        widget.model.isLoggedIn &&
        !widget.model.identityInvalid &&
        !widget.model.sending &&
        !_isSelfChat;
    return Container(
      key: const ValueKey('chat-order-context-banner'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: order.coverUrl.isNotEmpty
                ? SizedBox(
                    width: 44,
                    height: 44,
                    child: MediaImage(
                      source: order.coverUrl,
                      cache: widget.images,
                      fit: BoxFit.cover,
                      decodeWidth: 160,
                    ),
                  )
                : Container(
                    width: 44,
                    height: 44,
                    color: scheme.surfaceContainerHighest,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.receipt_long_outlined,
                      size: 22,
                      color: scheme.primary,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  order.summaryTitle.isNotEmpty ? order.summaryTitle : '订单咨询',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '订单号：${order.orderNo} · ${order.status.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            key: const ValueKey('chat-insert-order-ref'),
            onPressed: canInsert ? () => _insertOrderReference(order) : null,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            child: const Text('插入订单信息'),
          ),
          IconButton(
            key: const ValueKey('chat-dismiss-order-context'),
            tooltip: '收起订单信息',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _orderContextDismissed = true),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }

  void _syncVisibility() {
    final visible = ModalRoute.of(context)?.isCurrent ?? true;
    final latest = !_scroll.hasClients || _scroll.offset < 80;
    widget.model.setActive(_foreground && visible && latest);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.isCurrentOf(context);
    _syncVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncVisibility();
  }

  void _identityChanged() {
    if (_identity == widget.model.session.generation) return;
    _identity = widget.model.session.generation;
    _blockLoadRevision++;
    _draft.clear();
    if (_showSmileys || _blocked || _blockBusy) {
      setState(() {
        _showSmileys = false;
        _blocked = false;
        _blockBusy = false;
      });
    }
    _inputFocus.unfocus();
  }

  Future<void> _loadBlockStatus() async {
    final profiles = _profiles;
    if (widget.demo || !_canManageBlock || profiles == null) return;
    final owner = widget.model.session.generation;
    final request = ++_blockLoadRevision;
    try {
      final value = await profiles.isBlocked(widget.model.userId);
      if (!mounted ||
          owner != widget.model.session.generation ||
          request != _blockLoadRevision ||
          widget.model.identityInvalid) {
        return;
      }
      if (_blocked != value) {
        setState(() => _blocked = value);
      }
    } catch (_) {
      /* Block status lookup must not disrupt chat loading. */
    }
  }

  Future<bool?> _confirmBlock() => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('拉黑用户'),
      content: Text(
        '拉黑 ${widget.title} 后，双方将无法互相发送私信、关注、评论或提及对方，且会自动解除互相关注关系。你可以随时在聊天页、用户主页或隐私设置中解除拉黑。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('确认拉黑'),
        ),
      ],
    ),
  );

  Future<void> _toggleBlock() async {
    if (_blockBusy) return;
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    final profiles = _profiles;
    if (!widget.model.isLoggedIn) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先登录')));
      return;
    }
    if (widget.model.identityInvalid || _isSelfChat || profiles == null) return;
    final owner = widget.model.session.generation;
    final nextBlocked = !_blocked;
    if (nextBlocked) {
      final confirmed = await _confirmBlock();
      if (confirmed != true ||
          !mounted ||
          owner != widget.model.session.generation ||
          widget.model.identityInvalid) {
        return;
      }
    }
    setState(() => _blockBusy = true);
    try {
      await profiles.setBlocked(widget.model.userId, nextBlocked);
      if (!mounted ||
          owner != widget.model.session.generation ||
          widget.model.identityInvalid) {
        return;
      }
      _blockLoadRevision++;
      setState(() => _blocked = nextBlocked);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(nextBlocked ? '已拉黑该用户' : '已解除拉黑该用户')),
      );
    } catch (exception) {
      if (!mounted ||
          owner != widget.model.session.generation ||
          widget.model.identityInvalid) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            formatUserError(
              exception,
              fallback: nextBlocked ? '拉黑用户失败，请稍后重试' : '解除拉黑失败，请稍后重试',
            ),
          ),
        ),
      );
    } finally {
      if (mounted && owner == widget.model.session.generation) {
        setState(() => _blockBusy = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _identity = widget.model.session.generation;
    _inputFocus.addListener(() {
      if (_inputFocus.hasFocus && _showSmileys && mounted) {
        setState(() => _showSmileys = false);
      }
    });
    widget.model.addListener(_identityChanged);
    widget.model.initialize();
    unawaited(_loadBlockStatus());
    _scroll.addListener(() {
      _syncVisibility();
      if (_scroll.position.extentAfter < 300 &&
          widget.model.messages.canLoadNextAutomatically) {
        widget.model.messages.loadNext();
      }
    });
  }

  Future<void> _send() async {
    final text = _draft.text;
    if (await widget.model.send(text) && mounted) {
      if (_draft.text == text) _draft.clear();
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.model.removeListener(_identityChanged);
    _draft.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    widget.model.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = widget.imagePicker;
    if (picker == null ||
        !widget.model.canSendImages ||
        !widget.model.isLoggedIn ||
        widget.model.identityInvalid ||
        widget.model.sending) {
      return;
    }
    try {
      final picked = await picker.pickEvidenceImage();
      if (!mounted || picked == null) return;
      widget.model.setPendingImage(picked);
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '选择图片失败，请稍后重试')),
        ),
      );
    }
  }

  void _openImageViewer(String source) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _ChatImageViewerScreen(source: source, images: widget.images),
      ),
    );
  }

  Future<void> _showMessageActions(ChatMessage message) async {
    final canRecall = widget.model.canRecall(message);
    if (!canRecall) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.undo_rounded),
              title: const Text('撤回消息'),
              subtitle: const Text('发送 2 分钟内可撤回'),
              onTap: () => Navigator.of(sheetContext).pop('recall'),
            ),
            if (message.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: const Text('复制文字'),
                onTap: () => Navigator.of(sheetContext).pop('copy'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: message.text));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制消息文字')));
      return;
    }
    if (action == 'recall') {
      await widget.model.recall(message);
    }
  }

  Widget _message(ChatMessage message) {
    final theme = Theme.of(context);
    if (message.isRecalled) {
      return Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            message.isMe ? '你撤回了一条消息' : '对方撤回了一条消息',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    final canRecall = widget.model.canRecall(message);
    final recalling = widget.model.isRecalling(message.id);
    return Align(
      alignment: message.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(240, 960) * .78,
        ),
        child: GestureDetector(
          onLongPress: canRecall ? () => _showMessageActions(message) : null,
          child: Card(
            color: message.isMe
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (message.hasImage) ...[
                    GestureDetector(
                      onTap: () => _openImageViewer(message.mediaUrl!),
                      child: Semantics(
                        label: '查看图片',
                        button: true,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 200,
                            height: 180,
                            child: MediaImage(
                              source: message.mediaUrl!,
                              cache: widget.images,
                              fit: BoxFit.cover,
                              decodeWidth: 640,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (message.text.isNotEmpty) const SizedBox(height: 8),
                  ],
                  if (message.text.isNotEmpty)
                    ChatMessageText(message: message, selectable: !canRecall),
                  const SizedBox(height: 6),
                  Text(
                    [
                      formatMessageTime(message.date, includeTime: true),
                      if (recalling)
                        '正在撤回…'
                      else if (message.isMe)
                        message.isRead ? '已读' : '已发送',
                    ].where((value) => value.isNotEmpty).join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_showSmileys,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _showSmileys) setState(() => _showSmileys = false);
    },
    child: Scaffold(
      appBar: AppBar(
        leadingWidth: 48,
        titleSpacing: 0,
        title: ListenableBuilder(
          listenable: widget.model,
          builder: (_, _) => Row(
            children: [
              if (!widget.model.identityInvalid) ...[
                UserAvatar(
                  source: widget.model.avatar,
                  images: widget.images,
                  size: 36,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.model.identityInvalid ? '私信' : widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!widget.model.identityInvalid &&
                        widget.model.connectionState ==
                            MessageConnectionState.reconnecting)
                      Text(
                        '连接中断，正在重连…',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (!widget.model.identityInvalid &&
                        widget.model.connectionState ==
                            MessageConnectionState.connecting)
                      Text(
                        '正在连接…',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.model,
            builder: (_, _) {
              if (!_canManageBlock) return const SizedBox.shrink();
              return PopupMenuButton<_ChatHeaderAction>(
                key: const ValueKey('chat-more-actions'),
                tooltip: '更多操作',
                enabled: !_blockBusy,
                onSelected: (action) {
                  if (action == _ChatHeaderAction.toggleBlock) {
                    _toggleBlock();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem<_ChatHeaderAction>(
                    value: _ChatHeaderAction.toggleBlock,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _blocked
                              ? Icons.person_off_outlined
                              : Icons.block_outlined,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(_blocked ? '解除拉黑' : '拉黑用户'),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
        bottom: _blocked && _canManageBlock
            ? PreferredSize(
                preferredSize: Size.fromHeight(
                  MediaQuery.textScalerOf(context).scale(20) + 24,
                ),
                child: Builder(
                  builder: (context) {
                    final theme = Theme.of(context);
                    final scheme = theme.colorScheme;
                    return Container(
                      key: const ValueKey('chat-blocked-banner'),
                      width: double.infinity,
                      color: scheme.errorContainer,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.block_outlined,
                            size: 18,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '已拉黑该用户，无法互相发送私信',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _blockBusy ? null : _toggleBlock,
                            style: TextButton.styleFrom(
                              foregroundColor: scheme.onErrorContainer,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('解除拉黑'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: LayoutBuilder(
              builder: (context, _) => ListenableBuilder(
                listenable: widget.model,
                builder: (context, _) => Column(
                  children: [
                    if (widget.orderContext != null &&
                        !_orderContextDismissed &&
                        !widget.model.identityInvalid &&
                        !_isSelfChat)
                      _buildOrderContextBanner(context, widget.orderContext!),
                    Expanded(
                      flex: _showSmileys ? 3 : 1,
                      child: ListenableBuilder(
                        listenable: widget.model.messages,
                        builder: (context, _) {
                          final list = widget.model.messages;
                          final retryAction = widget.model.initialized
                              ? list.loadNext
                              : widget.model.initialize;
                          if (list.items.isEmpty &&
                              !list.loading &&
                              list.error != null) {
                            return StatePanel(
                              message: list.error!,
                              icon: Icons.error_outline_rounded,
                              action: retryAction,
                            );
                          }
                          if (list.items.isEmpty && list.loading) {
                            return const ChatThreadSkeleton();
                          }
                          return ListView.separated(
                            controller: _scroll,
                            reverse: true,
                            padding: const EdgeInsets.all(16),
                            itemCount: list.items.length + 1,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              if (index < list.items.length) {
                                return _message(list.items[index]);
                              }
                              if (list.loading) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }
                              if (list.error != null) {
                                return StatePanel(
                                  message: list.error!,
                                  icon: Icons.error_outline_rounded,
                                  action: retryAction,
                                );
                              }
                              return Center(
                                child: TextButton(
                                  onPressed: list.hasMore
                                      ? list.loadNext
                                      : null,
                                  child: Text(
                                    list.items.isEmpty
                                        ? '开始你们的对话'
                                        : list.hasMore
                                        ? '加载更早消息'
                                        : '没有更早的消息',
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    if (widget.model.error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          widget.model.error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (widget.model.pendingImage != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  widget.model.pendingImage!.bytes,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  cacheWidth:
                                      (48 *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .ceil()
                                          .clamp(96, 240),
                                  errorBuilder: (_, _, _) => const SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: Icon(Icons.image_outlined),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  widget.model.uploadingImage
                                      ? '正在上传图片…'
                                      : '已选择图片（可直接发送或附带文字）',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              IconButton(
                                tooltip: '移除图片',
                                onPressed: widget.model.sending
                                    ? null
                                    : widget.model.clearPendingImage,
                                icon: const Icon(Icons.close, size: 20),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (widget.imagePicker != null &&
                              widget.model.canSendImages)
                            IconButton(
                              tooltip: '发送图片',
                              onPressed:
                                  widget.model.sending ||
                                      widget.model.identityInvalid ||
                                      !widget.model.isLoggedIn
                                  ? null
                                  : _pickImage,
                              icon: const Icon(Icons.image_outlined),
                            ),
                          Expanded(
                            child: TextField(
                              controller: _draft,
                              focusNode: _inputFocus,
                              style: Theme.of(
                                context,
                              ).textTheme.bodyLarge?.copyWith(height: 1.35),
                              textAlignVertical: TextAlignVertical.center,
                              enabled:
                                  widget.model.isLoggedIn &&
                                  !widget.model.identityInvalid &&
                                  !widget.model.sending,
                              minLines: 1,
                              maxLines: 5,
                              maxLength: 2000,
                              decoration: const InputDecoration(
                                isDense: false,
                                constraints: BoxConstraints(minHeight: 48),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                hintText: '输入消息',
                                counterText: '',
                              ),
                              textInputAction: TextInputAction.newline,
                            ),
                          ),
                          if (widget.model.smileys.isNotEmpty)
                            IconButton(
                              iconSize: 30,
                              tooltip: _showSmileys ? '键盘' : '表情',
                              onPressed:
                                  widget.model.sending ||
                                      widget.model.identityInvalid ||
                                      !widget.model.isLoggedIn
                                  ? null
                                  : _toggleSmileys,
                              icon: Icon(
                                _showSmileys
                                    ? Icons.keyboard_outlined
                                    : Icons.sentiment_satisfied_outlined,
                              ),
                            ),
                          const SizedBox(width: 4),
                          IconButton.filled(
                            iconSize: 22,
                            style: IconButton.styleFrom(
                              minimumSize: const Size(40, 40),
                              fixedSize: const Size(40, 40),
                              tapTargetSize: MaterialTapTargetSize.padded,
                            ),
                            tooltip: '发送',
                            onPressed:
                                widget.model.sending ||
                                    !widget.model.isLoggedIn ||
                                    widget.model.identityInvalid
                                ? null
                                : _send,
                            icon: widget.model.sending
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.send_outlined),
                          ),
                        ],
                      ),
                    ),
                    if (_showSmileys &&
                        !widget.model.identityInvalid &&
                        widget.model.smileys.isNotEmpty)
                      Expanded(
                        flex: 2,
                        child: SmileyPicker(
                          categories: widget.model.smileys,
                          onSelected: _insertSmiley,
                          enabled:
                              !widget.model.sending && widget.model.isLoggedIn,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ChatImageViewerScreen extends StatelessWidget {
  const _ChatImageViewerScreen({required this.source, required this.images});

  final String source;
  final MediaImageCache images;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: const Text('查看图片'),
    ),
    body: InteractiveViewer(
      minScale: .8,
      maxScale: 4,
      child: Center(
        child: MediaImage(
          source: source,
          cache: images,
          fit: BoxFit.contain,
          decodeWidth: 1600,
          priority: ImageLoadPriority.foreground,
        ),
      ),
    ),
  );
}
