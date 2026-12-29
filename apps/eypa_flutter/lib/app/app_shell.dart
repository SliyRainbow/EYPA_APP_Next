import 'dart:async';
import 'package:flutter/material.dart';
import '../design_system/components/brand_emblem_badge.dart';
import '../domain/repositories/comment_repository.dart';
import '../features/community/community_screen.dart';
import '../features/community/community_view_model.dart';
import '../features/discover/discover_screen.dart';
import '../features/discover/discover_view_model.dart';
import '../features/mall/mall_screen.dart';
import '../features/messaging/messages_screen.dart';
import '../features/messaging/messages_view_model.dart';
import 'app_dependencies.dart';
import 'app_router.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.dependencies});
  final AppDependencies dependencies;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _labels = ['首页', '社区', '商城', '消息', '我的'];
  static const _icons = [
    Icons.home_outlined,
    Icons.forum_outlined,
    Icons.storefront_outlined,
    Icons.mail_outline,
    Icons.person_outline,
  ];
  static const _selectedIcons = [
    Icons.home,
    Icons.forum,
    Icons.storefront,
    Icons.mail,
    Icons.person,
  ];
  final List<Widget?> _pages = List.filled(_labels.length, null);
  late final _routes = AppRouter(widget.dependencies);
  late final _discoverModel = DiscoverViewModel(
    widget.dependencies.resources,
    community: widget.dependencies.community,
    profiles: widget.dependencies.profiles,
    session: widget.dependencies.session,
    settings: widget.dependencies.settings,
  );
  late final _messagesModel = MessagesViewModel(
    widget.dependencies.messages,
    widget.dependencies.session,
  );
  int _selected = 0;
  bool? _discoverActive;

  @override
  void dispose() {
    _messagesModel.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (_selected == index) return;
    Tooltip.dismissAllToolTips();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selected = index);
  }

  Widget _destinationIcon(int index, {required bool selected}) {
    final icon = Icon(selected ? _selectedIcons[index] : _icons[index]);
    if (index != 3) return icon;
    return ListenableBuilder(
      listenable: _messagesModel,
      builder: (context, _) {
        final unread = _messagesModel.totalUnread;
        if (unread <= 0) return icon;
        return Badge.count(count: unread, child: icon);
      },
    );
  }

  Widget _page(int index) => _pages[index] ??= _createPage(index);
  Widget _createPage(int index) {
    final services = widget.dependencies;
    switch (index) {
      case 0:
        return DiscoverScreen(
          model: _discoverModel,
          images: services.images,
          active: _selected == 0,
          openResource: (resource) => _routes.resource(context, resource),
          openTopic: (post) => _routes.community(context, post),
          openUser: (id) => _routes.profile(context, id),
          onLogin: () => _routes.login(context),
        );
      case 1:
        final smileyCaps = services.forumComments is CommentCapabilities
            ? (services.forumComments as CommentCapabilities).smileyCategories
            : const [];
        final community = CommunityViewModel(
          services.community,
          session: services.session,
          smileyCategories: List.from(smileyCaps),
        );
        return CommunityScreen(
          model: community,
          images: services.images,
          onOpen: (post) => _routes.community(
            context,
            post,
            onChanged: (id, updated) {
              if (updated == null) {
                community.remove(id);
              } else {
                community.replaceItem(updated);
              }
            },
          ),
          onLogin: () => _routes.login(context),
        );
      case 2:
        return MallScreen(
          model: MallViewModel(services.commerce, session: services.session),
          images: services.images,
          onOpenProduct: (product) => _routes.product(context, product),
          onOpenCart: () => _routes.cart(context),
          onOpenOrders: () => _routes.orders(context),
        );
      case 3:
        final model = _messagesModel;
        return MessagesScreen(
          model: model,
          ownsModel: false,
          images: services.images,
          demo: services.demo,
          onLogin: () => _routes.login(context),
          onConversation: (message) async {
            if (message.targetId == null ||
                !model.isLoggedIn ||
                !model.conversations.items.contains(message)) {
              return;
            }
            await _routes.chat(
              context,
              message.targetId!,
              message.title,
              avatar: message.avatar,
            );
            if (!model.disposed && model.isLoggedIn) {
              await model.conversations.refresh();
              unawaited(model.refreshUnreadCounts());
            }
          },
          onNotice: (message) async {
            if (!model.isLoggedIn || !model.notices.items.contains(message)) {
              return;
            }
            final identity = services.session.generation;
            await _routes.notice(context, message);
            if (!model.disposed &&
                identity == services.session.generation &&
                message.unread) {
              await model.markRead(id: message.id);
            }
          },
        );
      default:
        return _routes.profileView(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    _page(_selected);
    final isDiscoverActive = _selected == 0;
    if (_pages[0] == null || _discoverActive != isDiscoverActive) {
      _discoverActive = isDiscoverActive;
      _pages[0] = _createPage(0);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final rail = constraints.maxWidth >= 840;
        final extended =
            constraints.maxWidth >= 1200 &&
            MediaQuery.textScalerOf(context).scale(1) <= 1.3;
        return Scaffold(
          body: SafeArea(
            bottom: rail,
            child: Column(
              children: [
                if (widget.dependencies.demo)
                  Material(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '离线界面演示',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Row(
                    children: [
                      if (rail) ...[
                        NavigationRail(
                          scrollable: true,
                          extended: extended,
                          selectedIndex: _selected,
                          labelType: extended
                              ? NavigationRailLabelType.none
                              : NavigationRailLabelType.all,
                          onDestinationSelected: _select,
                          leading: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: BrandEmblemBadge(
                              size: 42,
                              radius: 13,
                              semanticLabel: 'EYPA',
                            ),
                          ),
                          destinations: List.generate(
                            _labels.length,
                            (index) => NavigationRailDestination(
                              icon: _destinationIcon(index, selected: false),
                              selectedIcon: _destinationIcon(
                                index,
                                selected: true,
                              ),
                              label: Text(_labels[index]),
                            ),
                          ),
                        ),
                        const VerticalDivider(width: 1),
                      ],
                      Expanded(
                        child: IndexedStack(
                          index: _selected,
                          children: [
                            for (var i = 0; i < _labels.length; i++)
                              TickerMode(
                                enabled: i == _selected,
                                child: ExcludeFocus(
                                  excluding: i != _selected,
                                  child: RepaintBoundary(
                                    child: _pages[i] ?? const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ListenableBuilder(
                  listenable: widget.dependencies.backgroundMusic,
                  builder: (context, _) {
                    final music = widget.dependencies.backgroundMusic;
                    if (!music.active) return const SizedBox.shrink();
                    return Material(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: Row(
                        children: [
                          const SizedBox(width: 16),
                          const Icon(Icons.music_note_rounded),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              music.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: music.playing ? '暂停音乐' : '继续播放',
                            onPressed: music.toggle,
                            icon: Icon(
                              music.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                          ),
                          if (music.hasNext)
                            IconButton(
                              tooltip: '下一首',
                              onPressed: music.next,
                              icon: const Icon(Icons.skip_next_rounded),
                            ),
                          IconButton(
                            tooltip: '停止播放',
                            onPressed: music.stop,
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          bottomNavigationBar: rail
              ? null
              : NavigationBar(
                  selectedIndex: _selected,
                  onDestinationSelected: _select,
                  destinations: List.generate(
                    _labels.length,
                    (index) => NavigationDestination(
                      icon: _destinationIcon(index, selected: false),
                      selectedIcon: _destinationIcon(index, selected: true),
                      label: _labels[index],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
