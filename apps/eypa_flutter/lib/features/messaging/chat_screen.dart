import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/message_summary.dart';
import '../../domain/models/message_event.dart';
import 'chat_view_model.dart';
import 'message_time.dart';
import 'chat_message_text.dart';
import 'smiley_picker.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.model,
    required this.title,
    required this.images,
  });
  final ChatViewModel model;
  final String title;
  final MediaImageCache images;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _draft = TextEditingController(), _scroll = ScrollController();
  late int _identity;
  bool _foreground = true;
  bool _showSmileys = false;
  final _inputFocus = FocusNode();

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
    _draft.clear();
    if (_showSmileys) setState(() => _showSmileys = false);
    _inputFocus.unfocus();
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

  Widget _message(ChatMessage message) {
    final theme = Theme.of(context);
    return Align(
      alignment: message.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(240, 960) * .78,
        ),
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
                ChatMessageText(message: message),
                const SizedBox(height: 6),
                Text(
                  [
                    formatMessageTime(message.date, includeTime: true),
                    if (message.isMe) message.isRead ? '已读' : '已发送',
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
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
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
