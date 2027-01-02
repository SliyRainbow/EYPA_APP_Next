import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/components/confirm_dialog.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/message_summary.dart';
import 'message_list_tile.dart';
import 'messages_view_model.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onLogin,
    required this.onConversation,
    required this.onNotice,
    this.demo = false,
    this.ownsModel = true,
  });
  final MessagesViewModel model;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final ValueChanged<MessageSummary> onConversation, onNotice;
  final bool demo;
  final bool ownsModel;
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _noticesVisited = false;

  @override
  void initState() {
    super.initState();
    _noticesVisited = !widget.model.privateSelected;
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.model.privateSelected ? 0 : 1,
    )..addListener(_selectTab);
  }

  void _selectTab() {
    if (_tabs.index == 1) _noticesVisited = true;
    widget.model.selectPrivate(_tabs.index == 0);
  }

  @override
  void dispose() {
    _tabs.dispose();
    if (widget.ownsModel) widget.model.dispose();
    super.dispose();
  }

  Future<bool> _confirmHideDialog(MessageSummary message) {
    return showConfirmDialog(
      context,
      title: '隐藏会话',
      content:
          '确定隐藏与「${message.title}」的会话吗？隐藏后仅从你的私信列表移除，不会删除对方记录或拉黑对方，有新消息时会自动恢复。',
      confirmLabel: '隐藏',
    );
  }

  Future<bool> _confirmAndHideForDismiss(MessageSummary message) async {
    if (!await _confirmHideDialog(message)) return false;
    final ok = await widget.model.hideConversation(
      message,
      removeLocally: false,
    );
    if (!ok && mounted) {
      showAppSnackBar(context, widget.model.error ?? '隐藏会话失败，请稍后重试');
    }
    return ok;
  }

  Future<void> _showConversationActions(MessageSummary message) async {
    if (!widget.model.canHideConversation || message.targetId == null) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.visibility_off_outlined),
          title: const Text('隐藏会话'),
          subtitle: const Text('仅从你的私信列表中移除，有新消息时自动恢复'),
          onTap: () => Navigator.of(sheetContext).pop('hide'),
        ),
      ),
    );
    if (!mounted || action != 'hide') return;
    if (!await _confirmHideDialog(message)) return;
    final ok = await widget.model.hideConversation(message);
    if (!ok && mounted) {
      showAppSnackBar(context, widget.model.error ?? '隐藏会话失败，请稍后重试');
    }
  }

  Widget _list({required bool private}) => PagedList<MessageSummary>(
    key: PageStorageKey(private ? 'private-messages' : 'community-notices'),
    model: private ? widget.model.conversations : widget.model.notices,
    padding: const EdgeInsets.symmetric(vertical: 8),
    separatorBuilder: (context, index) => Divider(
      height: 1,
      indent: 80,
      endIndent: 16,
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .4),
    ),
    emptyMessage: private ? '还没有私信' : '暂无这类通知',
    skeletonCount: 6,
    skeletonBuilder: (_) => const AvatarRowSkeleton(
      card: false,
      avatarSize: 48,
      showTrailingPill: true,
      trailingWidth: 42,
      trailingHeight: 11,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    itemBuilder: (context, message) {
      final canHide =
          private &&
          widget.model.canHideConversation &&
          message.targetId != null;
      final tile = MessageListTile(
        message: message,
        images: widget.images,
        conversation: private,
        onTap: () =>
            private ? widget.onConversation(message) : widget.onNotice(message),
        onLongPress: canHide ? () => _showConversationActions(message) : null,
      );
      if (!canHide) return tile;
      final scheme = Theme.of(context).colorScheme;
      return Dismissible(
        key: ValueKey('conversation-${message.id}'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) => _confirmAndHideForDismiss(message),
        onDismissed: (_) => widget.model.removeConversationLocally(message),
        background: ColoredBox(
          color: scheme.errorContainer,
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.visibility_off_outlined,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 6),
                  Text('隐藏', style: TextStyle(color: scheme.onErrorContainer)),
                ],
              ),
            ),
          ),
        ),
        child: tile,
      );
    },
  );

  String _folderLabel(MessageFolder folder) => switch (folder) {
    MessageFolder.all => '全部',
    MessageFolder.interactions => '互动',
    MessageFolder.replies => '回复',
    MessageFolder.mentions => '@我',
    MessageFolder.likes => '点赞',
    MessageFolder.system => '系统',
  };

  Future<void> _showNotificationPreferencesSheet() async {
    unawaited(widget.model.loadNotificationPreferences(force: true));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) =>
          ValueListenableBuilder<MessagePreferencesState>(
            valueListenable: widget.model.preferencesListenable,
            builder: (context, prefState, _) {
              final model = widget.model;
              final prefs = prefState.preferences;
              final scheme = Theme.of(context).colorScheme;
              final busy = prefState.loading || prefState.saving;
              return SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '通知偏好设置',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          if (prefState.saving)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (prefState.loading && !prefState.loaded)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else ...[
                        if (prefState.error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    prefState.error!,
                                    style: TextStyle(color: scheme.error),
                                  ),
                                ),
                                if (!prefState.loaded)
                                  TextButton(
                                    onPressed: () =>
                                        model.loadNotificationPreferences(
                                          force: true,
                                        ),
                                    child: const Text('重试'),
                                  ),
                              ],
                            ),
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('静音回复通知'),
                          subtitle: const Text('不再接收帖子和评论的回复提醒'),
                          value: prefs.muteReplies,
                          onChanged: busy
                              ? null
                              : (value) => model.updateNotificationPreferences(
                                  prefs.copyWith(muteReplies: value),
                                ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('静音 @提及通知'),
                          subtitle: const Text('不再接收评论和帖子中的 @提及提醒'),
                          value: prefs.muteMentions,
                          onChanged: busy
                              ? null
                              : (value) => model.updateNotificationPreferences(
                                  prefs.copyWith(muteMentions: value),
                                ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('静音点赞通知'),
                          subtitle: const Text('不再接收回复和内容点赞提醒'),
                          value: prefs.muteLikes,
                          onChanged: busy
                              ? null
                              : (value) => model.updateNotificationPreferences(
                                  prefs.copyWith(muteLikes: value),
                                ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('静音非关键系统通知'),
                          subtitle: const Text('仅静音一般系统通知，不影响重要提醒'),
                          value: prefs.muteSystem,
                          onChanged: busy
                              ? null
                              : (value) => model.updateNotificationPreferences(
                                  prefs.copyWith(muteSystem: value),
                                ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(
                              alpha: .6,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '社区治理、处罚申诉、账号安全及订单/退款等重要通知不可静音，将始终保持送达。',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
    );
  }

  Widget _notices() => Column(
    children: [
      if (widget.model.canFilterNotifications)
        ValueListenableBuilder<MessagesNoticeFilterState>(
          valueListenable: widget.model.noticeFilterListenable,
          builder: (context, filterState, _) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
              children: [
                for (final folder in MessageFolder.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_folderLabel(folder)),
                          if (filterState.unreadCounts.countForFolder(folder) >
                              0) ...[
                            const SizedBox(width: 6),
                            Badge(
                              label: Text(
                                filterState.unreadCounts.countForFolder(
                                          folder,
                                        ) >
                                        99
                                    ? '99+'
                                    : '${filterState.unreadCounts.countForFolder(folder)}',
                              ),
                            ),
                          ],
                        ],
                      ),
                      selected: filterState.folder == folder,
                      onSelected: (_) => widget.model.selectFolder(folder),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ValueListenableBuilder<String?>(
        valueListenable: widget.model.errorListenable,
        builder: (context, error, _) {
          if (error == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          );
        },
      ),
      Expanded(child: _list(private: false)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return Column(
      children: [
        AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 16,
          title: const Text('消息'),
          actions: [
            ValueListenableBuilder<MessagesAppBarState>(
              valueListenable: model.appBarStateListenable,
              builder: (context, appBar, _) {
                if (!appBar.isLoggedIn || appBar.privateSelected) {
                  return const SizedBox.shrink();
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: appBar.folder == MessageFolder.all
                          ? '全部标为已读'
                          : '将${_folderLabel(appBar.folder)}标为已读',
                      onPressed: appBar.marking ? null : () => model.markRead(),
                      icon: const Icon(Icons.done_all),
                    ),
                    IconButton(
                      tooltip: '通知偏好设置',
                      onPressed: _showNotificationPreferencesSheet,
                      icon: const Icon(Icons.tune_outlined),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: model.isLoggedInListenable,
            builder: (context, isLoggedIn, _) {
              if (!isLoggedIn) {
                return StatePanel(
                  message: widget.demo ? '离线演示不包含私人消息' : '登录后查看私信和社区通知',
                  icon: Icons.forum_outlined,
                  actionLabel: '登录',
                  action: widget.demo ? null : widget.onLogin,
                );
              }
              return Column(
                children: [
                  TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    dividerColor: Colors.transparent,
                    tabs: const [
                      Tab(text: '私信'),
                      Tab(text: '通知'),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 900),
                        child: ValueListenableBuilder<bool>(
                          valueListenable: model.privateSelectedListenable,
                          child: _list(private: true),
                          builder: (context, privateSelected, privateList) {
                            if (!privateSelected) _noticesVisited = true;
                            return IndexedStack(
                              index: privateSelected ? 0 : 1,
                              children: [
                                privateList!,
                                if (_noticesVisited)
                                  _notices()
                                else
                                  const SizedBox.shrink(),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
