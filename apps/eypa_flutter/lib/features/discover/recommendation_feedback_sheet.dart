import 'package:flutter/material.dart';
import '../../domain/models/recommendation_preferences.dart';
import '../../domain/models/resource.dart';

sealed class RecommendationFeedbackAction {
  const RecommendationFeedbackAction();
}

class DismissArticleAction extends RecommendationFeedbackAction {
  const DismissArticleAction(this.resource);
  final Resource resource;
}

class MuteAuthorAction extends RecommendationFeedbackAction {
  const MuteAuthorAction({required this.authorId, required this.authorName});
  final int authorId;
  final String authorName;
}

class MuteTagAction extends RecommendationFeedbackAction {
  const MuteTagAction(this.tag);
  final RecommendationTagRef tag;
}

class RecommendationFeedbackSheet extends StatefulWidget {
  const RecommendationFeedbackSheet({
    super.key,
    required this.resource,
    required this.loadTargets,
    this.currentUserId,
  });

  final Resource resource;
  final Future<RecommendationFeedbackTargets?> Function(int articleId)
  loadTargets;
  final int? currentUserId;

  @override
  State<RecommendationFeedbackSheet> createState() =>
      _RecommendationFeedbackSheetState();
}

class _RecommendationFeedbackSheetState
    extends State<RecommendationFeedbackSheet> {
  RecommendationFeedbackTargets? _targets;
  bool _loadingTargets = true;

  @override
  void initState() {
    super.initState();
    _fetchTargets();
  }

  Future<void> _fetchTargets() async {
    try {
      final result = await widget.loadTargets(widget.resource.id);
      if (!mounted) return;
      setState(() {
        _targets = result;
        _loadingTargets = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingTargets = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final resolvedAuthor = _targets?.author;
    final fallbackAuthorId = widget.resource.authorId;
    final fallbackAuthorName = widget.resource.author.trim();
    final canMuteAuthor = _targets != null
        ? resolvedAuthor != null
        : (fallbackAuthorId > 0 && fallbackAuthorId != widget.currentUserId);
    final authorId = resolvedAuthor?.id ?? fallbackAuthorId;
    final authorName = (resolvedAuthor?.displayName.isNotEmpty ?? false)
        ? resolvedAuthor!.displayName
        : (fallbackAuthorName.isEmpty ? '该作者' : fallbackAuthorName);
    final tags = _targets?.tags ?? const <RecommendationTagRef>[];

    return SafeArea(
      child: Padding(
        key: const ValueKey('recommendation-feedback-sheet'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                widget.resource.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            ListTile(
              key: const ValueKey('feedback-action-dismiss-article'),
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('不感兴趣'),
              subtitle: const Text('隐藏这条内容并减少同类推荐'),
              onTap: () => Navigator.of(
                context,
              ).pop(DismissArticleAction(widget.resource)),
            ),
            if (canMuteAuthor)
              ListTile(
                key: const ValueKey('feedback-action-mute-author'),
                leading: const Icon(Icons.person_off_outlined),
                title: const Text('减少推荐该作者'),
                subtitle: Text(authorName),
                onTap: () => Navigator.of(context).pop(
                  MuteAuthorAction(authorId: authorId, authorName: authorName),
                ),
              ),
            if (_loadingTargets)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Text('正在加载标签选项…'),
                  ],
                ),
              )
            else if (tags.isNotEmpty) ...[
              const Divider(height: 12),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  '减少推荐以下标签',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final tag in tags)
                      ActionChip(
                        key: ValueKey('feedback-action-mute-tag-${tag.id}'),
                        avatar: const Icon(Icons.label_off_outlined, size: 16),
                        label: Text('减少推荐「${tag.name}」'),
                        onPressed: () =>
                            Navigator.of(context).pop(MuteTagAction(tag)),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
