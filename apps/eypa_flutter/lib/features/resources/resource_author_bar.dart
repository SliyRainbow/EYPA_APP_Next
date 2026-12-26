import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/user_avatar.dart';

class ResourceAuthorBar extends StatelessWidget {
  const ResourceAuthorBar({
    super.key,
    required this.name,
    required this.avatar,
    required this.images,
    required this.onOpen,
    required this.onFollow,
    this.subtitle,
    this.following = false,
    this.busy = false,
    this.compact = false,
  });
  final String name, avatar;
  final String? subtitle;
  final MediaImageCache images;
  final VoidCallback? onOpen, onFollow;
  final bool following, busy, compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  UserAvatar(
                    source: avatar,
                    images: images,
                    size: compact ? 34 : 42,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'EYPA 社区' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (subtitle != null && !compact) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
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
        if (onFollow != null) ...[
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: busy ? null : onFollow,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(64, 40),
              side: BorderSide(
                color: following
                    ? theme.colorScheme.outlineVariant
                    : theme.colorScheme.primary,
              ),
              foregroundColor: following
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.primary,
            ),
            child: Text(
              busy
                  ? '请稍候'
                  : following
                  ? '已关注'
                  : '+ 关注',
            ),
          ),
        ],
      ],
    );
  }
}
