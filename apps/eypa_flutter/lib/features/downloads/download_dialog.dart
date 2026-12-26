import 'package:flutter/material.dart';
import 'download_view_model.dart';

class DownloadDialog extends StatefulWidget {
  const DownloadDialog({super.key, required this.model});
  final DownloadViewModel model;
  @override
  State<DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<DownloadDialog> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      if (model.identityInvalid) {
        return AlertDialog(
          title: const Text('登录状态已改变'),
          content: const Text('下载已取消，请重新打开文件后操作。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        );
      }
      return PopScope(
        canPop: !model.busy,
        child: AlertDialog(
          scrollable: true,
          title: Text(model.completed ? '已保存' : '保存文件'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  model.resource.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  model.completed ? '已保存到所选位置' : '中断后重新下载可能计入次数',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (model.busy) ...[
                  const SizedBox(height: 20),
                  LinearProgressIndicator(
                    value: model.total != null && model.total! > 0
                        ? (model.received / model.total!).clamp(0, 1)
                        : null,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    model.received == 0
                        ? '正在准备保存…'
                        : '${(model.received / 1024 / 1024).toStringAsFixed(1)} MiB',
                  ),
                ],
                if (model.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      model.error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (model.busy)
              TextButton(onPressed: model.cancel, child: const Text('取消下载'))
            else
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            if (!model.completed)
              FilledButton(
                onPressed: model.busy ? null : model.save,
                child: Text(model.error == null ? '保存文件' : '重试'),
              ),
          ],
        ),
      );
    },
  );
}
