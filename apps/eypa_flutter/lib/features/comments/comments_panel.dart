import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/content_report_dialog.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/smiley_rich_text.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/user_profile.dart';
import 'comment_editor.dart';
import 'comments_view_model.dart';

class CommentsPanel extends StatefulWidget {
  const CommentsPanel({
    super.key,
    required this.model,
    required this.images,
    required this.onLogin,
    this.showComposer = true,
  });

  final CommentsViewModel model;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final bool showComposer;

  @override
  State<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends State<CommentsPanel> {
  final GlobalKey _highlightedCommentKey = GlobalKey();
  int? _scrolledCommentId;

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onModelOrCommentsChanged);
    widget.model.comments.addListener(_onModelOrCommentsChanged);
    _onModelOrCommentsChanged();
  }

  @override
  void didUpdateWidget(covariant CommentsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      oldWidget.model.removeListener(_onModelOrCommentsChanged);
      oldWidget.model.comments.removeListener(_onModelOrCommentsChanged);
      _scrolledCommentId = null;
      widget.model.addListener(_onModelOrCommentsChanged);
      widget.model.comments.addListener(_onModelOrCommentsChanged);
      _onModelOrCommentsChanged();
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModelOrCommentsChanged);
    widget.model.comments.removeListener(_onModelOrCommentsChanged);
    super.dispose();
  }

  void _onModelOrCommentsChanged() {
    if (widget.model.initialCommentId != null &&
        widget.model.comments.started &&
        !widget.model.comments.loading) {
      widget.model.focusInitialComment();
    }
    final targetId = widget.model.highlightedCommentId;
    if (targetId != null && _scrolledCommentId != targetId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final currentTarget = widget.model.highlightedCommentId;
        if (currentTarget == null || _scrolledCommentId == currentTarget) {
          return;
        }
        final targetContext = _highlightedCommentKey.currentContext;
        if (targetContext == null) return;
        _scrolledCommentId = currentTarget;
        Scrollable.ensureVisible(
          targetContext,
          duration: const Duration(milliseconds: 250),
          alignment: 0.2,
        );
      });
    }
  }

  void _edit({Comment? editing, Comment? replying}) => showCommentEditor(
    context,
    model: widget.model,
    onLogin: widget.onLogin,
    editing: editing,
    replying: replying,
  );

  Future<void> _delete(Comment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除评论'),
        content: const Text('这条评论及其回复将被删除，删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await widget.model.delete(comment);
  }

  Future<void> _accept(Comment comment) async {
    final ok = await widget.model.accept(comment);
    if (mounted && ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已采纳为最佳回答')));
    }
  }

  Future<void> _report(Comment comment) async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final ok = await showContentReportDialog(
      context,
      kind: widget.model.forum
          ? ReportTargetKind.reply
          : ReportTargetKind.comment,
      currentIdentityGeneration: () => widget.model.session.generation,
      onSubmit: (reason, detail) =>
          widget.model.reportComment(comment, reason: reason, detail: detail),
    );
    if (mounted && ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('举报已提交')));
    }
  }

  void _replies(Comment comment) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * .82,
      child: _CommentRepliesSheet(
        model: widget.model,
        parentId: comment.id,
        commentBuilder: (item) => _comment(item, includeReplies: false),
      ),
    ),
  );

  void _openImageViewer(List<String> sources, int initialIndex) {
    if (sources.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _CommentImageViewerScreen(
          sources: sources,
          images: widget.images,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  Widget _commentImages(List<String> sources) {
    final single = sources.length == 1;
    final tileSize = single ? 140.0 : 88.0;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < sources.length; i++)
            GestureDetector(
              key: ValueKey('comment-inline-image-$i'),
              onTap: () => _openImageViewer(sources, i),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: tileSize,
                  height: tileSize,
                  child: MediaImage(
                    source: sources[i],
                    cache: widget.images,
                    decodeWidth: 480,
                    semanticLabel: '评论图片 ${i + 1}',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _badge(String label, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: fg),
    ),
  );

  bool _hasMenuActions(Comment comment) {
    final model = widget.model;
    final mine = model.owns(comment);
    if (mine && (model.canEdit || model.canDelete)) return true;
    if (model.canPinComment(comment)) return true;
    if (model.canAcceptReplies &&
        comment.parentId == 0 &&
        !comment.isAccepted &&
        !comment.authorGuest) {
      return true;
    }
    return !mine && model.canReport;
  }

  List<PopupMenuEntry<String>> _menuItems(Comment comment) {
    final model = widget.model;
    final mine = model.owns(comment);
    return [
      if (mine && model.canEdit)
        const PopupMenuItem(value: 'edit', child: Text('编辑')),
      if (mine && model.canDelete)
        const PopupMenuItem(value: 'delete', child: Text('删除')),
      if (model.canPinComment(comment))
        PopupMenuItem(
          value: 'sticky',
          child: Text(comment.isSticky ? '取消置顶' : '置顶'),
        ),
      if (model.canAcceptReplies &&
          comment.parentId == 0 &&
          !comment.isAccepted &&
          !comment.authorGuest)
        const PopupMenuItem(value: 'accept', child: Text('采纳回答')),
      if (!mine && model.canReport)
        const PopupMenuItem(value: 'report', child: Text('举报')),
    ];
  }

  void _handleMenuAction(Comment comment, String action) {
    switch (action) {
      case 'edit':
        _edit(editing: comment);
      case 'delete':
        _delete(comment);
      case 'sticky':
        widget.model.toggleSticky(comment);
      case 'accept':
        _accept(comment);
      case 'report':
        _report(comment);
    }
  }

  int? _highlightedChildIdFor(Comment parent) {
    final targetId = widget.model.highlightedCommentId;
    if (targetId == null) return null;
    for (final child in parent.children) {
      if (child.id == targetId) return targetId;
    }
    return null;
  }

  Widget _comment(Comment comment, {bool includeReplies = true}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final totalReplies = comment.children.length + comment.remainingReplies;
    final dateLabel = comment.editedAt.isNotEmpty
        ? (comment.date.isNotEmpty ? '${comment.date} · 已编辑' : '已编辑')
        : comment.date;

    final rowBody = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: UserAvatar(
            source: comment.avatar,
            images: widget.images,
            size: 34,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1) Author line + inline tags + top-right compact more menu
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            comment.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (comment.authorGuest) ...[
                          const SizedBox(width: 5),
                          _badge(
                            '访客',
                            scheme.surfaceContainerHigh,
                            scheme.onSurfaceVariant,
                          ),
                        ] else if (comment.authorLevel != null &&
                            comment.authorLevel! > 0) ...[
                          const SizedBox(width: 5),
                          _badge(
                            'Lv.${comment.authorLevel}',
                            scheme.secondaryContainer,
                            scheme.onSecondaryContainer,
                          ),
                        ],
                        if (comment.isSticky) ...[
                          const SizedBox(width: 5),
                          _badge(
                            '置顶',
                            scheme.primaryContainer,
                            scheme.onPrimaryContainer,
                          ),
                        ],
                        if (comment.isAccepted) ...[
                          const SizedBox(width: 5),
                          _badge(
                            '已采纳',
                            scheme.tertiaryContainer,
                            scheme.onTertiaryContainer,
                          ),
                        ],
                        if (comment.isHighlighted) ...[
                          const SizedBox(width: 5),
                          _badge(
                            '精选',
                            scheme.secondaryContainer,
                            scheme.onSecondaryContainer,
                          ),
                        ],
                        if (comment.pending) ...[
                          const SizedBox(width: 5),
                          _badge(
                            '待审',
                            scheme.surfaceContainerHighest,
                            scheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (comment.floorNo != null && comment.floorNo! > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        '#${comment.floorNo}',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: 0.72,
                          ),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  _ModelSelector<(bool, bool)>(
                    listenable: widget.model,
                    selector: () =>
                        (_hasMenuActions(comment), widget.model.busy),
                    builder: (_, state, _) {
                      final (hasActions, busy) = state;
                      if (!hasActions) return const SizedBox.shrink();
                      return PopupMenuButton<String>(
                        tooltip: '评论操作',
                        enabled: !busy,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 112),
                        onSelected: (val) => _handleMenuAction(comment, val),
                        itemBuilder: (_) => _menuItems(comment),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 2, 4, 2),
                          child: Icon(
                            Icons.more_horiz_rounded,
                            size: 17,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.75,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              // 2) Comment body
              if (comment.replyTo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '回复 @${comment.replyTo}',
                    style: TextStyle(
                      color: scheme.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              if (comment.text.isNotEmpty)
                SmileyRichText(
                  text: comment.text,
                  parts: comment.parts,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14.5,
                    height: 1.45,
                    color: scheme.onSurface,
                  ),
                  selectable: true,
                  highlightMentions: true,
                ),
              if (comment.images.isNotEmpty) _commentImages(comment.images),
              const SizedBox(height: 6),
              // 3) Ergonomic single-line footer: Date + Reply on left, Like on right
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        if (dateLabel.isNotEmpty) ...[
                          Flexible(
                            child: Text(
                              dateLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.74,
                                ),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        _ModelSelector<bool>(
                          listenable: widget.model,
                          selector: () => widget.model.busy,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Text(
                              '回复',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          builder: (_, busy, child) => InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: busy ? null : () => _edit(replying: comment),
                            child: child,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Semantics(
                    button: true,
                    label: comment.isLiked ? '取消点赞' : '点赞',
                    child: Tooltip(
                      message: comment.isLiked ? '取消点赞' : '点赞',
                      child: _ModelSelector<bool>(
                        listenable: widget.model,
                        selector: () => widget.model.busy,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                comment.isLiked
                                    ? Icons.thumb_up_rounded
                                    : Icons.thumb_up_outlined,
                                size: 15.5,
                                color: comment.isLiked
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant.withValues(
                                        alpha: 0.8,
                                      ),
                              ),
                              if (comment.likes > 0) ...[
                                const SizedBox(width: 4),
                                Text(
                                  '${comment.likes}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: comment.isLiked
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        builder: (_, busy, child) => InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: busy
                              ? null
                              : () {
                                  if (!widget.model.isLoggedIn) {
                                    widget.onLogin();
                                  } else {
                                    widget.model.like(comment);
                                  }
                                },
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // 4) Inline nested reply preview block (Bilibili / PiliPlus style)
              if (includeReplies && totalReplies > 0)
                _ModelSelector<(bool, bool, int?)>(
                  listenable: widget.model,
                  selector: () => (
                    widget.model.loadingChildParents.contains(comment.id),
                    widget.model.expandedThreadRootId == comment.id,
                    _highlightedChildIdFor(comment),
                  ),
                  builder: (_, state, _) {
                    final (loadingMore, isExpandedThread, highlightedChildId) =
                        state;
                    final visibleChildren = isExpandedThread
                        ? comment.children
                        : comment.children.take(2);
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Material(
                        color: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.52,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: comment.children.isNotEmpty
                              ? () => _replies(comment)
                              : loadingMore
                              ? null
                              : () => widget.model.loadMoreReplies(comment),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7.5,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final child in visibleChildren)
                                  _buildInlineReplyPreview(
                                    child,
                                    scheme,
                                    isHighlightedChild:
                                        highlightedChildId == child.id,
                                  ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (loadingMore) ...[
                                      const SizedBox.square(
                                        dimension: 12,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Text(
                                      comment.children.isNotEmpty
                                          ? '共 $totalReplies 条回复'
                                          : '展开 ${comment.remainingReplies} 条回复',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 15,
                                      color: scheme.primary,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );

    return _ModelSelector<bool>(
      listenable: widget.model,
      selector: () => widget.model.highlightedCommentId == comment.id,
      child: rowBody,
      builder: (_, isHighlightedTarget, child) {
        final content = Padding(
          padding: EdgeInsets.symmetric(
            vertical: 10,
            horizontal: isHighlightedTarget ? 8 : 0,
          ),
          child: child,
        );
        if (!isHighlightedTarget) return content;
        final highlightedBox = Container(
          key: ValueKey('comment-highlighted-${comment.id}'),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: scheme.primary.withValues(alpha: 0.45)),
          ),
          child: content,
        );
        return includeReplies
            ? KeyedSubtree(key: _highlightedCommentKey, child: highlightedBox)
            : highlightedBox;
      },
    );
  }

  Widget _buildInlineReplyPreview(
    Comment child,
    ColorScheme scheme, {
    required bool isHighlightedChild,
  }) {
    final text = Text.rich(
      maxLines: isHighlightedChild ? 4 : 2,
      overflow: TextOverflow.ellipsis,
      TextSpan(
        style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurface),
        children: [
          TextSpan(
            text: '${child.author}：',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (child.text.trim().isEmpty && child.images.isNotEmpty)
            const TextSpan(text: '[图片]')
          else
            ...buildMentionTextSpans(
              child.text,
              mentionStyle: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
    if (!isHighlightedChild) {
      return Padding(padding: const EdgeInsets.only(bottom: 4), child: text);
    }
    return KeyedSubtree(
      key: _highlightedCommentKey,
      child: Container(
        key: ValueKey('comment-highlighted-${child.id}'),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.5)),
        ),
        child: text,
      ),
    );
  }

  Widget _buildHeaderAndBanners(ThemeData theme, ColorScheme scheme) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
        child: Row(
          children: [
            PopupMenuButton<CommentSort>(
              initialValue: widget.model.sort,
              tooltip: '评论排序',
              onSelected: (sort) => widget.model.filter(order: sort),
              itemBuilder: (_) => const [
                PopupMenuItem(value: CommentSort.recent, child: Text('最新评论')),
                PopupMenuItem(value: CommentSort.popular, child: Text('最热评论')),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.model.sort == CommentSort.recent ? '最新评论' : '最热评论',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.unfold_more_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            if (widget.model.canFilterByAuthor)
              FilterChip(
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                label: const Text('只看作者'),
                selected: widget.model.authorOnly,
                onSelected: (value) => widget.model.filter(onlyAuthor: value),
              ),
          ],
        ),
      ),
      if (widget.model.pendingSubmitted)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '评论已提交，将在审核通过后公开显示',
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
        ),
      if (widget.model.error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            widget.model.error!,
            style: TextStyle(fontSize: 13, color: scheme.error),
          ),
        ),
    ],
  );

  Widget _buildComposerFooter(ColorScheme scheme) => DecoratedBox(
    decoration: BoxDecoration(
      color: scheme.surface,
      border: Border(
        top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: SizedBox(
        width: double.infinity,
        child: TextButton.icon(
          onPressed: widget.model.busy ? null : () => _edit(),
          style: TextButton.styleFrom(
            backgroundColor: scheme.surfaceContainer,
            foregroundColor: scheme.onSurfaceVariant,
            minimumSize: const Size(0, 40),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(
            widget.model.isLoggedIn ? '说点什么…' : '登录后参与评论…',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        ListenableBuilder(
          listenable: widget.model,
          builder: (_, _) => _buildHeaderAndBanners(theme, scheme),
        ),
        Expanded(
          child: PagedList<Comment>(
            model: widget.model.comments,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            separatorBuilder: (_, _) => Divider(
              height: 1,
              indent: 45,
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
            emptyMessage: '还没有评论，来聊聊吧',
            skeletonCount: 5,
            skeletonBuilder: (_) => const AvatarRowSkeleton(
              card: false,
              avatarSize: 32,
              lines: 3,
              padding: EdgeInsets.symmetric(vertical: 12),
            ),
            itemBuilder: (_, comment) => _comment(comment),
          ),
        ),
        if (widget.showComposer)
          ListenableBuilder(
            listenable: widget.model,
            builder: (_, _) => _buildComposerFooter(scheme),
          ),
      ],
    );
  }
}

class _ModelSelector<T> extends StatefulWidget {
  const _ModelSelector({
    required this.listenable,
    required this.selector,
    required this.builder,
    this.child,
  });

  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T value, Widget? child) builder;
  final Widget? child;

  @override
  State<_ModelSelector<T>> createState() => _ModelSelectorState<T>();
}

class _ModelSelectorState<T> extends State<_ModelSelector<T>> {
  late T _value = widget.selector();

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _ModelSelector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
    }
    _value = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final next = widget.selector();
    if (next != _value) {
      setState(() => _value = next);
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _value, widget.child);
}

class _CommentRepliesSheet extends StatefulWidget {
  const _CommentRepliesSheet({
    required this.model,
    required this.parentId,
    required this.commentBuilder,
  });

  final CommentsViewModel model;
  final int parentId;
  final Widget Function(Comment comment) commentBuilder;

  @override
  State<_CommentRepliesSheet> createState() => _CommentRepliesSheetState();
}

class _CommentRepliesSheetState extends State<_CommentRepliesSheet> {
  late Listenable _mergedListenable;
  int? _cachedParentIndex;

  @override
  void initState() {
    super.initState();
    _mergedListenable = Listenable.merge([widget.model, widget.model.comments]);
  }

  @override
  void didUpdateWidget(covariant _CommentRepliesSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      _mergedListenable = Listenable.merge([
        widget.model,
        widget.model.comments,
      ]);
      _cachedParentIndex = null;
    } else if (oldWidget.parentId != widget.parentId) {
      _cachedParentIndex = null;
    }
  }

  Comment? _resolveParent() {
    final items = widget.model.comments.items;
    final cachedIndex = _cachedParentIndex;
    if (cachedIndex != null &&
        cachedIndex >= 0 &&
        cachedIndex < items.length &&
        items[cachedIndex].id == widget.parentId) {
      return items[cachedIndex];
    }
    for (var i = 0; i < items.length; i++) {
      if (items[i].id == widget.parentId) {
        _cachedParentIndex = i;
        return items[i];
      }
    }
    _cachedParentIndex = null;
    return null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    key: const ValueKey('comment-replies-sheet-builder'),
    listenable: _mergedListenable,
    builder: (context, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final current = _resolveParent();
      if (current == null) {
        return const StatePanel(message: '评论已更新，请返回重新查看');
      }
      final children = current.children;
      final loadingMore = widget.model.loadingChildParents.contains(current.id);
      final totalCount = children.length + current.remainingReplies;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              totalCount > 0 ? '评论回复 ($totalCount)' : '评论回复',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              itemCount:
                  children.length + 1 + (current.remainingReplies > 0 ? 1 : 0),
              separatorBuilder: (_, index) => Divider(
                height: 1,
                indent: index == 0 ? 0 : 46,
                thickness: index == 0 ? 1 : 0.7,
                color: scheme.outlineVariant.withValues(
                  alpha: index == 0 ? 0.45 : 0.28,
                ),
              ),
              itemBuilder: (_, index) {
                if (index == 0) {
                  return widget.commentBuilder(current);
                }
                final childIndex = index - 1;
                if (childIndex < children.length) {
                  return widget.commentBuilder(children[childIndex]);
                }
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: loadingMore
                          ? null
                          : () => widget.model.loadMoreReplies(current),
                      icon: loadingMore
                          ? const SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.expand_more_rounded, size: 18),
                      label: Text('展开更多回复 (${current.remainingReplies})'),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

class _CommentImageViewerScreen extends StatefulWidget {
  const _CommentImageViewerScreen({
    required this.sources,
    required this.images,
    required this.initialIndex,
  });

  final List<String> sources;
  final MediaImageCache images;
  final int initialIndex;

  @override
  State<_CommentImageViewerScreen> createState() =>
      _CommentImageViewerScreenState();
}

class _CommentImageViewerScreenState extends State<_CommentImageViewerScreen> {
  late int _index = widget.initialIndex.clamp(0, widget.sources.length - 1);
  late final PageController _controller = PageController(initialPage: _index);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.sources.length}'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.sources.length,
        onPageChanged: (value) => setState(() => _index = value),
        itemBuilder: (_, index) => InteractiveViewer(
          minScale: 0.8,
          maxScale: 4,
          child: Center(
            child: MediaImage(
              source: widget.sources[index],
              cache: widget.images,
              fit: BoxFit.contain,
              decodeWidth: 1600,
              priority: index == _index
                  ? ImageLoadPriority.foreground
                  : ImageLoadPriority.background,
            ),
          ),
        ),
      ),
    );
  }
}
