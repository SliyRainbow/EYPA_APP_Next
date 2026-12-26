import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/user_center_repository.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.images,
    required this.openResource,
    required this.onLogin,
    this.demo = false,
  });

  final UserCenterRepository repository;
  final Session session;
  final MediaImageCache images;
  final ValueChanged<Resource> openResource;
  final VoidCallback onLogin;
  final bool demo;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final PagedListViewModel<ViewHistoryItem> _list = PagedListViewModel(
    widget.repository.history,
    (item) => '${item.resource.id}-${item.viewedAt}',
  );
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    _list.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _list.reset();
    if (widget.session.isLoggedIn) {
      _list.loadNext();
    }
    setState(() {});
  }

  Future<void> _removeItem(ViewHistoryItem item) async {
    try {
      await widget.repository.removeHistoryItem(item.resource.id);
      if (mounted) await _list.refresh();
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(exception.toString())));
      }
    }
  }

  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空浏览历史'),
        content: const Text('确定清空全部浏览历史记录吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await widget.repository.clearHistory();
      if (mounted) await _list.refresh(discard: true);
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(exception.toString())));
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: _list,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('浏览历史'),
          actions: [
            if (widget.session.isLoggedIn && _list.items.isNotEmpty)
              IconButton(
                tooltip: '清空历史',
                onPressed: _clearing ? null : _confirmClearAll,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
          ],
        ),
        body: !widget.session.isLoggedIn
            ? StatePanel(
                message: widget.demo ? '离线演示不记录浏览历史' : '登录后自动同步最近阅读与观看过的作品',
                icon: Icons.history_rounded,
                actionLabel: '登录',
                action: widget.demo ? null : widget.onLogin,
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: PagedList<ViewHistoryItem>(
                    model: _list,
                    emptyMessage: '还没有浏览历史记录',
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    skeletonBuilder: (_) => const ForumPostSkeleton(),
                    itemBuilder: (context, entry) {
                      final resource = entry.resource;
                      return Card(
                        child: InkWell(
                          onTap: () => widget.openResource(resource),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 96,
                                    height: 62,
                                    child: resource.cover.isNotEmpty
                                        ? MediaImage(
                                            source: resource.cover,
                                            cache: widget.images,
                                            decodeWidth: 220,
                                          )
                                        : ColoredBox(
                                            color: scheme.primaryContainer,
                                            child: Icon(
                                              Icons.auto_stories_outlined,
                                              color: scheme.onPrimaryContainer,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        resource.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${resource.kind.label} · ${resource.author}${entry.viewedAt.isNotEmpty ? ' · ${entry.viewedAt}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: '移除记录',
                                  onPressed: () => _removeItem(entry),
                                  icon: Icon(
                                    Icons.close,
                                    size: 18,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
      ),
    );
  }
}
