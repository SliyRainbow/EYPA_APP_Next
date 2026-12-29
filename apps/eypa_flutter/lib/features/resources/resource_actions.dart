import 'package:flutter/material.dart';

class ResourceActionButton extends StatelessWidget {
  const ResourceActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.count = 0,
    this.selected = false,
    this.vertical = false,
  });
  final IconData icon;
  final String label;
  final int count;
  final bool selected, vertical;
  final VoidCallback? onPressed;
  String get _count =>
      count < 10000 ? '$count' : '${(count / 10000).toStringAsFixed(1)}万';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = count > 0 ? _count : label;
    return Semantics(
      button: true,
      label: '$label${count > 0 ? '，$count' : ''}',
      selected: selected,
      excludeSemantics: true,
      onTap: onPressed,
      enabled: onPressed != null,
      child: Tooltip(
        message: label,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size(vertical ? 44 : 42, vertical ? 48 : 44),
            padding: EdgeInsets.symmetric(
              horizontal: vertical ? 6 : 7,
              vertical: vertical ? 8 : 6,
            ),
          ),
          child: vertical
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 25),
                    const SizedBox(height: 6),
                    Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 22),
                    if (count > 0) ...[
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _count,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class ResourceInteractionBar extends StatelessWidget {
  const ResourceInteractionBar({
    super.key,
    required this.onWrite,
    required this.onComments,
    required this.onLike,
    required this.onFavorite,
    required this.onShare,
    this.onDownload,
    required this.liked,
    required this.favorited,
    required this.likes,
    required this.comments,
    this.favorites = 0,
    this.showReactions = true,
    this.onRetryReactions,
    this.showComments = true,
  });
  final VoidCallback onWrite, onComments;
  final VoidCallback? onLike, onFavorite, onShare, onDownload;
  final bool liked, favorited;
  final int likes, comments, favorites;
  final bool showReactions, showComments;
  final VoidCallback? onRetryReactions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: .5),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: onWrite,
                  style: TextButton.styleFrom(
                    backgroundColor: theme.colorScheme.surfaceContainer,
                    foregroundColor: theme.colorScheme.onSurfaceVariant,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(0, 40),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text(
                    '说点什么…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (showReactions)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 68),
                  child: ResourceActionButton(
                    icon: liked
                        ? Icons.thumb_up_rounded
                        : Icons.thumb_up_outlined,
                    label: liked ? '取消点赞' : '点赞',
                    selected: liked,
                    count: likes,
                    onPressed: onLike,
                  ),
                ),
              if (showReactions)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 68),
                  child: ResourceActionButton(
                    icon: favorited ? Icons.star : Icons.star_outline,
                    label: favorited ? '已收藏' : '收藏',
                    selected: favorited,
                    count: favorites,
                    onPressed: onFavorite,
                  ),
                ),
              if (onRetryReactions != null)
                ResourceActionButton(
                  icon: Icons.refresh,
                  label: '重试点赞与收藏状态',
                  onPressed: onRetryReactions,
                ),
              if (showComments)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 68),
                  child: ResourceActionButton(
                    icon: Icons.chat_bubble_outline,
                    label: '查看评论',
                    count: comments,
                    onPressed: onComments,
                  ),
                ),
              if (onDownload != null)
                ResourceActionButton(
                  icon: Icons.download_outlined,
                  label: '下载',
                  onPressed: onDownload,
                ),
              ResourceActionButton(
                icon: Icons.share_outlined,
                label: '分享',
                onPressed: onShare,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
