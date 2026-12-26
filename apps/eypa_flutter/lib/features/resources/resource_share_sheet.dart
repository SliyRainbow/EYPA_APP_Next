import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../platform/sharing/share_service.dart';

Future<void> showResourceShareSheet(
  BuildContext context, {
  required String title,
  required Uri url,
  required ShareService sharing,
}) async {
  final copied = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) =>
        _ResourceShareSheet(title: title, url: url, sharing: sharing),
  );
  if (copied == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('链接已复制')));
  }
}

class _ResourceShareSheet extends StatefulWidget {
  const _ResourceShareSheet({
    required this.title,
    required this.url,
    required this.sharing,
  });
  final String title;
  final Uri url;
  final ShareService sharing;
  @override
  State<_ResourceShareSheet> createState() => _ResourceShareSheetState();
}

class _ResourceShareSheetState extends State<_ResourceShareSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _share({bool copy = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (copy) {
        await Clipboard.setData(ClipboardData(text: widget.url.toString()));
      } else {
        await widget.sharing.shareLink(widget.url, title: widget.title);
      }
      if (mounted) Navigator.of(context).pop(copy);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = copy ? '复制失败，请重试。' : const ShareUnavailable().toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('分享作品', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              widget.url.toString(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              enabled: !_busy,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.share_outlined),
              title: const Text('系统分享'),
              subtitle: const Text('选择应用或联系人'),
              onTap: _busy ? null : _share,
            ),
            ListTile(
              enabled: !_busy,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: const Text('复制链接'),
              onTap: _busy ? null : () => _share(copy: true),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
