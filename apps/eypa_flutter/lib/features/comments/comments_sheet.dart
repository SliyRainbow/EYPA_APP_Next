import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import 'comments_panel.dart';
import 'comments_view_model.dart';

/// Modal owner of a comments model. Inline panels are owned by their route.
class CommentsSheet extends StatefulWidget {
  const CommentsSheet({
    super.key,
    required this.model,
    required this.images,
    required this.onLogin,
  });
  final CommentsViewModel model;
  final MediaImageCache images;
  final VoidCallback onLogin;
  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .85,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 10, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '评论',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '关闭评论',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            Expanded(
              child: CommentsPanel(
                model: widget.model,
                images: widget.images,
                onLogin: widget.onLogin,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
