import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/debouncer.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/user_center_repository.dart';
import '../resources/resource_filter_bar.dart';
import 'doc_detail_screen.dart';

class DocsScreen extends StatefulWidget {
  const DocsScreen({super.key, required this.repository, required this.images});

  final UserCenterRepository repository;
  final MediaImageCache images;

  @override
  State<DocsScreen> createState() => _DocsScreenState();
}

class _DocsScreenState extends State<DocsScreen> {
  final _search = TextEditingController();
  final _debounce = Debouncer(delay: const Duration(milliseconds: 280));
  List<DocCategory> _categories = const [];
  int? _categoryId;
  String? _keyword;

  late final PagedListViewModel<DocSummary> _list = PagedListViewModel(
    (page) => widget.repository.documents(
      page,
      categoryId: _categoryId,
      keyword: _keyword,
    ),
    (item) => item.slug,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_loadCategories());
  }

  @override
  void dispose() {
    _debounce.dispose();
    _search.dispose();
    _list.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final cats = await widget.repository.documentCategories();
      if (mounted) setState(() => _categories = cats);
    } catch (_) {
      /* Categories degrade gracefully if temporarily unreachable. */
    }
  }

  void _selectCategory(int? id) {
    if (_categoryId == id) return;
    setState(() => _categoryId = id);
    unawaited(_list.refresh(discard: true));
  }

  void _onSearchChanged(String raw) {
    _debounce.run(() {
      if (!mounted) return;
      final next = normalizeResourceFilterKeyword(raw);
      if (_keyword == next) return;
      setState(() => _keyword = next);
      unawaited(_list.refresh(discard: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('站点文档')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  controller: _search,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '搜索社区规范、使用指南或 API 文档…',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _keyword == null
                        ? null
                        : IconButton(
                            tooltip: '清除搜索',
                            onPressed: () {
                              _debounce.cancel();
                              _search.clear();
                              setState(() => _keyword = null);
                              unawaited(_list.refresh(discard: true));
                            },
                            icon: const Icon(Icons.close, size: 18),
                          ),
                  ),
                ),
              ),
              if (_categories.isNotEmpty)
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
                            selected: _categoryId == null,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _selectCategory(null),
                          ),
                        ),
                        for (final cat in _categories)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(cat.title),
                              selected: _categoryId == cat.id,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => _selectCategory(cat.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: PagedList<DocSummary>(
                  model: _list,
                  emptyMessage: '没有找到匹配的站点文档',
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  skeletonBuilder: (_) => const ForumPostSkeleton(),
                  itemBuilder: (context, doc) => Card(
                    child: InkWell(
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => DocDetailScreen(
                            repository: widget.repository,
                            summary: doc,
                            images: widget.images,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (doc.categoryTitle.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      doc.categoryTitle,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                const Spacer(),
                                if (doc.updatedAt.isNotEmpty)
                                  Text(
                                    doc.updatedAt,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(doc.title, style: theme.textTheme.titleMedium),
                            if (doc.summary.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                doc.summary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
