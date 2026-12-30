import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/message_summary.dart';
import 'message_time.dart';

class MessageListTile extends StatelessWidget {
  const MessageListTile({
    super.key,
    required this.message,
    required this.images,
    required this.onTap,
    required this.conversation,
    this.onLongPress,
  });
  final MessageSummary message;
  final MediaImageCache images;
  final VoidCallback onTap;
  final bool conversation;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
    final date = Text(
      formatMessageTime(message.date),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final name = Text(
      message.title,
      maxLines: largeText ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium?.copyWith(
        fontWeight: message.unread ? FontWeight.w600 : FontWeight.w500,
      ),
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      minVerticalPadding: 12,
      leading: Badge(
        isLabelVisible: message.unread,
        child: conversation || message.avatar.isNotEmpty
            ? UserAvatar(source: message.avatar, images: images, size: 48)
            : CircleAvatar(
                radius: 24,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  Icons.notifications_none,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
      ),
      title: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, date],
            )
          : Row(
              children: [
                Expanded(child: name),
                if (message.date.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  date,
                ],
              ],
            ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          message.body,
          maxLines: largeText ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
