import 'package:flutter/material.dart';

/// Shows a consistent Chinese confirmation dialog before discarding unsaved
/// form edits. Returns `true` only when the user explicitly confirms discard.
Future<bool> showDiscardChangesDialog(
  BuildContext context, {
  String title = '放弃未保存的修改？',
  String content = '当前表单内容尚未保存，离开后将丢失已填写的内容。',
  String keepLabel = '继续编辑',
  String discardLabel = '放弃',
}) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(keepLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(discardLabel),
        ),
      ],
    ),
  );
  return discard == true;
}

/// Wraps a form or sheet in a [PopScope] that prompts via
/// [showDiscardChangesDialog] when the user tries to dismiss with unsaved
/// edits.
class DiscardChangesGuard extends StatefulWidget {
  const DiscardChangesGuard({
    super.key,
    required this.isDirty,
    required this.child,
    this.listenables = const [],
    this.blockPop = false,
    this.forceAllowPop = false,
    this.onBeforeDiscard,
    this.title = '放弃未保存的修改？',
    this.content = '当前表单内容尚未保存，离开后将丢失已填写的内容。',
    this.keepLabel = '继续编辑',
    this.discardLabel = '放弃',
  });

  /// Returns whether the guarded editor currently has unsaved changes.
  final bool Function() isDirty;

  /// Optional [Listenable]s (such as [TextEditingController]s) whose changes
  /// may affect [isDirty]. The guard manages subscriptions and rebuilds only
  /// itself when the dirty state transitions.
  final List<Listenable> listenables;

  /// When `true`, blocks dismissal without showing the discard dialog (for
  /// example while saving, uploading, or submitting).
  final bool blockPop;

  /// When `true`, allows dismissal immediately regardless of [isDirty] or
  /// [blockPop] (for example when a session becomes invalid).
  final bool forceAllowPop;

  /// Optional callback invoked when a blocked back navigation occurs before
  /// checking [isDirty]. Return `true` to indicate the back action was handled
  /// (for example closing an inline panel) and skip the discard dialog.
  final bool Function()? onBeforeDiscard;

  final String title;
  final String content;
  final String keepLabel;
  final String discardLabel;
  final Widget child;

  @override
  State<DiscardChangesGuard> createState() => _DiscardChangesGuardState();
}

class _DiscardChangesGuardState extends State<DiscardChangesGuard> {
  final Set<Listenable> _subscribed = <Listenable>{};
  late bool _dirty;
  bool _allowPop = false;
  bool _confirmingDiscard = false;

  @override
  void initState() {
    super.initState();
    _dirty = widget.isDirty();
    _syncListeners(widget.listenables);
  }

  @override
  void didUpdateWidget(covariant DiscardChangesGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncListeners(widget.listenables);
    _dirty = widget.isDirty();
  }

  void _syncListeners(List<Listenable> nextListenables) {
    final next = nextListenables.toSet();
    for (final listenable in _subscribed.difference(next).toList()) {
      listenable.removeListener(_handleListenableChanged);
      _subscribed.remove(listenable);
    }
    for (final listenable in next.difference(_subscribed)) {
      listenable.addListener(_handleListenableChanged);
      _subscribed.add(listenable);
    }
  }

  void _handleListenableChanged() {
    if (!mounted) return;
    final next = widget.isDirty();
    if (next != _dirty) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDiscardChangesDialog(
        context,
        title: widget.title,
        content: widget.content,
        keepLabel: widget.keepLabel,
        discardLabel: widget.discardLabel,
      );
      if (discard && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void dispose() {
    for (final listenable in _subscribed) {
      listenable.removeListener(_handleListenableChanged);
    }
    _subscribed.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dirty = widget.isDirty();
    _dirty = dirty;
    final canPop =
        _allowPop ||
        widget.forceAllowPop ||
        (!widget.blockPop && !dirty && widget.onBeforeDiscard == null);
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || widget.blockPop || widget.forceAllowPop) return;
        if (widget.onBeforeDiscard?.call() == true) return;
        if (widget.isDirty()) {
          _confirmDiscard();
        } else if (mounted) {
          setState(() => _allowPop = true);
          Navigator.of(context).pop();
        }
      },
      child: widget.child,
    );
  }
}
