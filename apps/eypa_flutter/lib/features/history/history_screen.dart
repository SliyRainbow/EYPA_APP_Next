import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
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
  static const _maxKeywordLength = 100;
  static const _searchDebounce = Duration(milliseconds: 300);
  static const _filterKinds = [
    ResourceKind.video,
    ResourceKind.music,
    ResourceKind.article,
    ResourceKind.gallery,
    ResourceKind.game,
  ];

  final _search = TextEditingController();
  Timer? _debounce;
  ResourceKind? _selectedType;
  String? _keyword;

  late final PagedListViewModel<ViewHistoryItem> _list = PagedListViewModel(
    (page) =>
        widget.repository.history(page, type: _selectedType, keyword: _keyword),
    (item) => '${item.resource.id}-${item.viewedAt}',
  );
  bool _clearing = false;

  bool get _hasActiveFilter => _selectedType != null || _keyword != null;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    widget.session.removeListener(_onSessionChanged);
    _list.dispose();
    super.dispose();
  }

  String? _normalizeKeyword(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _debounce?.cancel();
    _search.clear();
    _selectedType = null;
    _keyword = null;
    _list.reset();
    if (widget.session.isLoggedIn) {
      unawaited(_list.loadNext());
    }
    setState(() {});
  }

  void _selectType(ResourceKind? type) {
    _debounce?.cancel();
    final nextKeyword = _normalizeKeyword(_search.text);
    if (_selectedType == type && _keyword == nextKeyword) return;
    setState(() {
      _selectedType = type;
      _keyword = nextKeyword;
    });
    unawaited(_list.refresh(discard: true));
  }

  void _onSearchChanged(String raw) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(_searchDebounce, () {
      if (!mounted) return;
      _applyKeyword(raw);
    });
  }

  void _onSearchSubmitted(String raw) {
    _debounce?.cancel();
    _applyKeyword(raw);
  }

  void _applyKeyword(String raw) {
    final next = _normalizeKeyword(raw);
    if (_keyword == next) return;
    setState(() => _keyword = next);
    unawaited(_list.refresh(discard: true));
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    final hadKeyword = _keyword != null;
    setState(() => _keyword = null);
    if (hadKeyword) {
      unawaited(_list.refresh(discard: true));
    }
  }

  void _resetFilters() {
    _debounce?.cancel();
    _search.clear();
    final hadFilter = _hasActiveFilter;
    setState(() {
      _selectedType = null;
      _keyword = null;
    });
    if (hadFilter) {
      unawaited(_list.refresh(discard: true));
    }
  }

  Future<void> _removeItem(ViewHistoryItem item) async {
    try {
      await widget.repository.removeHistoryItem(item.resource.id);
      if (mounted) await _list.refresh();
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(formatUserError(exception, fallback: '删除记录失败，请稍后重试')),
          ),
        );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              formatUserError(exception, fallback: '清空浏览历史失败，请稍后重试'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final showClearSearch = _search.text.isNotEmpty || _keyword != null;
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
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: TextField(
                          key: const ValueKey('history-search-field'),
                          controller: _search,
                          maxLength: _maxKeywordLength,
                          textInputAction: TextInputAction.search,
                          onChanged: _onSearchChanged,
                          onSubmitted: _onSearchSubmitted,
                          decoration: InputDecoration(
                            isDense: true,
                            counterText: '',
                            hintText: '搜索浏览历史标题…',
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
                      SizedBox(
                        width: double.infinity,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: const Text('全部'),
                                  selected: _selectedType == null,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) => _selectType(null),
                                ),
                              ),
                              for (final kind in _filterKinds)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(kind.label),
                                    selected: _selectedType == kind,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) => _selectType(kind),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: PagedList<ViewHistoryItem>(
                          model: _list,
                          emptyMessage: _hasActiveFilter
                              ? '没有找到符合条件的浏览记录'
                              : '还没有浏览历史记录',
                          emptyActionLabel: _hasActiveFilter ? '重置筛选' : null,
                          emptyAction: _hasActiveFilter ? _resetFilters : null,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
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
                                                  color:
                                                      scheme.primaryContainer,
                                                  child: Icon(
                                                    Icons.auto_stories_outlined,
                                                    color: scheme
                                                        .onPrimaryContainer,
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
                                                    color:
                                                        scheme.onSurfaceVariant,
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
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
