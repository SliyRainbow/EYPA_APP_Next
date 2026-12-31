import 'package:flutter/material.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/user_profile.dart';

/// Unified Material 3 moderation report dialog supporting `USER`, `ARTICLE`,
/// `TOPIC`, `REPLY` and `COMMENT` targets with identity-generation isolation.
Future<bool> showContentReportDialog(
  BuildContext context, {
  required ReportTargetKind kind,
  required int Function() currentIdentityGeneration,
  required Future<void> Function(String reason, String detail) onSubmit,
}) async {
  final initialGeneration = currentIdentityGeneration();
  final submitted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ContentReportDialog(
      kind: kind,
      initialGeneration: initialGeneration,
      currentIdentityGeneration: currentIdentityGeneration,
      onSubmit: onSubmit,
    ),
  );
  return submitted == true;
}

class _ContentReportDialog extends StatefulWidget {
  const _ContentReportDialog({
    required this.kind,
    required this.initialGeneration,
    required this.currentIdentityGeneration,
    required this.onSubmit,
  });

  final ReportTargetKind kind;
  final int initialGeneration;
  final int Function() currentIdentityGeneration;
  final Future<void> Function(String reason, String detail) onSubmit;

  @override
  State<_ContentReportDialog> createState() => _ContentReportDialogState();
}

class _ContentReportDialogState extends State<_ContentReportDialog> {
  static const _reasons = ['垃圾广告', '骚扰辱骂', '违规内容', '色情内容', '其他'];

  final _detail = TextEditingController();
  String _reason = _reasons.first;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (widget.currentIdentityGeneration() != widget.initialGeneration) {
      setState(() => _error = '登录状态已改变，请关闭后重新发起');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_reason, _detail.text.trim());
      if (!mounted) return;
      if (widget.currentIdentityGeneration() != widget.initialGeneration) {
        Navigator.pop(context, false);
        return;
      }
      Navigator.pop(context, true);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _error = formatUserError(exception, fallback: '举报提交失败，请稍后重试');
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final identityInvalid =
        widget.currentIdentityGeneration() != widget.initialGeneration;
    if (identityInvalid) {
      return AlertDialog(
        title: const Text('登录状态已改变'),
        content: const Text('请重新打开举报窗口。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('关闭'),
          ),
        ],
      );
    }
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.kind.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _reason,
              decoration: const InputDecoration(labelText: '举报原因'),
              items: [
                for (final item in _reasons)
                  DropdownMenuItem(value: item, child: Text(item)),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _reason = value);
                    },
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _detail,
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: '补充说明（选填）',
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('提交'),
          ),
        ],
      ),
    );
  }
}
