import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/content_section.dart';
import '../../domain/models/resource.dart';
import '../resources/resource_feed.dart';
import 'collections_view_model.dart';

class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({
    super.key,
    required this.model,
    required this.images,
    required this.openResource,
    required this.onLogin,
    this.openTopic,
    this.openProduct,
    this.demo = false,
  });

  final CollectionsViewModel model;
  final MediaImageCache images;
  final ValueChanged<Resource> openResource;
  final ValueChanged<CommunityPost>? openTopic;
  final ValueChanged<StorefrontProduct>? openProduct;
  final VoidCallback onLogin;
  final bool demo;

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  Widget _visibilityAction() {
    if (!widget.model.isLoggedIn || widget.demo) {
      return const SizedBox.shrink();
    }
    final isPublic =
        widget.model.visibility == CollectionVisibility.publicCollection;
    return IconButton(
      tooltip: isPublic ? '收藏夹已公开（点击设为私密）' : '收藏夹仅自己可见（点击设为公开）',
      onPressed: widget.model.togglingVisibility
          ? null
          : () async {
              final ok = await widget.model.toggleVisibility();
              if (!mounted) return;
              final msg = ok
                  ? (widget.model.visibility ==
                            CollectionVisibility.publicCollection
                        ? '默认收藏夹已设为公开'
                        : '默认收藏夹已设为仅自己可见')
                  : (widget.model.actionError ?? '收藏夹设置更新失败');
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(msg)));
            },
      icon: Icon(isPublic ? Icons.public : Icons.lock_outline),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showTopics = widget.model.hasTopicsTab && widget.openTopic != null;
    final showProducts =
        widget.model.hasProductsTab && widget.openProduct != null;
    final tabLabels = <String>[
      '作品',
      if (showTopics) '帖子',
      if (showProducts) '商品',
    ];
    if (tabLabels.length == 1) {
      return ListenableBuilder(
        listenable: widget.model,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const Text('我的收藏'),
            actions: [_visibilityAction()],
          ),
          body: _buildBody(showTopics: false, showProducts: false),
        ),
      );
    }
    return DefaultTabController(
      length: tabLabels.length,
      child: ListenableBuilder(
        listenable: widget.model,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const Text('我的收藏'),
            actions: [_visibilityAction()],
            bottom: widget.model.isLoggedIn
                ? TabBar(
                    tabs: [for (final label in tabLabels) Tab(text: label)],
                  )
                : null,
          ),
          body: _buildBody(showTopics: showTopics, showProducts: showProducts),
        ),
      ),
    );
  }

  Widget _buildBody({
    required bool showTopics,
    required bool showProducts,
  }) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      if (!widget.model.isLoggedIn) {
        return StatePanel(
          message: widget.demo ? '离线演示不包含账号收藏' : '登录后查看收藏',
          icon: Icons.bookmark_outline,
          actionLabel: '登录',
          action: widget.demo ? null : widget.onLogin,
        );
      }
      final worksFeed = ResourceFeed(
        model: widget.model.resources,
        images: widget.images,
        onOpen: widget.openResource,
        emptyMessage: '还没有收藏的资源',
        storageKey: 'favorites',
      );
      if (!showTopics && !showProducts) return worksFeed;
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      return TabBarView(
        children: [
          worksFeed,
          if (showTopics)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: PagedList<CommunityPost>(
                  model: widget.model.topics,
                  emptyMessage: '还没有收藏的帖子',
                  skeletonBuilder: (_) => const ForumPostSkeleton(),
                  itemBuilder: (context, post) => Card(
                    child: InkWell(
                      onTap: () => widget.openTopic?.call(post),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                UserAvatar(
                                  source: post.avatar,
                                  images: widget.images,
                                  size: 32,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${post.author} · ${post.plate}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                Text(
                                  post.date,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              post.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (showProducts)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: PagedList<StorefrontProduct>(
                  model: widget.model.products,
                  emptyMessage: '还没有收藏的商品',
                  itemBuilder: (context, product) => Card(
                    child: InkWell(
                      onTap: () => widget.openProduct?.call(product),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox(
                                width: 64,
                                height: 64,
                                child: product.coverUrl.isNotEmpty
                                    ? MediaImage(
                                        source: product.coverUrl,
                                        cache: widget.images,
                                        fit: BoxFit.cover,
                                      )
                                    : ColoredBox(
                                        color: scheme.surfaceContainerHighest,
                                        child: Icon(
                                          Icons.shopping_bag_outlined,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    product.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    product.priceLabel,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: scheme.primary,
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
                ),
              ),
            ),
        ],
      );
    },
  );
}
