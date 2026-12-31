import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/message_content.dart';
import '../messaging/smiley_picker.dart';
import 'comments_view_model.dart';
import 'mention_picker.dart';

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
  ActiveMentionQuery? _activeMention;

  bool get _canMention => widget.editing == null && widget.model.canMention;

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
    _text.addListener(_syncActiveMention);
    widget.model.addListener(_identityChanged);
  }

  void _syncActiveMention() {
    final next = _canMention && _identityValid
        ? detectActiveMentionQuery(_text.value)
        : null;
    if (next?.start == _activeMention?.start &&
        next?.end == _activeMention?.end &&
        next?.query == _activeMention?.query) {
      return;
    }
    if (mounted) {
      setState(() => _activeMention = next);
    }
  }

  void _identityChanged() {
    if (_identityValid) return;
    _activeMention = null;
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
    final inserted = insertSmileyIntoController(
      _text,
      smiley,
      canInsert: (nextText) =>
          nextText.characters.length <= CommentsViewModel.maxContentLength,
    );
    if (inserted) _changed(_text.text);
  }

  void _insertMention(CommentMention mention, {ActiveMentionQuery? replacing}) {
    final inserted = insertMentionIntoController(
      _text,
      mention,
      replacing: replacing,
      canInsert: (nextText) =>
          nextText.characters.length <= CommentsViewModel.maxContentLength,
    );
    if (!inserted) return;
    widget.model.addDraftMention(
      mention,
      identityGeneration: widget.identityGeneration,
      editing: widget.editing,
      replying: widget.replying,
    );
    setState(() => _activeMention = null);
    _changed(_text.text);
  }

  Future<void> _openMentionPicker() async {
    if (!_canMention || !_identityValid || widget.model.busy) return;
    final replacing = _activeMention;
    if (_showSmileys) {
      setState(() => _showSmileys = false);
    }
    final picked = await showMentionPickerSheet(
      context,
      searchUsers: widget.model.searchMentionUsers,
      initialQuery: replacing?.query ?? '',
    );
    if (!mounted || !_identityValid) return;
    if (picked != null) {
      _insertMention(picked, replacing: replacing);
    }
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final uploaded = widget.model.uploadedAttachmentUrls(
      editing: widget.editing,
      replying: widget.replying,
    );
    final hasUploading = widget.model.hasUploadingAttachments(
      editing: widget.editing,
      replying: widget.replying,
    );
    final hasFailed = widget.model.hasFailedAttachments(
      editing: widget.editing,
      replying: widget.replying,
    );
    if (!_identityValid ||
        widget.model.busy ||
        hasUploading ||
        hasFailed ||
        (_text.text.trim().isEmpty && uploaded.isEmpty)) {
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
    _text.removeListener(_syncActiveMention);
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

  Widget _attachmentStrip(
    ThemeData theme,
    List<CommentImageAttachment> attachments,
  ) {
    final scheme = theme.colorScheme;
    final failedError = attachments
        .where(
          (item) =>
              item.status == CommentAttachmentStatus.failed &&
              item.error != null,
        )
        .map((item) => item.error!)
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: attachments.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final item = attachments[index];
                final bytes = item.source?.bytes;
                return SizedBox(
                  key: ValueKey('comment-image-tile-${item.id}'),
                  width: 68,
                  height: 68,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: bytes != null && bytes.isNotEmpty
                            ? Image.memory(
                                bytes,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => ColoredBox(
                                  color: scheme.surfaceContainerHighest,
                                  child: Icon(
                                    Icons.image_outlined,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : ColoredBox(
                                color: scheme.surfaceContainerHighest,
                                child: Icon(
                                  Icons.image_outlined,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                      if (item.status == CommentAttachmentStatus.uploading)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.45),
                            child: const Center(
                              child: SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (item.status == CommentAttachmentStatus.failed)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ColoredBox(
                            color: scheme.errorContainer.withValues(
                              alpha: 0.85,
                            ),
                            child: Center(
                              child: IconButton(
                                key: ValueKey('comment-image-retry-${item.id}'),
                                tooltip: '重试上传',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: widget.model.busy
                                    ? null
                                    : () => widget.model.retryAttachment(
                                        item.id,
                                        identityGeneration:
                                            widget.identityGeneration,
                                        editing: widget.editing,
                                        replying: widget.replying,
                                      ),
                                icon: Icon(
                                  Icons.refresh_rounded,
                                  size: 20,
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.6),
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: ValueKey('comment-image-remove-${item.id}'),
                            customBorder: const CircleBorder(),
                            onTap: widget.model.busy
                                ? null
                                : () => widget.model.removeAttachment(
                                    item.id,
                                    editing: widget.editing,
                                    replying: widget.replying,
                                  ),
                            child: const Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(
                                Icons.close_rounded,
                                size: 13,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (failedError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                failedError,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _toolbar(ThemeData theme) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: ValueListenableBuilder<TextEditingValue>(
      valueListenable: _text,
      builder: (context, value, _) {
        final count = value.text.characters.length;
        final limit = CommentsViewModel.maxContentLength;
        final hasSmileys = widget.model.smileyCategories.isNotEmpty;
        final canAttachImages =
            widget.editing == null && widget.model.canUploadImages;
        final attachments = widget.model.draftAttachments(
          editing: widget.editing,
          replying: widget.replying,
        );
        final hasUploading = widget.model.hasUploadingAttachments(
          editing: widget.editing,
          replying: widget.replying,
        );
        final hasFailed = widget.model.hasFailedAttachments(
          editing: widget.editing,
          replying: widget.replying,
        );
        final hasUploadedImages = widget.model
            .uploadedAttachmentUrls(
              editing: widget.editing,
              replying: widget.replying,
            )
            .isNotEmpty;
        final canSubmit =
            !widget.model.busy &&
            !hasUploading &&
            !hasFailed &&
            (value.text.trim().isNotEmpty || hasUploadedImages) &&
            count <= limit;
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
            if (canAttachImages) ...[
              IconButton(
                key: const ValueKey('comment-add-image-button'),
                tooltip: '添加图片',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                onPressed:
                    widget.model.busy ||
                        attachments.length >=
                            CommentsViewModel.maxAttachmentCount
                    ? null
                    : () => widget.model.pickAndUploadAttachment(
                        identityGeneration: widget.identityGeneration,
                        editing: widget.editing,
                        replying: widget.replying,
                      ),
                icon: hasUploading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.image_outlined, size: 21),
              ),
              const SizedBox(width: 8),
            ],
            if (_canMention) ...[
              IconButton(
                key: const ValueKey('comment-mention-button'),
                tooltip: '提及用户',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                onPressed: widget.model.busy ? null : _openMentionPicker,
                icon: const Icon(Icons.alternate_email_rounded, size: 21),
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
              onPressed: canSubmit ? _send : null,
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
    final attachments = widget.model.draftAttachments(
      editing: widget.editing,
      replying: widget.replying,
    );
    final hasAttachmentError = attachments.any(
      (item) =>
          item.status == CommentAttachmentStatus.failed && item.error != null,
    );
    final scale = MediaQuery.textScalerOf(context);
    final replyHeight = widget.replying == null
        ? 0.0
        : scale.scale(13) * 1.4 + 20;
    final attachmentHeight = attachments.isEmpty
        ? 0.0
        : 76.0 + (hasAttachmentError ? scale.scale(12) * 1.4 + 4 : 0.0);
    final errorHeight = error == null ? 0.0 : scale.scale(14) * 1.5 * 2 + 8;
    final mentionStripHeight = _canMention && _activeMention != null
        ? 48.0
        : 0.0;
    final smileyHeight =
        _showSmileys && widget.model.smileyCategories.isNotEmpty ? 196.0 : 0.0;
    final compactHeight =
        224 +
        math.max(0, scale.scale(16) - 16) * 4 +
        replyHeight +
        attachmentHeight +
        mentionStripHeight +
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
                        widget.replying!.text.trim().isEmpty &&
                                widget.replying!.images.isNotEmpty
                            ? '[图片]'
                            : widget.replying!.text,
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
                if (attachments.isNotEmpty)
                  _attachmentStrip(theme, attachments),
                if (_canMention && _activeMention != null)
                  MentionSuggestionStrip(
                    query: _activeMention!.query,
                    searchUsers: widget.model.searchMentionUsers,
                    onSelected: (mention) =>
                        _insertMention(mention, replacing: _activeMention),
                    onOpenPicker: _openMentionPicker,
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
