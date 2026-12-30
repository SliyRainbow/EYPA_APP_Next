import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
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
    itemBuilder: (context, message) => MessageListTile(
      message: message,
      images: widget.images,
      conversation: private,
      onTap: () =>
          private ? widget.onConversation(message) : widget.onNotice(message),
    ),
  );

  Widget _notices() => Column(
    children: [
      if (widget.model.canFilterNotifications)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              for (final folder in MessageFolder.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    showCheckmark: false,
                    label: Text(switch (folder) {
                      MessageFolder.unread => '未读',
                      MessageFolder.comments => '评论',
                      MessageFolder.likes => '点赞',
                      MessageFolder.system => '系统',
                    }),
                    selected: widget.model.folder == folder,
                    onSelected: (_) => widget.model.selectFolder(folder),
                  ),
                ),
            ],
          ),
        ),
      if (widget.model.error != null)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            widget.model.error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      Expanded(child: _list(private: false)),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      return Column(
        children: [
          AppBar(
            automaticallyImplyLeading: false,
            titleSpacing: 16,
            title: const Text('消息'),
            actions: [
              if (model.isLoggedIn && !model.privateSelected)
                IconButton(
                  tooltip: '全部标为已读',
                  onPressed: model.marking ? null : () => model.markRead(),
                  icon: const Icon(Icons.done_all),
                ),
            ],
          ),
          if (!model.isLoggedIn)
            Expanded(
              child: StatePanel(
                message: widget.demo ? '离线演示不包含私人消息' : '登录后查看私信和社区通知',
                icon: Icons.forum_outlined,
                actionLabel: '登录',
                action: widget.demo ? null : widget.onLogin,
              ),
            )
          else ...[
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
                  child: IndexedStack(
                    index: model.privateSelected ? 0 : 1,
                    children: [
                      _list(private: true),
                      if (_noticesVisited)
                        _notices()
                      else
                        const SizedBox.shrink(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}
