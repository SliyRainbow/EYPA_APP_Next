import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/app_settings.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/literature.dart';
import '../resources/resource_body.dart';
import 'literature_chapter_tile.dart';
import 'literature_reader_view_model.dart';

class LiteratureReaderScreen extends StatefulWidget {
  const LiteratureReaderScreen({
    super.key,
    required this.model,
    required this.images,
    this.settings,
    this.onComments,
  });

  final LiteratureReaderViewModel model;
  final MediaImageCache images;
  final AppSettings? settings;
  final VoidCallback? onComments;

  @override
  State<LiteratureReaderScreen> createState() => _LiteratureReaderScreenState();
}

class _LiteratureReaderScreenState extends State<LiteratureReaderScreen>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  AppSettings? _localSettings;
  late final ValueNotifier<(double, double, ReaderPaperPreset)> _readerPrefs;
  late Listenable _rebuildListenable;
  List<LiteratureChapterSummary>? _cachedEntries;
  int? _cachedChapterId;
  int _cachedChapterIndex = -1;
  bool _restoringScroll = false;
  int _restoredGeneration = -1;

  AppSettings get _settings =>
      widget.settings ?? (_localSettings ??= AppSettings());

  (double, double, ReaderPaperPreset) _currentReaderPrefs() => (
    _settings.readerFontSize,
    _settings.readerLineHeight,
    _settings.readerPaper,
  );

  void _onSettingsChanged() {
    _readerPrefs.value = _currentReaderPrefs();
  }

  int _resolveChapterIndex(
    List<LiteratureChapterSummary>? entries,
    int chapterId,
  ) {
    if (entries == null) {
      _cachedEntries = null;
      _cachedChapterId = chapterId;
      _cachedChapterIndex = -1;
      return -1;
    }
    if (identical(entries, _cachedEntries) && _cachedChapterId == chapterId) {
      return _cachedChapterIndex;
    }
    final index = entries.indexWhere((entry) => entry.id == chapterId);
    _cachedEntries = entries;
    _cachedChapterId = chapterId;
    _cachedChapterIndex = index;
    return index;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    widget.model.addListener(_onModelChanged);
    _readerPrefs = ValueNotifier(_currentReaderPrefs());
    _settings.addListener(_onSettingsChanged);
    _rebuildListenable = Listenable.merge([widget.model, _readerPrefs]);
    unawaited(widget.model.load());
  }

  @override
  void didUpdateWidget(covariant LiteratureReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      oldWidget.model.removeListener(_onModelChanged);
      widget.model.addListener(_onModelChanged);
      _rebuildListenable = Listenable.merge([widget.model, _readerPrefs]);
    }
    if (oldWidget.settings != widget.settings) {
      (oldWidget.settings ?? _localSettings)?.removeListener(
        _onSettingsChanged,
      );
      _settings.addListener(_onSettingsChanged);
      _onSettingsChanged();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      widget.model.flushProgress();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.removeListener(_onScroll);
    widget.model.removeListener(_onModelChanged);
    _settings.removeListener(_onSettingsChanged);
    widget.model.flushProgress();
    _scroll.dispose();
    _readerPrefs.dispose();
    _localSettings?.dispose();
    widget.model.dispose();
    super.dispose();
  }

  void _onScroll() {
    final model = widget.model;
    if (_restoringScroll ||
        !_scroll.hasClients ||
        model.loading ||
        model.chapter == null ||
        model.identityInvalid) {
      return;
    }
    final maxExtent = _scroll.position.maxScrollExtent;
    final ratio = maxExtent <= 0
        ? 0.0
        : clampReadingScrollRatio(_scroll.offset / maxExtent);
    model.recordScrollRatio(ratio);
  }

  void _onModelChanged() {
    final model = widget.model;
    if (model.loading || model.chapter == null || model.identityInvalid) return;
    if (_restoredGeneration == model.contentGeneration) return;
    final targetRatio = model.consumePendingScrollRatio();
    if (targetRatio == null) return;
    _restoredGeneration = model.contentGeneration;
    _scheduleScrollRestore(
      targetRatio,
      generation: model.contentGeneration,
      remainingRetries: 2,
    );
  }

  void _scheduleScrollRestore(
    double targetRatio, {
    required int generation,
    required int remainingRetries,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.model.disposed ||
          widget.model.loading ||
          widget.model.contentGeneration != generation) {
        return;
      }
      if (!_scroll.hasClients) {
        if (remainingRetries > 0) {
          _scheduleScrollRestore(
            targetRatio,
            generation: generation,
            remainingRetries: remainingRetries - 1,
          );
        }
        return;
      }
      final maxExtent = _scroll.position.maxScrollExtent;
      final clamped = clampReadingScrollRatio(targetRatio);
      if (maxExtent <= 0 && clamped > 0 && remainingRetries > 0) {
        _scheduleScrollRestore(
          clamped,
          generation: generation,
          remainingRetries: remainingRetries - 1,
        );
        return;
      }
      final offset = maxExtent <= 0
          ? 0.0
          : (maxExtent * clamped).clamp(0.0, maxExtent);
      _restoringScroll = true;
      try {
        _scroll.jumpTo(offset);
      } finally {
        _restoringScroll = false;
      }
    });
  }

  void _open(int id) {
    if (id != widget.model.chapterId && _scroll.hasClients) {
      _restoringScroll = true;
      try {
        _scroll.jumpTo(0);
      } finally {
        _restoringScroll = false;
      }
    }
    unawaited(widget.model.load(id));
  }

  void _openComments() {
    final onComments = widget.onComments;
    if (onComments == null || widget.model.identityInvalid) return;
    onComments();
  }

  ({Color paper, Color bar, Color ink, Color muted}) _palette(
    BuildContext context,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return switch (_settings.readerPaper) {
      ReaderPaperPreset.followTheme => (
        paper: scheme.surface,
        bar: scheme.surfaceContainerLow,
        ink: scheme.onSurface,
        muted: scheme.onSurfaceVariant,
      ),
      ReaderPaperPreset.warmPaper => (
        paper: const Color(0xFFFBF5E6),
        bar: const Color(0xFFF2E8D2),
        ink: const Color(0xFF2D2318),
        muted: const Color(0xFF6E5D4A),
      ),
      ReaderPaperPreset.eyeGreen => (
        paper: const Color(0xFFE3EFE6),
        bar: const Color(0xFFD5E6D9),
        ink: const Color(0xFF1C2C21),
        muted: const Color(0xFF4C6353),
      ),
      ReaderPaperPreset.nightDark => (
        paper: const Color(0xFF181A1F),
        bar: const Color(0xFF111318),
        ink: const Color(0xFFE4E6EB),
        muted: const Color(0xFF9CA3AF),
      ),
    };
  }

  Future<void> _showReaderSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: _readerPrefs,
        builder: (context, _) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('阅读排版设置', style: theme.textTheme.titleMedium),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text('字号'),
                    const SizedBox(width: 12),
                    IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      tooltip: '减小字号',
                      onPressed: _settings.readerFontSize <= 14
                          ? null
                          : () => _settings.setReaderFontSize(
                              _settings.readerFontSize - 1,
                            ),
                      icon: const Icon(Icons.remove, size: 18),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          '${_settings.readerFontSize.round()} px',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      tooltip: '增大字号',
                      onPressed: _settings.readerFontSize >= 24
                          ? null
                          : () => _settings.setReaderFontSize(
                              _settings.readerFontSize + 1,
                            ),
                      icon: const Icon(Icons.add, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('行距', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in const [
                      (label: '紧凑', value: 1.55),
                      (label: '舒适', value: 1.75),
                      (label: '宽松', value: 2.0),
                    ])
                      ChoiceChip(
                        label: Text(entry.label),
                        selected:
                            (_settings.readerLineHeight - entry.value).abs() <
                            0.08,
                        onSelected: (_) =>
                            _settings.setReaderLineHeight(entry.value),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('纸张背景', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in ReaderPaperPreset.values)
                      ChoiceChip(
                        avatar: CircleAvatar(
                          radius: 8,
                          backgroundColor: switch (preset) {
                            ReaderPaperPreset.followTheme => scheme.surface,
                            ReaderPaperPreset.warmPaper => const Color(
                              0xFFFBF5E6,
                            ),
                            ReaderPaperPreset.eyeGreen => const Color(
                              0xFFE3EFE6,
                            ),
                            ReaderPaperPreset.nightDark => const Color(
                              0xFF181A1F,
                            ),
                          },
                        ),
                        label: Text(preset.label),
                        selected: _settings.readerPaper == preset,
                        onSelected: (_) => _settings.setReaderPaper(preset),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _contents() async {
    final model = widget.model;
    final chapters = model.book.literature?.chapters;
    if (model.identityInvalid || chapters == null || chapters.isEmpty) return;
    final selected = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .7,
        child: _LiteratureContentsSheet(model: model, chapters: chapters),
      ),
    );
    if (mounted && selected != null && !model.identityInvalid) _open(selected);
  }

  Widget _content(({Color paper, Color bar, Color ink, Color muted}) palette) {
    final model = widget.model, chapter = model.chapter;
    if (model.loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: ShimmerSweep(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBlock(width: 140, height: 14),
              SizedBox(height: 16),
              SkeletonBlock(width: 240, height: 24),
              SizedBox(height: 24),
              SkeletonBlock(height: 16),
              SizedBox(height: 12),
              SkeletonBlock(height: 16),
              SizedBox(height: 12),
              SkeletonBlock(width: 260, height: 16),
            ],
          ),
        ),
      );
    }
    if (model.error != null) {
      return SingleChildScrollView(
        child: StatePanel(
          message: model.error!,
          icon: Icons.menu_book_outlined,
          action: model.identityInvalid ? null : () => _open(model.chapterId),
        ),
      );
    }
    if (chapter == null) return const StatePanel(message: '暂无章节正文');
    final entries = model.book.literature?.chapters;
    final index = _resolveChapterIndex(entries, chapter.id);
    final bodyStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
      fontSize: _settings.readerFontSize,
      height: _settings.readerLineHeight,
      color: palette.ink,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: SelectionArea(
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (index >= 0)
                        Text(
                          '第 ${index + 1} / ${entries!.length} 章',
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: palette.muted),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        chapter.title,
                        key: const ValueKey('literature-chapter-title'),
                        style: Theme.of(
                          context,
                        ).textTheme.headlineSmall?.copyWith(color: palette.ink),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${chapter.wordCount} 字',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: palette.muted),
                      ),
                    ],
                  ),
                ),
              ),
              if (chapter.body.trim().isEmpty)
                const SliverToBoxAdapter(child: StatePanel(message: '本章暂无正文'))
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: ResourceBody(
                    key: ValueKey(chapter.id),
                    content: chapter.body,
                    images: widget.images,
                    asSliver: true,
                    textStyle: bodyStyle,
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Text(
                        chapter.nextId == null ? '已读到最后一章' : '本章完',
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: palette.muted),
                      ),
                      if (widget.onComments != null) ...[
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          key: const ValueKey(
                            'literature-footer-comments-button',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.ink,
                            side: BorderSide(
                              color: palette.muted.withValues(alpha: 0.4),
                            ),
                          ),
                          onPressed: model.identityInvalid
                              ? null
                              : _openComments,
                          icon: const Icon(Icons.chat_bubble_outline, size: 18),
                          label: Text(
                            model.book.comments > 0
                                ? '查看评论 (${model.book.comments})'
                                : '查看评论',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _rebuildListenable,
    builder: (context, _) {
      final model = widget.model, chapter = model.chapter;
      final palette = _palette(context);
      return PopScope(
        onPopInvokedWithResult: (_, _) => widget.model.flushProgress(),
        child: Scaffold(
          backgroundColor: palette.paper,
          appBar: AppBar(
            backgroundColor: palette.bar,
            foregroundColor: palette.ink,
            title: Text(
              model.identityInvalid ? '文学' : model.book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                tooltip: '阅读设置',
                onPressed: _showReaderSettings,
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
          body: SafeArea(top: false, child: _content(palette)),
          bottomNavigationBar: ColoredBox(
            color: palette.bar,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: palette.ink,
                        ),
                        onPressed: !model.loading && chapter?.previousId != null
                            ? () => _open(chapter!.previousId!)
                            : null,
                        child: const Text('上一章'),
                      ),
                    ),
                    IconButton(
                      tooltip: '目录',
                      color: palette.ink,
                      onPressed: model.identityInvalid ? null : _contents,
                      icon: const Icon(Icons.format_list_bulleted),
                    ),
                    if (widget.onComments != null)
                      IconButton(
                        key: const ValueKey(
                          'literature-toolbar-comments-button',
                        ),
                        tooltip: '评论',
                        color: palette.ink,
                        onPressed: model.identityInvalid ? null : _openComments,
                        icon: const Icon(Icons.chat_bubble_outline),
                      ),
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: palette.ink,
                        ),
                        onPressed: !model.loading && chapter?.nextId != null
                            ? () => _open(chapter!.nextId!)
                            : null,
                        child: const Text('下一章'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _LiteratureContentsSheet extends StatefulWidget {
  const _LiteratureContentsSheet({required this.model, required this.chapters});

  final LiteratureReaderViewModel model;
  final List<LiteratureChapterSummary> chapters;

  @override
  State<_LiteratureContentsSheet> createState() =>
      _LiteratureContentsSheetState();
}

class _LiteratureContentsSheetState extends State<_LiteratureContentsSheet> {
  final _scrollController = ScrollController();
  bool _reversed = false;

  @override
  void initState() {
    super.initState();
    _scheduleScrollToActive();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleOrder() {
    setState(() => _reversed = !_reversed);
    _scheduleScrollToActive();
  }

  void _scheduleScrollToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final chapters = widget.chapters;
      if (chapters.isEmpty) return;
      final originalIndex = chapters.indexWhere(
        (chapter) => chapter.id == widget.model.chapterId,
      );
      if (originalIndex < 0) return;
      final displayIndex = _reversed
          ? chapters.length - 1 - originalIndex
          : originalIndex;
      final position = _scrollController.position;
      final maxExtent = position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final viewport = position.viewportDimension;
      final itemExtent = (maxExtent + viewport) / chapters.length;
      final targetOffset =
          (displayIndex * itemExtent) - ((viewport - itemExtent) / 2);
      _scrollController.jumpTo(targetOffset.clamp(0.0, maxExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final chapters = widget.chapters;
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '目录',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Tooltip(
                  message: _reversed ? '切换为正序' : '切换为倒序',
                  child: TextButton.icon(
                    key: const ValueKey('literature-toc-sort-button'),
                    onPressed: model.identityInvalid ? null : _toggleOrder,
                    icon: const Icon(Icons.swap_vert, size: 18),
                    label: Text(_reversed ? '倒序' : '正序'),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: model.identityInvalid
                ? const StatePanel(message: '登录状态已改变，请返回作品后重新打开章节')
                : ListView.builder(
                    controller: _scrollController,
                    itemCount: chapters.length,
                    itemBuilder: (context, index) {
                      final originalIndex = _reversed
                          ? chapters.length - 1 - index
                          : index;
                      final chapter = chapters[originalIndex];
                      return LiteratureChapterTile(
                        chapter: chapter,
                        number: originalIndex + 1,
                        selected: chapter.id == model.chapterId,
                        onTap: () => Navigator.pop(context, chapter.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
