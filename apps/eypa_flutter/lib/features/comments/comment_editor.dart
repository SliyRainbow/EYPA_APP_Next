import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/message_content.dart';
import '../messaging/smiley_picker.dart';
import 'comments_view_model.dart';

Future<void> showCommentEditor(
  BuildContext context, {
  required CommentsViewModel model,
  required VoidCallback onLogin,
  Comment? editing,
  Comment? replying,
}) async {
  if (model.disposed) return;
  if (!model.isLoggedIn) {
    onLogin();
    return;
  }
  if (!model.beginEditing()) return;
  final identity = model.session.generation;
  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      requestFocus: true,
      enableDrag: false,
      showDragHandle: false,
      barrierLabel: '收起评论',
      barrierColor: Colors.black.withValues(alpha: .24),
      backgroundColor: Colors.transparent,
      elevation: 0,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => CommentEditor(
        model: model,
        identityGeneration: identity,
        editing: editing,
        replying: replying,
      ),
    );
  } finally {
    model.endEditing();
  }
}

/// A keyboard-attached composer shared by articles, video and reply threads.
class CommentEditor extends StatefulWidget {
  const CommentEditor({
    super.key,
    required this.model,
    required this.identityGeneration,
    this.editing,
    this.replying,
  });

  final CommentsViewModel model;
  final int identityGeneration;
  final Comment? editing, replying;

  @override
  State<CommentEditor> createState() => _CommentEditorState();
}

class _CommentEditorState extends State<CommentEditor> {
  late final TextEditingController _text;
  final _focus = FocusNode();
  bool _expanded = false, _attempted = false, _showSmileys = false;

  bool get _identityValid =>
      !widget.model.disposed &&
      widget.model.isLoggedIn &&
      widget.model.session.generation == widget.identityGeneration;

  @override
  void initState() {
    super.initState();
    final draft = _identityValid
        ? widget.model.draft(editing: widget.editing, replying: widget.replying)
        : '';
    _text = TextEditingController.fromValue(
      TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      ),
    );
    widget.model.addListener(_identityChanged);
  }

  void _identityChanged() {
    if (_identityValid) return;
    _text.clear();
    _focus.unfocus();
  }

  void _changed(String value) {
    widget.model.rememberDraft(
      value,
      identityGeneration: widget.identityGeneration,
      editing: widget.editing,
      replying: widget.replying,
    );
    if (_attempted && widget.model.error != null) {
      setState(() => _attempted = false);
    }
  }

  void _insertSmiley(Smiley smiley) {
    final value = _text.value;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : value.text.length;
    final end = sel.isValid ? sel.end : value.text.length;
    final nextText = value.text.replaceRange(start, end, smiley.code);
    if (nextText.characters.length > CommentsViewModel.maxContentLength) {
      return;
    }
    _text.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + smiley.code.length),
    );
    _changed(nextText);
  }

  Future<void> _send() async {
    if (!_identityValid || widget.model.busy || _text.text.trim().isEmpty) {
      return;
    }
    setState(() => _attempted = true);
    final saved = await widget.model.save(
      _text.text,
      editing: widget.editing,
      replying: widget.replying,
    );
    if (mounted && saved) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    widget.model.removeListener(_identityChanged);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _header(ThemeData theme) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 4, top: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            widget.editing != null
                ? '编辑评论'
                : widget.replying != null
                ? '回复 ${widget.replying!.author}'
                : '发表评论',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
        ),
        IconButton(
          tooltip: _expanded ? '收起编辑区' : '展开编辑区',
          onPressed: widget.model.busy
              ? null
              : () => setState(() => _expanded = !_expanded),
          icon: Icon(
            _expanded ? Icons.close_fullscreen : Icons.open_in_full,
            size: 20,
          ),
        ),
        IconButton(
          tooltip: '收起评论',
          onPressed: widget.model.busy
              ? null
              : () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
      ],
    ),
  );

  Widget _toolbar(ThemeData theme) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: ValueListenableBuilder<TextEditingValue>(
      valueListenable: _text,
      builder: (context, value, _) {
        final count = value.text.characters.length;
        final limit = CommentsViewModel.maxContentLength;
        final hasSmileys = widget.model.smileyCategories.isNotEmpty;
        return Row(
          children: [
            if (hasSmileys) ...[
              IconButton(
                tooltip: _showSmileys ? '返回键盘' : '表情',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                onPressed: widget.model.busy
                    ? null
                    : () {
                        if (!_showSmileys) {
                          _focus.unfocus();
                        } else {
                          _focus.requestFocus();
                        }
                        setState(() => _showSmileys = !_showSmileys);
                      },
                icon: Icon(
                  _showSmileys
                      ? Icons.keyboard_outlined
                      : Icons.sentiment_satisfied_outlined,
                  size: 21,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                '$count/$limit',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: count > limit
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 16),
            FilledButton(
              onPressed:
                  widget.model.busy ||
                      value.text.trim().isEmpty ||
                      count > limit
                  ? null
                  : _send,
              child: widget.model.busy
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.primary,
                        semanticsLabel: '正在发送',
                      ),
                    )
                  : Text(widget.editing == null ? '发送' : '保存'),
            ),
          ],
        );
      },
    ),
  );

  Widget _composer(ThemeData theme, double maximumHeight) {
    final error = _attempted ? widget.model.error : null;
    final scale = MediaQuery.textScalerOf(context);
    final replyHeight = widget.replying == null
        ? 0.0
        : scale.scale(13) * 1.4 + 20;
    final errorHeight = error == null ? 0.0 : scale.scale(14) * 1.5 * 2 + 8;
    final smileyHeight =
        _showSmileys && widget.model.smileyCategories.isNotEmpty ? 196.0 : 0.0;
    final compactHeight =
        224 +
        math.max(0, scale.scale(16) - 16) * 4 +
        replyHeight +
        errorHeight +
        smileyHeight;
    final height = math.min(
      _expanded ? maximumHeight : compactHeight,
      maximumHeight,
    );
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        height: height,
        // Very short landscape windows can scroll the entire composer; the
        // regular layout keeps the send toolbar in place while text scrolls.
        child: SingleChildScrollView(
          child: SizedBox(
            height: math.max(height, compactHeight),
            child: Column(
              children: [
                _header(theme),
                if (widget.replying != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        widget.replying!.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      key: const ValueKey('comment-input'),
                      controller: _text,
                      focusNode: _focus,
                      autofocus: true,
                      readOnly: widget.model.busy,
                      expands: true,
                      minLines: null,
                      maxLines: null,
                      maxLength: CommentsViewModel.maxContentLength,
                      maxLengthEnforcement:
                          MaxLengthEnforcement.truncateAfterCompositionEnds,
                      textInputAction: TextInputAction.newline,
                      textAlignVertical: TextAlignVertical.top,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                      onTap: () {
                        if (_showSmileys) {
                          setState(() => _showSmileys = false);
                        }
                      },
                      decoration: InputDecoration(
                        hintText: widget.replying == null
                            ? '说点什么，分享你的想法…'
                            : '写下你的回复…',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                        counterText: '',
                      ),
                      onChanged: _changed,
                    ),
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                _toolbar(theme),
                if (_showSmileys && widget.model.smileyCategories.isNotEmpty)
                  SizedBox(
                    height: 196,
                    child: SmileyPicker(
                      categories: widget.model.smileyCategories,
                      enabled: !widget.model.busy,
                      onSelected: _insertSmiley,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final theme = Theme.of(context);
      return PopScope(
        canPop: !widget.model.busy || !_identityValid,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Material(
            key: const ValueKey('comment-composer-surface'),
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: !_identityValid
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('登录状态已改变', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 12),
                          const Text('请关闭后重新打开评论。'),
                          const SizedBox(height: 16),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) =>
                          _composer(theme, constraints.maxHeight),
                    ),
            ),
          ),
        ),
      );
    },
  );
}
