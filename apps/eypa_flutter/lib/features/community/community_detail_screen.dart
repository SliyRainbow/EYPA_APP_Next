import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/clipboard_utils.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/confirm_dialog.dart';
import '../../design_system/components/content_report_dialog.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/smiley_rich_text.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/user_profile.dart';
import '../resources/resource_body.dart';
import 'community_detail_view_model.dart';
import 'topic_composer_screen.dart';

class CommunityDetailScreen extends StatefulWidget {
  const CommunityDetailScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onAuthor,
    required this.onComments,
    required this.onLogin,
    this.onOpenTopic,
    this.onOpenTag,
  });

  final CommunityDetailViewModel model;
  final MediaImageCache images;
  final ValueChanged<int> onAuthor;
  final VoidCallback onComments, onLogin;
  final ValueChanged<CommunityPost>? onOpenTopic;
  final ValueChanged<String>? onOpenTag;

  @override
  State<CommunityDetailScreen> createState() => _CommunityDetailScreenState();
}

class _CommunityDetailScreenState extends State<CommunityDetailScreen> {
  @override
  void initState() {
    super.initState();
    widget.model.load();
  }

  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  void _vote(bool positive) {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
    } else {
      widget.model.vote(positive);
    }
  }

  void _favorite() {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
    } else {
      widget.model.toggleFavorite();
    }
  }

  Future<void> _editTopic() async {
    final post = widget.model.post;
    if (post == null) return;
    final boards = await widget.model.ensureBoards();
    if (!mounted) return;
    await Navigator.of(context).push<CommunityPost>(
      MaterialPageRoute(
        builder: (_) => TopicComposerScreen(
          boards: boards,
          editingPost: post,
          smileyCategories: widget.model.smileyCategories,
          imagePicker: widget.model.imagePicker,
          onUploadImage: widget.model.uploadTopicImage,
          imageCache: widget.images,
          onSearchMentionUsers: widget.model.profiles == null
              ? null
              : widget.model.searchMentionUsers,
          onUpdate: widget.model.updateTopic,
        ),
      ),
    );
  }

  Future<void> _deleteTopic() async {
    final confirmed = await showConfirmDialog(
      context,
      title: '删除帖子',
      content: '删除后帖子将不再展示，确定要删除吗？',
      confirmLabel: '删除',
    );
    if (!confirmed || !mounted) return;
    final ok = await widget.model.deleteTopic();
    if (mounted && ok) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _reportTopic() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final ok = await showContentReportDialog(
      context,
      kind: ReportTargetKind.topic,
      currentIdentityGeneration: () => widget.model.session.generation,
      onSubmit: widget.model.reportTopic,
    );
    if (mounted && ok) {
      showAppSnackBar(context, '举报已提交');
    }
  }

  Widget _buildPollCard(
    ThemeData theme,
    ColorScheme scheme,
    CommunityDetailPollState pollState,
  ) {
    final model = widget.model;
    final poll = pollState.poll!;
    final showResults = poll.hasVoted || poll.ended;
    final total = poll.totalOptionVotes;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: AppTheme.cardShadowOf(scheme),
        ),
        child: Card(
          shape: AppTheme.cardShapeOf(scheme, radius: 18),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.poll_outlined, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${poll.kind.label}投票 · ${poll.voterCount} 人参与',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (poll.ended)
                      Text(
                        '已截止',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else if (poll.endAt.isNotEmpty)
                      Text(
                        '截止 ${poll.endAt}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final option in poll.options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _buildPollOptionTile(
                      theme,
                      scheme,
                      poll,
                      option,
                      selectedOptionIds: pollState.selectedOptionIds,
                      showResults: showResults,
                      totalVotes: total,
                    ),
                  ),
                if (!showResults)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: FilledButton.tonal(
                      onPressed:
                          pollState.submitting ||
                              pollState.selectedOptionIds.isEmpty
                          ? null
                          : () {
                              if (!model.isLoggedIn) {
                                widget.onLogin();
                              } else {
                                model.submitPollVote();
                              }
                            },
                      child: pollState.submitting
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('提交投票'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPollOptionTile(
    ThemeData theme,
    ColorScheme scheme,
    ForumPoll poll,
    ForumPollOption option, {
    required Set<int> selectedOptionIds,
    required bool showResults,
    required int totalVotes,
  }) {
    final selected = showResults
        ? poll.votedOptionIds.contains(option.id)
        : selectedOptionIds.contains(option.id);
    final ratio = totalVotes > 0
        ? (option.voteCount / totalVotes).clamp(0.0, 1.0)
        : 0.0;
    final pct = (ratio * 100).round();

    return Material(
      color: selected
          ? scheme.secondaryContainer.withValues(alpha: 0.65)
          : scheme.surfaceContainerHigh.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: showResults
            ? null
            : () => widget.model.togglePollOption(option.id),
        child: Stack(
          children: [
            if (showResults && ratio > 0)
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: ratio,
                  child: ColoredBox(
                    color: scheme.primary.withValues(alpha: 0.14),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    showResults
                        ? (selected
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined)
                        : (poll.kind == ForumPollKind.multiple
                              ? (selected
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded)
                              : (selected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off)),
                    size: 18,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      option.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (showResults)
                    Text(
                      '${option.voteCount} 票 ($pct%)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('帖子'),
        actions: [
          ValueListenableBuilder<CommunityDetailAppBarState>(
            valueListenable: model.appBarListenable,
            builder: (context, appBarState, _) {
              if (appBarState.hasPost && appBarState.isOwnTopic) {
                return PopupMenuButton<String>(
                  tooltip: '帖子操作',
                  enabled: !appBarState.deleting,
                  onSelected: (action) {
                    if (action == 'edit') _editTopic();
                    if (action == 'delete') _deleteTopic();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑帖子')),
                    PopupMenuItem(value: 'delete', child: Text('删除帖子')),
                  ],
                );
              }
              if (appBarState.canReport) {
                return IconButton(
                  tooltip: '举报帖子',
                  onPressed: _reportTopic,
                  icon: const Icon(Icons.flag_outlined),
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
      body: ValueListenableBuilder<CommunityDetailCoreState>(
        valueListenable: model.coreStateListenable,
        builder: (context, coreState, _) {
          final post = coreState.post;
          if (coreState.loading) {
            return const Padding(
              padding: EdgeInsets.all(20),
              child: ShimmerSweep(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBlock(width: 84, height: 20, radius: 999),
                    SizedBox(height: 16),
                    SkeletonBlock(height: 24),
                    SizedBox(height: 10),
                    SkeletonBlock(width: 220, height: 24),
                    SizedBox(height: 24),
                    ForumPostSkeleton(),
                  ],
                ),
              ),
            );
          }
          if (coreState.error != null) {
            return StatePanel(message: coreState.error!, action: model.load);
          }
          if (post == null) {
            return const SizedBox.shrink();
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            post.plate,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        if (post.isQuestion)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: post.solved
                                  ? scheme.tertiaryContainer
                                  : scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              post.solved ? '提问 · 已解决' : '提问',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: post.solved
                                    ? scheme.onTertiaryContainer
                                    : scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        if (post.isFeatured)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '精华',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onTertiaryContainer,
                              ),
                            ),
                          ),
                        if (post.topicSubject.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '话题 · ${post.topicSubject}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      post.title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                    if (post.tags.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final tag in post.tags)
                            Material(
                              color: scheme.secondaryContainer.withValues(
                                alpha: 0.65,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: ValueKey('community-topic-tag-$tag'),
                                borderRadius: BorderRadius.circular(999),
                                onTap: widget.onOpenTag == null
                                    ? null
                                    : () => widget.onOpenTag!(tag),
                                onLongPress: () => copyToClipboard(
                                  tag,
                                  context: context,
                                  feedbackMessage: '已复制标签 #$tag',
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 36,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '#$tag',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: scheme.onSecondaryContainer,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: UserAvatar(
                        source: post.avatar,
                        images: widget.images,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              post.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (post.authorLevel != null &&
                              post.authorLevel! > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Lv.${post.authorLevel}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '${post.date}${post.views > 0 ? ' · ${post.views} 浏览' : ''}',
                      ),
                      trailing: post.authorId > 0
                          ? const Icon(Icons.chevron_right)
                          : null,
                      onTap: post.authorId > 0
                          ? () => widget.onAuthor(post.authorId)
                          : null,
                    ),
                    const Divider(height: 24),
                    ResourceBody(content: post.body, images: widget.images),
                    ValueListenableBuilder<CommunityDetailPollState>(
                      valueListenable: model.pollListenable,
                      builder: (context, pollState, _) {
                        if (pollState.poll == null) {
                          return const SizedBox.shrink();
                        }
                        return _buildPollCard(theme, scheme, pollState);
                      },
                    ),
                    ValueListenableBuilder<List<ForumHighlightReply>>(
                      valueListenable: model.highlightedRepliesListenable,
                      builder: (context, replies, _) {
                        if (replies.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return _HighlightedRepliesSection(
                          replies: replies,
                          images: widget.images,
                          onComments: widget.onComments,
                        );
                      },
                    ),
                    if (widget.onOpenTopic != null)
                      ValueListenableBuilder<List<CommunityPost>>(
                        valueListenable: model.relatedTopicsListenable,
                        builder: (context, items, _) {
                          if (items.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return _buildRelatedTopicsSection(
                            theme,
                            scheme,
                            items,
                          );
                        },
                      ),
                    ValueListenableBuilder<String?>(
                      valueListenable: model.actionErrorListenable,
                      builder: (context, actionError, _) {
                        if (actionError == null) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: Text(
                            actionError,
                            style: TextStyle(color: scheme.error),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: ValueListenableBuilder<CommunityDetailActionBarState>(
            valueListenable: model.actionBarListenable,
            builder: (context, barState, _) {
              final hasPost = barState.hasPost;
              return Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: '赞同',
                    onPressed: !hasPost || barState.voting
                        ? null
                        : () => _vote(true),
                    icon: Icon(
                      barState.vote == CommunityVote.up
                          ? Icons.thumb_up
                          : Icons.thumb_up_outlined,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(barState.score.toString()),
                  ),
                  IconButton(
                    tooltip: '不赞同',
                    onPressed: !hasPost || barState.voting
                        ? null
                        : () => _vote(false),
                    icon: Icon(
                      barState.vote == CommunityVote.down
                          ? Icons.thumb_down
                          : Icons.thumb_down_outlined,
                    ),
                  ),
                  IconButton(
                    tooltip: barState.isFavorited ? '取消收藏' : '收藏帖子',
                    onPressed: !hasPost || barState.favoriting
                        ? null
                        : _favorite,
                    icon: Icon(
                      barState.isFavorited ? Icons.star : Icons.star_outline,
                      color: barState.isFavorited ? scheme.primary : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: !hasPost ? null : widget.onComments,
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: Text(
                        hasPost && barState.replies > 0
                            ? '查看回复 (${barState.replies})'
                            : '查看回复',
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRelatedTopicsSection(
    ThemeData theme,
    ColorScheme scheme,
    List<CommunityPost> items,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '相关讨论',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: AppTheme.cardShadowOf(scheme),
            ),
            child: Card(
              shape: AppTheme.cardShapeOf(scheme, radius: 16),
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, indent: 14, endIndent: 14),
                    ListTile(
                      dense: true,
                      title: Text(
                        items[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${items[i].plate} · ${items[i].replies} 回复',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: () => widget.onOpenTopic?.call(items[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HighlightedRepliesSection extends StatefulWidget {
  const _HighlightedRepliesSection({
    required this.replies,
    required this.images,
    required this.onComments,
  });

  final List<ForumHighlightReply> replies;
  final MediaImageCache images;
  final VoidCallback onComments;

  @override
  State<_HighlightedRepliesSection> createState() =>
      _HighlightedRepliesSectionState();
}

class _HighlightedRepliesSectionState
    extends State<_HighlightedRepliesSection> {
  List<ForumHighlightReply>? _cachedReplies;
  Color? _cachedMentionColor;
  List<List<InlineSpan>> _mentionSpans = const [];

  void _ensureMentionSpans(Color mentionColor) {
    if (identical(_cachedReplies, widget.replies) &&
        _cachedMentionColor == mentionColor) {
      return;
    }
    _cachedReplies = widget.replies;
    _cachedMentionColor = mentionColor;
    final mentionStyle = TextStyle(
      color: mentionColor,
      fontWeight: FontWeight.w600,
    );
    _mentionSpans = [
      for (final reply in widget.replies)
        buildMentionTextSpans(reply.text, mentionStyle: mentionStyle),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final replies = widget.replies;
    _ensureMentionSpans(scheme.primary);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: AppTheme.cardShadowOf(scheme),
        ),
        child: Card(
          shape: AppTheme.cardShapeOf(scheme, radius: 18),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 18,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '精彩回复',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onComments,
                      child: const Text('查看全部'),
                    ),
                  ],
                ),
                for (var i = 0; i < replies.length; i++) ...[
                  if (i > 0) const Divider(height: 20),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      UserAvatar(
                        source: replies[i].avatar,
                        images: widget.images,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    replies[i].author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (replies[i].floorNo != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '#${replies[i].floorNo}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                const Spacer(),
                                if (replies[i].likes > 0)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.thumb_up_outlined,
                                        size: 13,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        '${replies[i].likes}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text.rich(
                              TextSpan(children: _mentionSpans[i]),
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
