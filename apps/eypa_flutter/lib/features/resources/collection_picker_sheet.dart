import 'package:flutter/material.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/discard_changes_dialog.dart';
import '../../domain/models/collection_folder.dart';
import '../../domain/repositories/resource_repository.dart';

Future<void> showCollectionPickerSheet(
  BuildContext context, {
  required ResourceRepository repository,
  required int articleId,
  required ValueChanged<ArticleCollectionMembership> onMembershipChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => CollectionPickerSheet(
    repository: repository,
    articleId: articleId,
    onMembershipChanged: onMembershipChanged,
  ),
);

class CollectionPickerSheet extends StatefulWidget {
  const CollectionPickerSheet({
    super.key,
    required this.repository,
    required this.articleId,
    required this.onMembershipChanged,
  });

  final ResourceRepository repository;
  final int articleId;
  final ValueChanged<ArticleCollectionMembership> onMembershipChanged;

  @override
  State<CollectionPickerSheet> createState() => _CollectionPickerSheetState();
}

class _CollectionPickerSheetState extends State<CollectionPickerSheet> {
  List<CollectionFolder> _folders = const [];
  Set<int> _selectedIds = <int>{};
  final Set<int> _busyFolderIds = <int>{};
  bool _loading = true;
  String? _loadError;
  String? _actionError;

  bool _creating = false;
  bool _submittingCreate = false;
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  CollectionVisibility _newVisibility = CollectionVisibility.publicCollection;

  bool get _isDirty =>
      _creating &&
      (_nameController.text.trim().isNotEmpty ||
          _descController.text.trim().isNotEmpty ||
          _newVisibility != CollectionVisibility.publicCollection);

  void _syncDirty() {
    final next = _isDirty;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDiscardChangesDialog(context);
      if (discard && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_syncDirty);
    _descController.addListener(_syncDirty);
    _load();
  }

  @override
  void dispose() {
    _nameController.removeListener(_syncDirty);
    _descController.removeListener(_syncDirty);
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _actionError = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        widget.repository.collectionFolders(),
        widget.repository.articleCollectionMembership(widget.articleId),
      ]);
      if (!mounted) return;
      final folders = results[0] as List<CollectionFolder>;
      final membership = results[1] as ArticleCollectionMembership;
      setState(() {
        _folders = List<CollectionFolder>.from(folders);
        _selectedIds = Set<int>.from(membership.collectionIds);
        _loading = false;
      });
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        _loadError = formatUserError(exception, fallback: '加载收藏夹失败，请稍后重试');
        _loading = false;
      });
    }
  }

  void _emitMembership() {
    final ids = _selectedIds.toList(growable: false);
    widget.onMembershipChanged(
      ArticleCollectionMembership(
        collected: ids.isNotEmpty,
        collectionIds: List.unmodifiable(ids),
      ),
    );
  }

  Future<void> _toggleFolder(CollectionFolder folder) async {
    if (_busyFolderIds.contains(folder.id)) return;
    final currentlySelected = _selectedIds.contains(folder.id);
    setState(() {
      _busyFolderIds.add(folder.id);
      _actionError = null;
    });
    try {
      if (currentlySelected) {
        await widget.repository.removeArticleFromCollection(
          folder.id,
          widget.articleId,
        );
      } else {
        await widget.repository.addArticleToCollection(
          folder.id,
          widget.articleId,
        );
      }
      if (!mounted) return;
      setState(() {
        if (currentlySelected) {
          _selectedIds.remove(folder.id);
        } else {
          _selectedIds.add(folder.id);
        }
        final idx = _folders.indexWhere((f) => f.id == folder.id);
        if (idx >= 0) {
          final nextCount =
              (_folders[idx].itemCount + (currentlySelected ? -1 : 1)).clamp(
                0,
                1 << 30,
              );
          _folders[idx] = _folders[idx].copyWith(itemCount: nextCount);
        }
      });
      _emitMembership();
    } catch (exception) {
      if (!mounted) return;
      setState(
        () => _actionError = formatUserError(
          exception,
          fallback: '更新收藏状态失败，请稍后重试',
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busyFolderIds.remove(folder.id));
      }
    }
  }

  Future<void> _createAndCollect() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _actionError = '请输入收藏夹名称');
      return;
    }
    if (_submittingCreate) return;
    setState(() {
      _submittingCreate = true;
      _actionError = null;
    });
    try {
      final created = await widget.repository.createCollectionFolder(
        name: name,
        description: _descController.text.trim(),
        visibility: _newVisibility,
      );
      await widget.repository.addArticleToCollection(
        created.id,
        widget.articleId,
      );
      if (!mounted) return;
      setState(() {
        _folders = [
          ..._folders,
          created.copyWith(itemCount: created.itemCount + 1),
        ];
        _selectedIds.add(created.id);
        _creating = false;
        _nameController.clear();
        _descController.clear();
        _newVisibility = CollectionVisibility.publicCollection;
      });
      _emitMembership();
    } catch (exception) {
      if (!mounted) return;
      setState(
        () => _actionError = formatUserError(
          exception,
          fallback: '创建收藏夹失败，请稍后重试',
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _submittingCreate = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: _allowPop || (!_isDirty && !_submittingCreate),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _submittingCreate) return;
        if (_isDirty) {
          _confirmDiscard();
        }
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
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
                        '收藏到收藏夹',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey(
                        'collection-picker-new-folder-toggle',
                      ),
                      onPressed: _loading
                          ? null
                          : () => setState(() {
                              _creating = !_creating;
                              _actionError = null;
                            }),
                      icon: Icon(_creating ? Icons.close : Icons.add, size: 18),
                      label: Text(_creating ? '取消新建' : '新建收藏夹'),
                    ),
                  ],
                ),
              ),
              if (_actionError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        _actionError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_creating) _buildInlineCreateForm(theme, scheme),
              const Divider(height: 1),
              Flexible(child: _buildBody(theme, scheme)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInlineCreateForm(ThemeData theme, ColorScheme scheme) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
    child: Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('collection-picker-name-input'),
              controller: _nameController,
              maxLength: 100,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '收藏夹名称',
                hintText: '例如：精选动画、参考画集',
                isDense: true,
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('collection-picker-desc-input'),
              controller: _descController,
              maxLength: 500,
              maxLines: 2,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: '简介（选填）',
                isDense: true,
                counterText: '',
              ),
            ),
            const SizedBox(height: 4),
            SwitchListTile.adaptive(
              key: const ValueKey('collection-picker-visibility-switch'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('公开收藏夹'),
              subtitle: Text(
                _newVisibility == CollectionVisibility.publicCollection
                    ? '其他人可以在你的主页看到此收藏夹'
                    : '仅自己可见，不会在主页展示',
              ),
              value: _newVisibility == CollectionVisibility.publicCollection,
              onChanged: _submittingCreate
                  ? null
                  : (isPublic) => setState(() {
                      _newVisibility = isPublic
                          ? CollectionVisibility.publicCollection
                          : CollectionVisibility.privateCollection;
                    }),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('collection-picker-create-submit'),
                onPressed: _submittingCreate ? null : _createAndCollect,
                icon: _submittingCreate
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check, size: 18),
                label: const Text('创建并收藏'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildBody(ThemeData theme, ColorScheme scheme) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_folders.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('暂无收藏夹，点击上方新建一个吧')),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _folders.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 56),
      itemBuilder: (context, index) {
        final folder = _folders[index];
        final checked = _selectedIds.contains(folder.id);
        final busy = _busyFolderIds.contains(folder.id);
        return ListTile(
          key: ValueKey('collection-picker-folder-${folder.id}'),
          enabled: !busy,
          onTap: () => _toggleFolder(folder),
          leading: busy
              ? const SizedBox.square(
                  dimension: 24,
                  child: Padding(
                    padding: EdgeInsets.all(3),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Checkbox(
                  value: checked,
                  onChanged: (_) => _toggleFolder(folder),
                ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (folder.isDefault) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '默认',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
          subtitle: Row(
            children: [
              Text('${folder.itemCount} 个作品'),
              const SizedBox(width: 8),
              Icon(
                folder.isPublic ? Icons.public : Icons.lock_outline,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 3),
              Text(folder.visibility.label),
            ],
          ),
        );
      },
    );
  }
}
