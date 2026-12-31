import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/message_summary.dart';
import '../resources/resource_body.dart';
import 'notice_view_model.dart';
import 'message_time.dart';

class NoticeScreen extends StatefulWidget {
  const NoticeScreen({
    super.key,
    required this.model,
    required this.images,
    this.onOpenTarget,
  });
  final NoticeViewModel model;
  final MediaImageCache images;
  final VoidCallback? onOpenTarget;
  @override
  State<NoticeScreen> createState() => _NoticeScreenState();
}

class _NoticeScreenState extends State<NoticeScreen> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  String _targetActionLabel(NotificationTargetKind kind) => switch (kind) {
    NotificationTargetKind.article => '前往查看作品',
    NotificationTargetKind.topic => '前往查看帖子',
    NotificationTargetKind.order => '查看订单详情',
    NotificationTargetKind.afterSale => '查看售后详情',
    NotificationTargetKind.moderation => '前往举报与处罚记录',
    NotificationTargetKind.none => '查看关联内容',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('通知')),
    body: ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final message = widget.model.message;
        if (message == null) {
          return const StatePanel(message: '登录状态已改变，请返回后重新打开通知');
        }
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(formatMessageTime(message.date, includeTime: true)),
                  const SizedBox(height: 24),
                  if (message.contentHtml.isNotEmpty)
                    ResourceBody(
                      content: message.contentHtml,
                      images: widget.images,
                    )
                  else
                    SelectableText(message.body),
                  if (widget.onOpenTarget != null &&
                      message.targetKind != NotificationTargetKind.none &&
                      (message.targetKind ==
                              NotificationTargetKind.moderation ||
                          message.targetId != null)) ...[
                    const SizedBox(height: 28),
                    FilledButton.tonalIcon(
                      key: const ValueKey('notice-open-target'),
                      onPressed: widget.onOpenTarget,
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(_targetActionLabel(message.targetKind)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
