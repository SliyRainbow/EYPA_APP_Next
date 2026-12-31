import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/community_post.dart';
import 'community_view_model.dart';
import 'topic_composer_screen.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onOpen,
    this.onLogin,
  });

  final CommunityViewModel model;
  final MediaImageCache images;
  final ValueChanged<CommunityPost> onOpen;
  final VoidCallback? onLogin;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final _scrollController = ScrollController();
  bool _pinnedExpanded = false;

  static bool _isImageUrl(String value) {
    final v = value.trim();
    return v.startsWith('/') ||
        v.startsWith('https://') ||
        v.startsWith('http://') ||
        v.startsWith('eypa-asset:') ||
        v.startsWith('asset:');
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (!widget.model.started) {
      unawaited(widget.model.loadNext());
    }
    unawaited(widget.model.initializeCommunity());
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (widget.model.canLoadNextAutomatically &&
        pos.pixels >= pos.maxScrollExtent - 360) {
      unawaited(widget.model.loadNext());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    widget.model.dispose();
    super.dispose();
  }

  Future<void> _composeTopic() async {
    final model = widget.model;
    if (!model.isLoggedIn) {
      widget.onLogin?.call();
      return;
    }
    if (model.boards.isEmpty) {
      await model.loadBoards();
    }
    if (!mounted) return;
    final created = await Navigator.of(context).push<CommunityPost>(
      MaterialPageRoute(
        builder: (_) => TopicComposerScreen(
          boards: model.boards,
          initialBoardSlug: model.boardSlug,
          smileyCategories: model.smileyCategories,
          imagePicker: model.imagePicker,
          onUploadImage: model.uploadTopicImage,
          imageCache: widget.images,
          onSearchMentionUsers: model.profiles == null
              ? null
              : model.searchMentionUsers,
          onSubmit: model.createTopic,
        ),
      ),
    );
    if (mounted && created != null) {
      widget.onOpen(created);
    }
  }

  void _openHighlight(ForumHighlight highlight) {
    widget.onOpen(
      CommunityPost(
        id: highlight.topicId,
        title: highlight.title,
        author: '',
        avatar: '',
        body: '',
        plate: highlight.boardName,
        cover: highlight.coverImage,
        date: '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final model = widget.model;
        final showHighlights =
            model.feed == CommunityFeed.latest &&
            model.boardSlug == null &&
            model.subjectId == null &&
            model.highlights.isNotEmpty;
        final pinnedItems = model.items
            .where((item) => item.isSticky)
            .toList(growable: false);
        final regularItems = model.items
            .where((item) => !item.isSticky)
            .toList(growable: false);

        return DefaultTabController(
          length: CommunityFeed.values.length,
          child: Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              titleSpacing: 16,
              title: const Text('社区'),
              actions: [
                if (model.feed != CommunityFeed.popular)
                  PopupMenuButton<CommunitySort>(
                    tooltip: '排序方式',
                    initialValue: model.sort,
                    onSelected: model.selectSort,
                    itemBuilder: (_) => [
                      for (final option in CommunitySort.values)
                        PopupMenuItem(
                          value: option,
                          child: Row(
                            children: [
                              Icon(
                                model.sort == option
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                size: 18,
                                color: model.sort == option
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Text(option.label),
                            ],
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.swap_vert_rounded,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            model.sort.label,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            floatingActionButton: widget.onLogin == null && !model.isLoggedIn
                ? null
                : FloatingActionButton.extended(
                    heroTag: 'community-compose-fab',
                    tooltip: '发布帖子',
                    onPressed: _composeTopic,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('发帖'),
                  ),
            body: Column(
              children: [
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  onTap: (index) => model.select(CommunityFeed.values[index]),
                  tabs: [
                    for (final feed in CommunityFeed.values)
                      Tab(
                        text: switch (feed) {
                          CommunityFeed.latest => '最新',
                          CommunityFeed.popular => '热门',
                          CommunityFeed.featured => '精华',
                          CommunityFeed.question => '问答',
                          CommunityFeed.poll => '投票',
                        },
                      ),
                  ],
                ),
                if (model.boards.isNotEmpty) _buildBoardBar(theme, scheme),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 880),
                      child: RefreshIndicator(
                        onRefresh: model.refresh,
                        child: _buildFeedBody(
                          context,
                          theme,
                          scheme,
                          showHighlights: showHighlights,
                          pinnedItems: pinnedItems,
                          regularItems: regularItems,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBoardBar(ThemeData theme, ColorScheme scheme) {
    final model = widget.model;
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: const Text('全部板块'),
                selected: model.boardSlug == null,
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                onSelected: (_) => model.selectBoard(null),
              ),
            ),
            for (final board in model.boards)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  avatar: _isImageUrl(board.icon)
                      ? ClipOval(
                          child: SizedBox.square(
                            dimension: 18,
                            child: MediaImage(
                              source: board.icon,
                              cache: widget.images,
                            ),
                          ),
                        )
                      : null,
                  label: Text(board.name),
                  selected: model.boardSlug == board.slug,
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  onSelected: (_) => model.selectBoard(board.slug),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedBody(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme, {
    required bool showHighlights,
    required List<CommunityPost> pinnedItems,
    required List<CommunityPost> regularItems,
  }) {
    final model = widget.model;
    if (model.loading && model.items.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 88),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, _) => const ShimmerSweep(child: ForumPostSkeleton()),
      );
    }
    if (model.error != null && model.items.isEmpty) {
      return StatePanel(message: model.error!, action: model.refresh);
    }

    return CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (model.selectedBoard != null)
          SliverToBoxAdapter(
            child: _buildSelectedBoardBanner(
              context,
              theme,
              scheme,
              model.selectedBoard!,
            ),
          ),
        if (showHighlights)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: _ForumHighlightsBanner(
                highlights: model.highlights,
                images: widget.images,
                onTap: _openHighlight,
              ),
            ),
          ),
        if (pinnedItems.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
              child: _buildPinnedGroupCard(theme, scheme, pinnedItems),
            ),
          ),
        if (model.subjects.isNotEmpty && model.boardSlug == null)
          SliverToBoxAdapter(child: _buildSubjectStrip(theme, scheme)),
        if (model.items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: StatePanel(message: '这个分区暂时没有讨论'),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 88),
            sliver: SliverList.separated(
              itemCount:
                  regularItems.length +
                  (model.loading || model.error != null ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                if (index >= regularItems.length) {
                  if (model.error != null) {
                    return Center(
                      child: TextButton.icon(
                        onPressed: model.loadNext,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('加载失败，点击重试'),
                      ),
                    );
                  }
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                return _buildTopicCard(
                  context,
                  theme,
                  scheme,
                  regularItems[index],
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildSubjectStrip(ThemeData theme, ColorScheme scheme) {
    final model = widget.model;
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
        child: Row(
          children: [
            for (final subject in model.subjects)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Material(
                  color: model.subjectId == subject.id
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHigh.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => model.selectSubject(subject.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '#${subject.name}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: model.subjectId == subject.id
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                          if (subject.postCount > 0) ...[
                            const SizedBox(width: 4),
                            Text(
                              '${subject.postCount}',
                              style: TextStyle(
                                fontSize: 11,
                                color: model.subjectId == subject.id
                                    ? scheme.onPrimaryContainer.withValues(
                                        alpha: 0.75,
                                      )
                                    : scheme.onSurfaceVariant.withValues(
                                        alpha: 0.65,
                                      ),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Miyoushe / TapTap-style compact pinned topics box so pinned threads never
  /// monopolize the entire first viewport.
  Widget _buildPinnedGroupCard(
    ThemeData theme,
    ColorScheme scheme,
    List<CommunityPost> pinned,
  ) {
    final canCollapse = pinned.length > 2;
    final visible = canCollapse && !_pinnedExpanded
        ? pinned.take(2).toList(growable: false)
        : pinned;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        key: const ValueKey('community-pinned-group'),
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: Column(
          children: [
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 14,
                  endIndent: 14,
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              InkWell(
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? const Radius.circular(16) : Radius.zero,
                  bottom: (!canCollapse && i == visible.length - 1)
                      ? const Radius.circular(16)
                      : Radius.zero,
                ),
                onTap: () => widget.onOpen(visible[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9.5,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '置顶',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          visible[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (visible[i].plate.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          visible[i].plate,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (canCollapse) ...[
              Divider(
                height: 1,
                indent: 14,
                endIndent: 14,
                color: scheme.outlineVariant.withValues(alpha: 0.35),
              ),
              InkWell(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(16),
                ),
                onTap: () => setState(() => _pinnedExpanded = !_pinnedExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _pinnedExpanded ? '收起置顶' : '展开全部 ${pinned.length} 条置顶',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        _pinnedExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static final RegExp _markupPattern = RegExp(
    r'<[^>]*>|\[(?:g=|/?[a-zA-Z]+)[^\]]*\]',
  );
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static String _plainExcerpt(String raw, String title) {
    if (raw.trim().isEmpty) return '';
    final decoded = raw
        .replaceAll(_markupPattern, ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(_whitespacePattern, ' ')
        .trim();
    if (decoded.isEmpty || decoded == title.trim()) return '';
    return decoded;
  }

  Widget _buildTopicCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    CommunityPost post,
  ) {
    final excerpt = _plainExcerpt(post.body, post.title);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
    final hasCover = post.cover.isNotEmpty;
    final sideBySideCover = hasCover && !largeText;
    final timeLabel = post.lastActive.isNotEmpty ? post.lastActive : post.date;

    final textBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (post.isFeatured || post.isQuestion || post.poll != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (post.isFeatured)
                  _badge(
                    '精华',
                    scheme.primaryContainer,
                    scheme.onPrimaryContainer,
                  ),
                if (post.isQuestion)
                  _badge(
                    post.solved ? '已解答' : '提问',
                    post.solved
                        ? scheme.secondaryContainer
                        : scheme.surfaceContainerHigh,
                    post.solved
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                if (post.poll != null)
                  _badge(
                    '${post.poll!.kind.label}投票',
                    scheme.tertiaryContainer,
                    scheme.onTertiaryContainer,
                  ),
              ],
            ),
          ),
        Text(
          post.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            height: 1.36,
          ),
        ),
        if (excerpt.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            excerpt,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              height: 1.44,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: InkWell(
          onTap: () => widget.onOpen(post),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(
                      source: post.avatar,
                      images: widget.images,
                      size: 30,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              post.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (post.authorLevel != null &&
                              post.authorLevel! > 0) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Lv.${post.authorLevel}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                          if (timeLabel.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                timeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant.withValues(
                                    alpha: 0.74,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (post.plate.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8.5,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          post.plate,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                if (sideBySideCover)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: textBlock),
                      const SizedBox(width: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox.square(
                          dimension: 84,
                          child: MediaImage(
                            source: post.cover,
                            cache: widget.images,
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  textBlock,
                  if (hasCover) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: MediaImage(
                          source: post.cover,
                          cache: widget.images,
                        ),
                      ),
                    ),
                  ],
                ],
                if (post.poll != null) ...[
                  const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.poll_outlined,
                          size: 14,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${post.poll!.voterCount} 人参与投票${post.poll!.ended ? ' · 已结束' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (post.topicSubject.isNotEmpty || post.tags.isNotEmpty)
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          child: Row(
                            children: [
                              if (post.topicSubject.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: _tagChip(
                                    scheme,
                                    '#${post.topicSubject}',
                                    primary: true,
                                  ),
                                ),
                              for (final tag in post.tags.take(3))
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: _tagChip(scheme, '#$tag'),
                                ),
                            ],
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (post.views > 0)
                          _metric(
                            scheme,
                            Icons.visibility_outlined,
                            '${post.views}',
                          ),
                        if (post.score > 0)
                          _metric(
                            scheme,
                            Icons.thumb_up_outlined,
                            '${post.score}',
                          ),
                        _metric(
                          scheme,
                          Icons.chat_bubble_outline_rounded,
                          '${post.replies}',
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tagChip(ColorScheme scheme, String label, {bool primary = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2.5),
        decoration: BoxDecoration(
          color: primary
              ? scheme.primaryContainer.withValues(alpha: 0.65)
              : scheme.secondaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            height: 1.15,
            fontWeight: FontWeight.w600,
            color: primary
                ? scheme.onPrimaryContainer
                : scheme.onSecondaryContainer,
          ),
        ),
      );

  Widget _buildSelectedBoardBanner(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    ForumBoard board,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            if (_isImageUrl(board.icon)) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                  dimension: 38,
                  child: MediaImage(source: board.icon, cache: widget.images),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${board.name} · ${board.topicCount} 帖',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (board.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        board.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: widget.model.boardFollowBusy
                  ? null
                  : () async {
                      if (!widget.model.isLoggedIn) {
                        widget.onLogin?.call();
                        return;
                      }
                      final ok = await widget.model.toggleSelectedBoardFollow();
                      if (!context.mounted) return;
                      if (!ok && widget.model.boardActionError != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(widget.model.boardActionError!),
                          ),
                        );
                      }
                    },
              icon: Icon(board.followed ? Icons.check : Icons.add, size: 16),
              label: Text(board.followed ? '已关注' : '关注'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
    ),
  );

  Widget _metric(ColorScheme scheme, IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        icon,
        size: 14,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.82),
      ),
      const SizedBox(width: 3.5),
      Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.88),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class _ForumHighlightsBanner extends StatefulWidget {
  const _ForumHighlightsBanner({
    required this.highlights,
    required this.images,
    required this.onTap,
  });

  final List<ForumHighlight> highlights;
  final MediaImageCache images;
  final ValueChanged<ForumHighlight> onTap;

  @override
  State<_ForumHighlightsBanner> createState() => _ForumHighlightsBannerState();
}

class _ForumHighlightsBannerState extends State<_ForumHighlightsBanner> {
  PageController? _controller;
  double _currentFraction = 1.0;
  int _index = 0;

  PageController _ensureController(double fraction) {
    if (_controller == null || (_currentFraction - fraction).abs() > 0.001) {
      _controller?.dispose();
      _currentFraction = fraction;
      _controller = PageController(
        initialPage: _index,
        viewportFraction: fraction,
      );
    }
    return _controller!;
  }

  @override
  void didUpdateWidget(covariant _ForumHighlightsBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= widget.highlights.length && widget.highlights.isNotEmpty) {
      _index = 0;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _animateTo(int target) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      ctrl.jumpToPage(target);
    } else {
      unawaited(
        ctrl.animateToPage(
          target,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = widget.highlights.take(5).toList(growable: false);
    if (items.isEmpty) return const SizedBox.shrink();
    final multiple = items.length > 1;
    final fraction = multiple ? 0.925 : 1.0;
    final controller = _ensureController(fraction);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 168,
          child: PageView.builder(
            controller: controller,
            padEnds: false,
            itemCount: items.length,
            onPageChanged: (next) => setState(() => _index = next),
            itemBuilder: (context, i) {
              final item = items[i];
              final leftPad = i == 0 ? 10.0 : 4.5;
              final rightPad = !multiple
                  ? 10.0
                  : (i == items.length - 1 ? 10.0 : 4.5);
              return Padding(
                padding: EdgeInsets.only(left: leftPad, right: rightPad),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: AppTheme.cardShadowOf(scheme),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Material(
                      color: scheme.surfaceContainerHigh,
                      child: InkWell(
                        onTap: () => widget.onTap(item),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (item.coverImage.isNotEmpty)
                              MediaImage(
                                source: item.coverImage,
                                cache: widget.images,
                              )
                            else
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      scheme.primaryContainer,
                                      scheme.secondaryContainer,
                                    ],
                                  ),
                                ),
                              ),
                            if (item.coverImage.isNotEmpty)
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: [0.20, 0.44, 0.65, 0.84, 1.0],
                                    colors: [
                                      Color(0x000A0A10),
                                      Color(0x140A0A10),
                                      Color(0x570A0A10),
                                      Color(0xAD0A0A10),
                                      Color(0xDB0A0A10),
                                    ],
                                  ),
                                ),
                              ),
                            Positioned(
                              left: 15,
                              right: 15,
                              bottom: 13,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8.5,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: item.coverImage.isNotEmpty
                                          ? Colors.white.withValues(alpha: 0.22)
                                          : scheme.onPrimaryContainer
                                                .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      item.boardName.isNotEmpty
                                          ? item.boardName
                                          : '社区精选',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: item.coverImage.isNotEmpty
                                            ? Colors.white
                                            : scheme.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      height: 1.32,
                                      fontWeight: FontWeight.w700,
                                      color: item.coverImage.isNotEmpty
                                          ? Colors.white
                                          : scheme.onPrimaryContainer,
                                    ),
                                  ),
                                  if (item.recommendation.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      item.recommendation,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: item.coverImage.isNotEmpty
                                            ? Colors.white.withValues(
                                                alpha: 0.86,
                                              )
                                            : scheme.onPrimaryContainer
                                                  .withValues(alpha: 0.82),
                                      ),
                                    ),
                                  ],
                                ],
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
          ),
        ),
        if (multiple)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < items.length; i++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _animateTo(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 2,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        width: i == _index ? 18 : 6,
                        height: 5.5,
                        decoration: BoxDecoration(
                          color: i == _index
                              ? scheme.primary
                              : scheme.outlineVariant.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
