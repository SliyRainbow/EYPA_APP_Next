import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/debouncer.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/collection_folder.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/resource.dart';
import '../resources/resource_feed.dart';
import 'collection_folder_dialog.dart';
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
  static const _maxKeywordLength = 100;
  static const _searchDebounce = Duration(milliseconds: 300);

  final _search = TextEditingController();
  final _debounce = Debouncer(delay: _searchDebounce);
  late int _lastModelRevision;

  @override
  void initState() {
    super.initState();
    _lastModelRevision = widget.model.revision;
    widget.model.addListener(_onModelChanged);
  }

  void _onModelChanged() {
    if (widget.model.revision != _lastModelRevision) {
      _lastModelRevision = widget.model.revision;
      _debounce.cancel();
      _search.clear();
    }
  }

  @override
  void dispose() {
    _debounce.dispose();
    _search.dispose();
    widget.model.removeListener(_onModelChanged);
    widget.model.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    setState(() {});
    _debounce.run(() {
      if (!mounted) return;
      unawaited(widget.model.setKeyword(raw));
    });
  }

  void _onSearchSubmitted(String raw) {
    _debounce.cancel();
    unawaited(widget.model.setKeyword(raw));
  }

  void _clearSearch() {
    _debounce.cancel();
    _search.clear();
    setState(() {});
    unawaited(widget.model.setKeyword(null));
  }

  void _selectType(ResourceKind? type) {
    _debounce.cancel();
    unawaited(widget.model.applyFilters(type: type, keyword: _search.text));
  }

  void _resetFilters() {
    _debounce.cancel();
    _search.clear();
    setState(() {});
    unawaited(widget.model.resetFilters());
  }

  String get _title {
    if (!widget.model.isPublicProfileView) return '我的收藏';
    final name = widget.model.ownerName?.trim() ?? '';
    return name.isEmpty ? 'TA 的收藏' : '$name 的收藏';
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createFolder() async {
    final result = await showCollectionFolderDialog(context);
    if (result == null || !mounted) return;
    final created = await widget.model.createFolder(
      name: result.name,
      description: result.description,
      visibility: result.visibility,
    );
    if (created != null) {
      _showSnack('已创建收藏夹「${created.name}」');
    } else {
      _showSnack(widget.model.actionError ?? '创建收藏夹失败');
    }
  }

  Future<void> _editFolder(CollectionFolder folder) async {
    final result = await showCollectionFolderDialog(context, existing: folder);
    if (result == null || !mounted) return;
    final updated = await widget.model.updateFolder(
      folder.id,
      name: result.name,
      description: result.description,
      visibility: result.visibility,
    );
    if (updated != null) {
      _showSnack('已更新收藏夹「${updated.name}」');
    } else {
      _showSnack(widget.model.actionError ?? '更新收藏夹失败');
    }
  }

  Future<void> _toggleFolderVisibility(CollectionFolder folder) async {
    final ok = await widget.model.toggleFolderVisibility(folder);
    if (!mounted) return;
    if (ok) {
      final updated = widget.model.selectedFolder;
      final isPublic = updated?.isPublic ?? !folder.isPublic;
      _showSnack(isPublic ? '已设为公开收藏夹' : '已设为仅自己可见');
    } else {
      _showSnack(widget.model.actionError ?? '收藏夹设置更新失败');
    }
  }

  Future<void> _deleteFolder(CollectionFolder folder) async {
    if (folder.isDefault) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除收藏夹'),
        content: Text('确定删除收藏夹「${folder.name}」吗？该收藏夹内的收藏关联将被移除，默认收藏夹不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-folder'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await widget.model.deleteFolder(folder);
    if (ok) {
      _showSnack('已删除收藏夹「${folder.name}」');
    } else {
      _showSnack(widget.model.actionError ?? '删除收藏夹失败');
    }
  }

  Future<void> _openItemMenu(Resource resource) async {
    if (!widget.model.canManageFolders || widget.model.mutatingItem) return;
    final currentFolder = widget.model.selectedFolder;
    final removeLabel = currentFolder == null
        ? '移出收藏夹'
        : '从「${currentFolder.name}」移出';
    final action = await showModalBottomSheet<_CollectionItemAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  resource.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey('collection-item-action-move'),
                leading: const Icon(Icons.drive_file_move_outlined),
                title: const Text('移动到收藏夹'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_CollectionItemAction.move),
              ),
              ListTile(
                key: const ValueKey('collection-item-action-remove'),
                leading: Icon(
                  Icons.bookmark_remove_outlined,
                  color: scheme.error,
                ),
                title: Text(removeLabel, style: TextStyle(color: scheme.error)),
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(_CollectionItemAction.remove),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _CollectionItemAction.remove:
        await _removeResource(resource);
      case _CollectionItemAction.move:
        await _moveResourceFlow(resource);
    }
  }

  Future<void> _removeResource(Resource resource) async {
    final currentFolder = widget.model.selectedFolder;
    final ok = await widget.model.removeResourceFromFolder(resource);
    if (!mounted) return;
    if (ok) {
      _showSnack(
        currentFolder == null ? '已移出收藏夹' : '已从「${currentFolder.name}」移出',
      );
    } else {
      _showSnack(widget.model.actionError ?? '移出收藏夹失败');
    }
  }

  Future<void> _moveResourceFlow(Resource resource) async {
    final selectedId = widget.model.selectedFolderId;
    final targets = widget.model.folders
        .where((folder) => folder.id != selectedId)
        .toList(growable: false);
    final result = await showModalBottomSheet<_MoveTargetResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '移动到收藏夹',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('collection-move-create-folder'),
                      onPressed: () => Navigator.of(
                        sheetContext,
                      ).pop(const _MoveTargetResult.createNew()),
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 18,
                      ),
                      label: const Text('新建收藏夹'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (targets.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '暂无其他收藏夹，可点击右上角新建收藏夹',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: targets.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 56),
                    itemBuilder: (_, index) {
                      final folder = targets[index];
                      return ListTile(
                        key: ValueKey('collection-move-target-${folder.id}'),
                        leading: Icon(
                          folder.isPublic ? Icons.public : Icons.lock_outline,
                          color: scheme.primary,
                        ),
                        title: Text(
                          folder.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${folder.itemCount} 个作品 · ${folder.visibility.label}',
                        ),
                        onTap: () => Navigator.of(
                          sheetContext,
                        ).pop(_MoveTargetResult.folder(folder)),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
    if (!mounted || result == null) return;
    CollectionFolder? target = result.folder;
    if (result.createNew) {
      final form = await showCollectionFolderDialog(context);
      if (form == null || !mounted) return;
      target = await widget.model.createFolder(
        name: form.name,
        description: form.description,
        visibility: form.visibility,
      );
      if (!mounted) return;
      if (target == null) {
        _showSnack(widget.model.actionError ?? '创建收藏夹失败');
        return;
      }
    }
    if (target == null) return;
    final ok = await widget.model.moveResourceToFolder(resource, target);
    if (!mounted) return;
    if (ok) {
      _showSnack('已移动到「${target.name}」');
    } else {
      _showSnack(widget.model.actionError ?? '移动到收藏夹失败');
    }
  }

  Widget _buildFilterControls(BuildContext context) {
    final model = widget.model;
    final scheme = Theme.of(context).colorScheme;
    final showClearSearch = _search.text.isNotEmpty || model.keyword != null;
    return Material(
      color: scheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              key: const ValueKey('collections-search-field'),
              controller: _search,
              maxLength: _maxKeywordLength,
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
              onSubmitted: _onSearchSubmitted,
              decoration: InputDecoration(
                isDense: true,
                counterText: '',
                hintText: '搜索收藏作品标题或标签…',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: showClearSearch
                    ? IconButton(
                        tooltip: '清除搜索',
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.close, size: 18),
                      )
                    : null,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                ChoiceChip(
                  key: const ValueKey('collection-type-chip-all'),
                  label: const Text('全部'),
                  selected: model.selectedType == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _selectType(null),
                ),
                for (final kind in ResourceKind.values) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: ValueKey('collection-type-chip-${kind.name}'),
                    label: Text(kind.label),
                    selected: model.selectedType == kind,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _selectType(kind),
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ],
      ),
    );
  }

  List<Widget> _appBarActions() {
    if (!widget.model.canManageFolders) return const [];
    return [
      IconButton(
        key: const ValueKey('collections-create-folder-action'),
        tooltip: '新建收藏夹',
        onPressed: widget.model.mutatingFolder ? null : _createFolder,
        icon: const Icon(Icons.create_new_folder_outlined),
      ),
    ];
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
          appBar: AppBar(title: Text(_title), actions: _appBarActions()),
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
            title: Text(_title),
            actions: _appBarActions(),
            bottom: widget.model.canViewCollections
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

  Widget _buildFolderStrip(BuildContext context) {
    final model = widget.model;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (model.folders.isEmpty &&
        !model.foldersLoading &&
        model.foldersError == null) {
      return const SizedBox.shrink();
    }
    return Material(
      color: scheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                ChoiceChip(
                  key: const ValueKey('collection-folder-chip-all'),
                  label: const Text('全部'),
                  selected: model.selectedFolderId == null,
                  onSelected: (_) => model.selectFolder(null),
                ),
                for (final folder in model.folders) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: ValueKey('collection-folder-chip-${folder.id}'),
                    avatar: Icon(
                      folder.isPublic ? Icons.public : Icons.lock_outline,
                      size: 16,
                    ),
                    label: Text('${folder.name} (${folder.itemCount})'),
                    selected: model.selectedFolderId == folder.id,
                    onSelected: (_) => model.selectFolder(folder.id),
                  ),
                ],
                if (model.foldersLoading) ...[
                  const SizedBox(width: 12),
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
                if (model.foldersError != null) ...[
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.refresh, size: 16),
                    label: const Text('重试加载收藏夹'),
                    onPressed: model.loadFolders,
                  ),
                ],
              ],
            ),
          ),
          if (model.selectedFolder != null)
            _buildSelectedFolderBar(context, model.selectedFolder!),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedFolderBar(
    BuildContext context,
    CollectionFolder folder,
  ) {
    final model = widget.model;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        folder.isPublic ? Icons.public : Icons.lock_outline,
                        size: 15,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${folder.name} · ${folder.visibility.label}',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (folder.isDefault) ...[
                        const SizedBox(width: 6),
                        Text(
                          '默认',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (folder.description != null &&
                      folder.description!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      folder.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
              if (model.canManageFolders)
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      key: const ValueKey(
                        'collection-folder-toggle-visibility',
                      ),
                      onPressed: model.mutatingFolder
                          ? null
                          : () => _toggleFolderVisibility(folder),
                      icon: Icon(
                        folder.isPublic ? Icons.lock_outline : Icons.public,
                        size: 16,
                      ),
                      label: Text(folder.isPublic ? '设为私密' : '设为公开'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('collection-folder-edit'),
                      onPressed: model.mutatingFolder
                          ? null
                          : () => _editFolder(folder),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('编辑'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    if (!folder.isDefault)
                      TextButton.icon(
                        key: const ValueKey('collection-folder-delete'),
                        onPressed: model.mutatingFolder
                            ? null
                            : () => _deleteFolder(folder),
                        icon: Icon(
                          Icons.delete_outline,
                          size: 16,
                          color: scheme.error,
                        ),
                        label: Text(
                          '删除',
                          style: TextStyle(color: scheme.error),
                        ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
            ],
          ),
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
      if (!widget.model.canViewCollections) {
        return StatePanel(
          message: '登录后查看收藏',
          icon: Icons.bookmark_outline,
          actionLabel: '登录',
          action: widget.onLogin,
        );
      }
      final emptyMsg = widget.model.hasActiveFilter
          ? '没有找到符合条件的收藏作品'
          : (widget.model.selectedFolder == null
                ? (widget.model.isPublicProfileView ? '暂无公开收藏的作品' : '还没有收藏的资源')
                : '该收藏夹还没有作品');
      final worksTab = Column(
        children: [
          _buildFolderStrip(context),
          _buildFilterControls(context),
          Expanded(
            child: ResourceFeed(
              model: widget.model.resources,
              images: widget.images,
              onOpen: widget.openResource,
              emptyMessage: emptyMsg,
              emptyActionLabel: widget.model.hasActiveFilter ? '重置筛选' : null,
              emptyAction: widget.model.hasActiveFilter ? _resetFilters : null,
              onFeedbackMenu: widget.model.canManageFolders
                  ? _openItemMenu
                  : null,
              feedbackMenuTooltip: '更多操作',
              queryKey: (
                widget.model.selectedFolderId,
                widget.model.selectedType,
                widget.model.keyword,
              ),
              storageKey:
                  'favorites-${widget.model.ownerId ?? 'me'}-${widget.model.selectedFolderId ?? 'all'}',
            ),
          ),
        ],
      );
      if (!showTopics && !showProducts) return worksTab;
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      return TabBarView(
        children: [
          worksTab,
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
                  skeletonBuilder: (_) => const ProductCardSkeleton(),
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

enum _CollectionItemAction { remove, move }

class _MoveTargetResult {
  const _MoveTargetResult.folder(this.folder) : createNew = false;
  const _MoveTargetResult.createNew() : folder = null, createNew = true;

  final CollectionFolder? folder;
  final bool createNew;
}
