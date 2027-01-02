import 'dart:async';
import 'package:flutter/material.dart';
import '../design_system/components/brand_emblem_badge.dart';
import '../design_system/components/media_image.dart';
import '../domain/repositories/comment_repository.dart';
import '../features/community/community_screen.dart';
import '../features/community/community_view_model.dart';
import '../features/discover/discover_screen.dart';
import '../features/discover/discover_view_model.dart';
import '../features/mall/mall_screen.dart';
import '../features/messaging/messages_screen.dart';
import '../features/messaging/messages_view_model.dart';
import '../features/playback/background_music.dart';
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
    return ValueListenableBuilder<int>(
      valueListenable: _messagesModel.totalUnreadListenable,
      child: icon,
      builder: (context, unread, child) {
        if (unread <= 0) return child!;
        return Badge.count(count: unread, child: child);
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
          profiles: services.profiles,
          smileyCategories: List.from(smileyCaps),
          imagePicker: services.imagePicker,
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
                    return _buildMiniPlayer(context, music);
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

  String _miniPlayerSubtitle(BackgroundMusic music) {
    final artist = music.artist.trim();
    final album = music.album.trim();
    final title = music.title.trim();
    final parts = <String>[
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty && album != artist && album != title) album,
    ];
    return parts.join(' · ');
  }

  Widget _buildMiniPlayer(BuildContext context, BackgroundMusic music) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = music.error;

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Material(
          key: const ValueKey('mini-player-error-banner'),
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 20,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    error,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onErrorContainer,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => unawaited(music.retry()),
                  child: const Text('重试'),
                ),
                IconButton(
                  tooltip: '停止播放',
                  color: scheme.onErrorContainer,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: music.stop,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final subtitle = _miniPlayerSubtitle(music);
    final resource = music.resource;
    final progressSource = music.playbackListenable ?? music;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Material(
        key: const ValueKey('mini-player-bar'),
        color: scheme.surfaceContainerLow,
        elevation: 3,
        shadowColor: scheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListenableBuilder(
              listenable: progressSource,
              builder: (_, _) => LinearProgressIndicator(
                key: const ValueKey('mini-player-progress'),
                value: music.progress,
                minHeight: 3,
                backgroundColor: scheme.secondaryContainer,
                valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const ValueKey('mini-player-track-area'),
                    onTap: resource == null
                        ? null
                        : () => _routes.resource(context, resource),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: music.cover.isNotEmpty
                                  ? MediaImage(
                                      source: music.cover,
                                      cache: widget.dependencies.images,
                                      decodeWidth: 120,
                                    )
                                  : ColoredBox(
                                      color: scheme.secondaryContainer,
                                      child: Icon(
                                        Icons.music_note_rounded,
                                        color: scheme.primary,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        music.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                              color: scheme.onSurface,
                                            ),
                                      ),
                                    ),
                                    if (resource != null) ...[
                                      const SizedBox(width: 2),
                                      Icon(
                                        Icons.keyboard_arrow_up_rounded,
                                        size: 16,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ],
                                  ],
                                ),
                                if (subtitle.isNotEmpty)
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (music.hasPrevious)
                  IconButton(
                    tooltip: '上一首',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    color: scheme.onSurfaceVariant,
                    onPressed: music.previous,
                    icon: const Icon(Icons.skip_previous_rounded, size: 22),
                  ),
                IconButton.filledTonal(
                  tooltip: music.playing ? '暂停音乐' : '继续播放',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.secondaryContainer,
                    foregroundColor: scheme.primary,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: music.toggle,
                  icon: Icon(
                    music.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 22,
                  ),
                ),
                if (music.hasNext)
                  IconButton(
                    tooltip: '下一首',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    color: scheme.onSurfaceVariant,
                    onPressed: music.next,
                    icon: const Icon(Icons.skip_next_rounded, size: 22),
                  ),
                IconButton(
                  tooltip: '停止播放',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  color: scheme.onSurfaceVariant,
                  onPressed: music.stop,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
