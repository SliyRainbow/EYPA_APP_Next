import 'package:flutter/material.dart';
import 'profile_view_model.dart';

class ReportUserDialog extends StatefulWidget {
  const ReportUserDialog({
    super.key,
    required this.model,
    required this.identityGeneration,
  });
  final ProfileViewModel model;
  final int identityGeneration;
  @override
  State<ReportUserDialog> createState() => _ReportUserDialogState();
}

class _ReportUserDialogState extends State<ReportUserDialog> {
  final _description = TextEditingController();
  String _reason = '垃圾广告';
  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      if (widget.model.session.generation != widget.identityGeneration) {
        return AlertDialog(
          title: const Text('登录状态已改变'),
          content: const Text('请重新打开举报窗口。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        );
      }
      return PopScope(
        canPop: !widget.model.busy,
        child: AlertDialog(
          scrollable: true,
          title: const Text('举报用户'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _reason,
                decoration: const InputDecoration(labelText: '举报原因'),
                items: ['垃圾广告', '骚扰辱骂', '违规内容', '其他']
                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                    .toList(),
                onChanged: widget.model.busy
                    ? null
                    : (value) => setState(() => _reason = value!),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _description,
                minLines: 3,
                maxLines: 6,
                maxLength: 1000,
                enabled: !widget.model.busy,
                decoration: const InputDecoration(labelText: '补充说明'),
              ),
              if (widget.model.actionError != null)
                Text(
                  widget.model.actionError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: widget.model.busy
                  ? null
                  : () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: widget.model.busy
                  ? null
                  : () async {
                      final sent = await widget.model.report(
                        _reason,
                        _description.text.trim(),
                      );
                      if (context.mounted && sent) Navigator.pop(context, true);
                    },
              child: const Text('提交'),
            ),
          ],
        ),
      );
    },
  );
}
