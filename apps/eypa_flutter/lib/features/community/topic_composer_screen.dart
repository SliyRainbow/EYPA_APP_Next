import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/media_image.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/user_center.dart';
import '../../platform/images/image_picker_service.dart';
import '../comments/mention_picker.dart';
import '../messaging/smiley_picker.dart';

enum _TopicImageStatus { uploading, uploaded, failed }

class _TopicImageAttachment {
  const _TopicImageAttachment({
    required this.id,
    required this.status,
    this.url,
    this.source,
    this.error,
  });

  final String id;
  final _TopicImageStatus status;
  final String? url;
  final UploadableImage? source;
  final String? error;
}

/// Material 3 mobile forum topic composer supporting creation, optimistic-lock
/// editing, discussion/question type, inline picture smileys, images, tags, and polls.
class TopicComposerScreen extends StatefulWidget {
  const TopicComposerScreen({
    super.key,
    required this.boards,
    this.onSubmit,
    this.editingPost,
    this.onUpdate,
    this.initialBoardSlug,
    this.smileyCategories = const [],
    this.imagePicker,
    this.onUploadImage,
    this.imageCache,
    this.onSearchMentionUsers,
  });

  static const int maxImages = 6;

  final List<ForumBoard> boards;
  final Future<CommunityPost> Function(CreateForumTopic draft)? onSubmit;
  final CommunityPost? editingPost;
  final Future<CommunityPost> Function(UpdateForumTopic patch)? onUpdate;
  final String? initialBoardSlug;
  final List<SmileyCategory> smileyCategories;
  final ImagePickerService? imagePicker;
  final Future<String> Function(UploadableImage image)? onUploadImage;
  final MediaImageCache? imageCache;
  final MentionUserSearch? onSearchMentionUsers;

  bool get isEditing => editingPost != null;

  @override
  State<TopicComposerScreen> createState() => _TopicComposerScreenState();
}

class _TopicComposerScreenState extends State<TopicComposerScreen> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  late final TextEditingController _subjectInput;
  final _tagInput = TextEditingController();
  final _bodyFocus = FocusNode();
  final List<TextEditingController> _pollOptionControllers = [];

  late String _boardSlug;
  bool _isQuestion = false;
  bool _enablePoll = false;
  ForumPollKind _pollKind = ForumPollKind.single;
  int? _pollDurationDays = 7;
  bool _showSmileys = false;
  bool _submitting = false;
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;
  String? _error;
  late final List<String> _tags;
  late final List<_TopicImageAttachment> _attachments;
  late final List<CommentMention> _mentions;
  ActiveMentionQuery? _activeMention;
  int _attachmentSeq = 0;
  late final String _initialTitle;
  late final String _initialBody;
  late final String _initialSubject;
  late final String _initialBoardSlug;
  late final bool _initialIsQuestion;
  late final List<String> _initialTags;
  late final List<String> _initialImages;

  bool get _canMention => widget.onSearchMentionUsers != null;

  bool get _canAttachImages =>
      widget.imagePicker != null && widget.onUploadImage != null;

  bool get _hasUploadingImages =>
      _attachments.any((item) => item.status == _TopicImageStatus.uploading);

  bool get _hasFailedImages =>
      _attachments.any((item) => item.status == _TopicImageStatus.failed);

  List<String> get _uploadedImageUrls => [
    for (final item in _attachments)
      if (item.status == _TopicImageStatus.uploaded && item.url != null)
        item.url!,
  ];

  List<ForumBoard> get _postableBoards =>
      widget.boards.where((item) => item.canPost).toList(growable: false);

  bool get _hasUnsavedChanges {
    if (_title.text != _initialTitle ||
        _body.text != _initialBody ||
        _subjectInput.text != _initialSubject ||
        _tagInput.text.trim().isNotEmpty ||
        !listEquals(_tags, _initialTags) ||
        _hasUploadingImages ||
        _hasFailedImages ||
        !listEquals(_uploadedImageUrls, _initialImages)) {
      return true;
    }
    if (!widget.isEditing) {
      if (_boardSlug != _initialBoardSlug ||
          _isQuestion != _initialIsQuestion ||
          _enablePoll) {
        return true;
      }
      for (final ctrl in _pollOptionControllers) {
        if (ctrl.text.trim().isNotEmpty) return true;
      }
    }
    return false;
  }

  void _syncDirty() {
    final next = _hasUnsavedChanges;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('放弃当前编辑？'),
          content: const Text('当前帖子内容尚未保存，离开后将丢失已填写的草稿。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('继续编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('放弃'),
            ),
          ],
        ),
      );
      if (discard == true && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void initState() {
    super.initState();
    final editing = widget.editingPost;
    _initialTitle = editing?.title ?? '';
    _initialBody = editing?.editableText ?? '';
    _initialSubject = editing?.topicSubject ?? '';
    _initialTags = List.unmodifiable(editing?.tags ?? const <String>[]);
    _initialImages = List.unmodifiable(
      editing?.editableImages ?? const <String>[],
    );
    _initialIsQuestion = editing?.isQuestion ?? false;

    _title = TextEditingController(text: _initialTitle)
      ..addListener(_syncDirty);
    _body = TextEditingController(text: _initialBody)
      ..addListener(_syncDirty)
      ..addListener(_syncActiveMention);
    _subjectInput = TextEditingController(text: _initialSubject)
      ..addListener(_syncDirty);
    _tagInput.addListener(_syncDirty);
    _tags = [..._initialTags];
    _mentions = [...?editing?.editableMentions];
    _attachments = [
      for (var i = 0; i < _initialImages.length; i++)
        _TopicImageAttachment(
          id: 'existing-$i',
          status: _TopicImageStatus.uploaded,
          url: _initialImages[i],
        ),
    ];
    _isQuestion = _initialIsQuestion;

    final available = _postableBoards;
    final initial = editing?.boardSlug ?? widget.initialBoardSlug;
    if (initial != null && available.any((b) => b.slug == initial)) {
      _boardSlug = initial;
    } else if (available.isNotEmpty) {
      _boardSlug = available.first.slug;
    } else {
      _boardSlug = editing?.boardSlug ?? '';
    }
    _initialBoardSlug = _boardSlug;
    _pollOptionControllers.addAll([
      TextEditingController()..addListener(_syncDirty),
      TextEditingController()..addListener(_syncDirty),
    ]);
  }

  @override
  void dispose() {
    _title.removeListener(_syncDirty);
    _body.removeListener(_syncDirty);
    _body.removeListener(_syncActiveMention);
    _subjectInput.removeListener(_syncDirty);
    _tagInput.removeListener(_syncDirty);
    _title.dispose();
    _body.dispose();
    _subjectInput.dispose();
    _tagInput.dispose();
    _bodyFocus.dispose();
    for (final ctrl in _pollOptionControllers) {
      ctrl.removeListener(_syncDirty);
      ctrl.dispose();
    }
    super.dispose();
  }

  void _insertSmiley(Smiley smiley) {
    insertSmileyIntoController(_body, smiley);
  }

  void _syncActiveMention() {
    final next = _canMention ? detectActiveMentionQuery(_body.value) : null;
    if (next?.start == _activeMention?.start &&
        next?.end == _activeMention?.end &&
        next?.query == _activeMention?.query) {
      return;
    }
    if (mounted) {
      setState(() => _activeMention = next);
    }
  }

  void _insertMention(CommentMention mention, {ActiveMentionQuery? replacing}) {
    final inserted = insertMentionIntoController(
      _body,
      mention,
      replacing: replacing,
    );
    if (!inserted) return;
    _mentions.add(CommentMention(id: mention.id, name: mention.name.trim()));
    setState(() => _activeMention = null);
  }

  Future<void> _openMentionPicker() async {
    final searchUsers = widget.onSearchMentionUsers;
    if (searchUsers == null || _submitting) return;
    final replacing = _activeMention;
    if (_showSmileys) {
      setState(() => _showSmileys = false);
    }
    final picked = await showMentionPickerSheet(
      context,
      searchUsers: searchUsers,
      initialQuery: replacing?.query ?? '',
    );
    if (!mounted) return;
    if (picked != null) {
      _insertMention(picked, replacing: replacing);
    }
    _bodyFocus.requestFocus();
  }

  List<CommentMention> _resolvedMentions(String body) {
    if (_mentions.isEmpty || body.isEmpty) return const [];
    return [
      for (final claim in claimCommentMentions(body, _mentions))
        CommentMention(id: claim.id, name: claim.name),
    ];
  }

  Future<void> _pickAndUploadImage() async {
    if (!_canAttachImages ||
        _submitting ||
        _attachments.length >= TopicComposerScreen.maxImages) {
      return;
    }
    try {
      final picked = await widget.imagePicker!.pickGalleryImage();
      if (!mounted || picked == null) return;
      if (_attachments.length >= TopicComposerScreen.maxImages) return;
      final id = 'upload-${++_attachmentSeq}';
      setState(() {
        _error = null;
        _attachments.add(
          _TopicImageAttachment(
            id: id,
            status: _TopicImageStatus.uploading,
            source: picked,
          ),
        );
      });
      _syncDirty();
      await _uploadAttachment(id, picked);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _error = formatUserError(exception, fallback: '无法读取所选图片，请重试');
        });
      }
    }
  }

  Future<void> _uploadAttachment(String id, UploadableImage image) async {
    try {
      final url = await widget.onUploadImage!(image);
      if (!mounted) return;
      final index = _attachments.indexWhere((item) => item.id == id);
      if (index < 0) return;
      setState(() {
        _attachments[index] = _TopicImageAttachment(
          id: id,
          status: _TopicImageStatus.uploaded,
          url: url,
          source: image,
        );
      });
      _syncDirty();
    } catch (exception) {
      if (!mounted) return;
      final index = _attachments.indexWhere((item) => item.id == id);
      if (index < 0) return;
      setState(() {
        _attachments[index] = _TopicImageAttachment(
          id: id,
          status: _TopicImageStatus.failed,
          source: image,
          error: formatUserError(exception, fallback: '图片上传失败，请重试'),
        );
      });
      _syncDirty();
    }
  }

  void _retryAttachment(String id) {
    if (_submitting || !_canAttachImages) return;
    final index = _attachments.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final source = _attachments[index].source;
    if (source == null) return;
    setState(() {
      _error = null;
      _attachments[index] = _TopicImageAttachment(
        id: id,
        status: _TopicImageStatus.uploading,
        source: source,
      );
    });
    _syncDirty();
    _uploadAttachment(id, source);
  }

  void _removeAttachment(String id) {
    if (_submitting) return;
    setState(() {
      _attachments.removeWhere((item) => item.id == id);
    });
    _syncDirty();
  }

  void _addTag(String raw) {
    final cleaned = raw.replaceAll('#', '').trim();
    if (cleaned.isEmpty) return;
    if (cleaned.characters.length > 24) {
      setState(() => _error = '单个标签不能超过 24 个字符');
      return;
    }
    if (_tags.length >= 5) {
      setState(() => _error = '最多添加 5 个标签');
      return;
    }
    if (!_tags.contains(cleaned)) {
      setState(() {
        _tags.add(cleaned);
        _error = null;
      });
    }
    _tagInput.clear();
  }

  void _addPollOption() {
    if (_pollOptionControllers.length >= 8) return;
    setState(
      () => _pollOptionControllers.add(
        TextEditingController()..addListener(_syncDirty),
      ),
    );
  }

  void _removePollOption(int index) {
    if (_pollOptionControllers.length <= 2) return;
    setState(() {
      final removed = _pollOptionControllers.removeAt(index);
      removed.removeListener(_syncDirty);
      removed.dispose();
    });
    _syncDirty();
  }

  Future<void> _publish() async {
    if (_submitting) return;
    if (_hasUploadingImages) {
      setState(() => _error = '图片正在上传中，请稍候');
      return;
    }
    if (_hasFailedImages) {
      setState(() => _error = '存在上传失败的图片，请重试或移除后再提交');
      return;
    }
    final title = _title.text.trim();
    final body = _body.text.trim();
    final uploadedImages = _uploadedImageUrls;
    if (!widget.isEditing && _boardSlug.isEmpty) {
      setState(() => _error = '请选择发布板块');
      return;
    }
    if (title.characters.length < 2 || title.characters.length > 120) {
      setState(() => _error = '标题长度需在 2 到 120 字之间');
      return;
    }
    if (body.isEmpty && uploadedImages.isEmpty) {
      setState(() => _error = '请填写帖子正文内容');
      return;
    }
    if (_tagInput.text.trim().isNotEmpty && _tags.length < 5) {
      _addTag(_tagInput.text);
    }
    final subject = _subjectInput.text.replaceAll('#', '').trim();
    if (subject.characters.length > 24) {
      setState(() => _error = '话题名称不能超过 24 个字符');
      return;
    }

    ForumPollDraft? pollDraft;
    if (!widget.isEditing && _enablePoll) {
      final rawOpts = _pollOptionControllers
          .map((c) => c.text.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (rawOpts.length < 2) {
        setState(() => _error = '投票至少需要填写 2 个非空选项');
        return;
      }
      if (_pollKind == ForumPollKind.pk && rawOpts.length != 2) {
        setState(() => _error = 'PK 对决模式仅支持填写 2 个选项');
        return;
      }
      pollDraft = ForumPollDraft(
        kind: _pollKind,
        options: rawOpts,
        durationDays: _pollDurationDays,
      );
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final resolvedMentions = _resolvedMentions(body);
      final CommunityPost result;
      if (widget.isEditing) {
        result = await widget.onUpdate!(
          UpdateForumTopic(
            title: title,
            content: body,
            subject: subject,
            tags: _tags,
            images: uploadedImages,
            mentions: resolvedMentions,
            version: widget.editingPost!.version,
          ),
        );
      } else {
        result = await widget.onSubmit!(
          CreateForumTopic(
            boardSlug: _boardSlug,
            title: title,
            content: body,
            isQuestion: _isQuestion,
            subject: subject.isEmpty ? null : subject,
            poll: pollDraft,
            tags: _tags,
            images: uploadedImages,
            mentions: resolvedMentions,
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(result);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _error = formatUserError(
            exception,
            fallback: widget.isEditing ? '保存失败，请稍后重试' : '发布失败，请稍后重试',
          );
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final boards = _postableBoards;
    final editing = widget.isEditing;
    final dirty = _hasUnsavedChanges;
    return PopScope(
      canPop: _allowPop || (!_submitting && !_showSmileys && !dirty),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _submitting) return;
        if (_showSmileys) {
          setState(() => _showSmileys = false);
          return;
        }
        if (_hasUnsavedChanges) {
          _confirmDiscard();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(editing ? '编辑帖子' : '发布帖子'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: (_submitting || _hasUploadingImages)
                    ? null
                    : _publish,
                child: _submitting
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(editing ? '保存' : '发布'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(color: scheme.onErrorContainer),
                          ),
                        ),
                      ),
                    if (!editing) ...[
                      Row(
                        children: [
                          Text('帖子类型', style: theme.textTheme.labelLarge),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment<bool>(
                                  value: false,
                                  icon: Icon(Icons.chat_outlined, size: 16),
                                  label: Text('讨论'),
                                ),
                                ButtonSegment<bool>(
                                  value: true,
                                  icon: Icon(Icons.help_outline, size: 16),
                                  label: Text('提问'),
                                ),
                              ],
                              selected: {_isQuestion},
                              onSelectionChanged: _submitting
                                  ? null
                                  : (set) =>
                                        setState(() => _isQuestion = set.first),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text('选择板块', style: theme.textTheme.labelLarge),
                      const SizedBox(height: 8),
                      if (boards.isEmpty)
                        Text(
                          '暂无可发帖板块，请稍后刷新社区再试',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final board in boards)
                              ChoiceChip(
                                label: Text(board.name),
                                selected: _boardSlug == board.slug,
                                onSelected: _submitting
                                    ? null
                                    : (_) => setState(
                                        () => _boardSlug = board.slug,
                                      ),
                              ),
                          ],
                        ),
                      const SizedBox(height: 16),
                    ],
                    TextField(
                      key: const ValueKey('topic-title-input'),
                      controller: _title,
                      enabled: !_submitting,
                      maxLength: 120,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '标题',
                        hintText: '一句话概括你的主题（2-120 字）',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('topic-body-input'),
                      controller: _body,
                      focusNode: _bodyFocus,
                      enabled: !_submitting,
                      minLines: 6,
                      maxLines: 14,
                      onTap: () {
                        if (_showSmileys) setState(() => _showSmileys = false);
                      },
                      decoration: const InputDecoration(
                        labelText: '正文内容',
                        hintText: '分享创作心得、考据讨论或提出问题…',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('topic-subject-input'),
                      controller: _subjectInput,
                      enabled: !_submitting,
                      maxLength: 24,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '关联话题（选填）',
                        hintText: '如：马聚纪实 / 同人音乐 / 角色设定',
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_attachments.isNotEmpty) ...[
                      _buildImageGrid(theme, scheme),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_canAttachImages)
                          OutlinedButton.icon(
                            key: const ValueKey('topic-add-image-button'),
                            onPressed:
                                _submitting ||
                                    _attachments.length >=
                                        TopicComposerScreen.maxImages
                                ? null
                                : _pickAndUploadImage,
                            icon: _hasUploadingImages
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 18,
                                  ),
                            label: Text(
                              '图片 (${_attachments.length}/${TopicComposerScreen.maxImages})',
                            ),
                          ),
                        if (widget.smileyCategories.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: _submitting
                                ? null
                                : () {
                                    if (!_showSmileys) {
                                      _bodyFocus.unfocus();
                                    } else {
                                      _bodyFocus.requestFocus();
                                    }
                                    setState(
                                      () => _showSmileys = !_showSmileys,
                                    );
                                  },
                            icon: Icon(
                              _showSmileys
                                  ? Icons.keyboard_outlined
                                  : Icons.sentiment_satisfied_outlined,
                              size: 18,
                            ),
                            label: Text(_showSmileys ? '返回键盘' : '插入表情'),
                          ),
                        if (_canMention)
                          OutlinedButton.icon(
                            key: const ValueKey('topic-mention-button'),
                            onPressed: _submitting ? null : _openMentionPicker,
                            icon: const Icon(
                              Icons.alternate_email_rounded,
                              size: 18,
                            ),
                            label: const Text('提及用户'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _tagInput,
                      enabled: !_submitting && _tags.length < 5,
                      textInputAction: TextInputAction.done,
                      onSubmitted: _addTag,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '添加标签 (${_tags.length}/5)',
                        suffixIcon: IconButton(
                          tooltip: '添加标签',
                          onPressed: _submitting
                              ? null
                              : () => _addTag(_tagInput.text),
                          icon: const Icon(Icons.add_rounded, size: 18),
                        ),
                      ),
                    ),
                    if (_tags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final tag in _tags)
                            InputChip(
                              label: Text('#$tag'),
                              onDeleted: _submitting
                                  ? null
                                  : () => setState(() => _tags.remove(tag)),
                            ),
                        ],
                      ),
                    ],
                    if (!editing) ...[
                      const SizedBox(height: 14),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('附加投票'),
                        subtitle: const Text('支持单选、多选或双项 PK 投票'),
                        value: _enablePoll,
                        onChanged: _submitting
                            ? null
                            : (value) => setState(() => _enablePoll = value),
                      ),
                      if (_enablePoll) _buildPollSection(theme, scheme),
                    ],
                  ],
                ),
              ),
              if (_canMention && _activeMention != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: MentionSuggestionStrip(
                    query: _activeMention!.query,
                    searchUsers: widget.onSearchMentionUsers!,
                    onSelected: (mention) =>
                        _insertMention(mention, replacing: _activeMention),
                    onOpenPicker: _openMentionPicker,
                  ),
                ),
              if (_showSmileys && widget.smileyCategories.isNotEmpty)
                SizedBox(
                  height: 210,
                  child: SmileyPicker(
                    categories: widget.smileyCategories,
                    enabled: !_submitting,
                    onSelected: _insertSmiley,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImageGrid(ThemeData theme, ColorScheme scheme) {
    final failedMessages = [
      for (final item in _attachments)
        if (item.status == _TopicImageStatus.failed && item.error != null)
          item.error!,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in _attachments)
              SizedBox(
                key: ValueKey('topic-image-tile-${item.id}'),
                width: 88,
                height: 88,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _buildAttachmentPreview(item, scheme),
                    ),
                    if (item.status == _TopicImageStatus.uploading)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.45),
                          child: const Center(
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (item.status == _TopicImageStatus.failed)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ColoredBox(
                          color: scheme.errorContainer.withValues(alpha: 0.85),
                          child: Center(
                            child: IconButton(
                              key: ValueKey('topic-image-retry-${item.id}'),
                              tooltip: '重试上传',
                              onPressed: _submitting
                                  ? null
                                  : () => _retryAttachment(item.id),
                              icon: Icon(
                                Icons.refresh_rounded,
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
                          key: ValueKey('topic-image-remove-${item.id}'),
                          customBorder: const CircleBorder(),
                          onTap: _submitting
                              ? null
                              : () => _removeAttachment(item.id),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (failedMessages.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            failedMessages.first,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ],
      ],
    );
  }

  Widget _buildAttachmentPreview(
    _TopicImageAttachment item,
    ColorScheme scheme,
  ) {
    final bytes = item.source?.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
        ),
      );
    }
    final url = item.url;
    final cache = widget.imageCache;
    if (url != null && url.isNotEmpty && cache != null) {
      return MediaImage(source: url, cache: cache, decodeWidth: 320);
    }
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
    );
  }

  Widget _buildPollSection(ThemeData theme, ColorScheme scheme) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in ForumPollKind.values)
                ChoiceChip(
                  label: Text(kind.label),
                  selected: _pollKind == kind,
                  onSelected: _submitting
                      ? null
                      : (_) => setState(() {
                          _pollKind = kind;
                          if (kind == ForumPollKind.pk &&
                              _pollOptionControllers.length > 2) {
                            while (_pollOptionControllers.length > 2) {
                              _pollOptionControllers.removeLast().dispose();
                            }
                          }
                        }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('有效期：', style: theme.textTheme.bodySmall),
              for (final days in const [3, 7, 30, null])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(days == null ? '长期有效' : '$days 天'),
                  selected: _pollDurationDays == days,
                  onSelected: _submitting
                      ? null
                      : (_) => setState(() => _pollDurationDays = days),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _pollOptionControllers.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pollOptionControllers[i],
                      enabled: !_submitting,
                      maxLength: 64,
                      decoration: InputDecoration(
                        isDense: true,
                        counterText: '',
                        labelText: '选项 ${i + 1}',
                      ),
                    ),
                  ),
                  if (_pollOptionControllers.length > 2)
                    IconButton(
                      tooltip: '移除选项',
                      onPressed: _submitting
                          ? null
                          : () => _removePollOption(i),
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                    ),
                ],
              ),
            ),
          if (_pollKind != ForumPollKind.pk &&
              _pollOptionControllers.length < 8)
            TextButton.icon(
              onPressed: _submitting ? null : _addPollOption,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('新增选项'),
            ),
        ],
      ),
    );
  }
}
