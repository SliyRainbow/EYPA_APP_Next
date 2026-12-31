import 'dart:math' as math;
import 'package:flutter/widgets.dart' show StringCharacters;
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/media/image_attachment_controller.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/comment_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/images/image_picker_service.dart';

typedef CommentAttachmentStatus = ImageAttachmentStatus;
typedef CommentImageAttachment = ImageAttachmentItem;

class CommentsViewModel extends SessionViewModel {
  CommentsViewModel(
    this.repository,
    this.postId,
    Session session, {
    this.profiles,
    this.imagePicker,
    this.forum = false,
    this.articleAuthorId = 0,
    this.initialCommentId,
    this.canAcceptReplies = false,
    this.onAcceptReply,
  }) : super(session) {
    comments = PagedListViewModel(
      (page) =>
          repository.page(postId, page, sort: sort, authorOnly: authorOnly),
      (item) => item.id,
    );
  }

  final CommentRepository repository;
  final ProfileRepository? profiles;
  final ImagePickerService? imagePicker;
  final int postId;
  final bool forum;
  final int? initialCommentId;
  int articleAuthorId;
  bool canAcceptReplies;
  final Future<void> Function(int replyId)? onAcceptReply;

  void setArticleAuthorId(int value, {bool notify = true}) {
    if (articleAuthorId == value) return;
    articleAuthorId = value;
    if (notify && !disposed) notifyListeners();
  }

  bool get isArticleAuthor =>
      isLoggedIn &&
      !forum &&
      articleAuthorId > 0 &&
      articleAuthorId == session.profile?.id;

  bool canPinComment(Comment comment) =>
      canPin && isArticleAuthor && comment.parentId == 0 && !comment.pending;

  CommentCapabilities? get capabilities => repository is CommentCapabilities
      ? repository as CommentCapabilities
      : null;
  bool get canEdit => capabilities?.canEdit ?? true;
  bool get canDelete => capabilities?.canDelete ?? true;
  bool get canPin => capabilities?.canPin ?? true;
  bool get canFilterByAuthor => capabilities?.canFilterByAuthor ?? true;
  bool get canReport => profiles != null;
  bool get canMention => profiles != null;
  bool get canUploadImages => imagePicker != null;
  List<SmileyCategory> get smileyCategories =>
      capabilities?.smileyCategories ?? const [];

  late final PagedListViewModel<Comment> comments;
  CommentSort sort = CommentSort.recent;
  bool authorOnly = false, busy = false, pendingSubmitted = false;
  static const maxContentLength = 4000;
  static const maxAttachmentCount = 6;
  static const maxMentionCount = 10;

  // Per-page, per-account drafts; never persisted or shared between targets.
  final _drafts = <(int?, int?), String>{};
  final _draftAttachments = <(int?, int?), ImageAttachmentListController>{};
  final _draftMentions = <(int?, int?), List<CommentMention>>{};
  final _childPages = <int, int>{};
  Set<int> loadingChildParents = const {};
  int? highlightedCommentId;
  int? expandedThreadRootId;
  bool _initialCommentAttempted = false;
  bool _editorOpen = false;
  String? error;

  bool beginEditing() {
    if (disposed || busy || _editorOpen) return false;
    _editorOpen = true;
    return true;
  }

  void endEditing() => _editorOpen = false;

  String draft({Comment? editing, Comment? replying}) =>
      _drafts[(editing?.id, replying?.id)] ?? editing?.rawText ?? '';

  List<CommentMention> draftMentions({Comment? editing, Comment? replying}) =>
      List.unmodifiable(
        _draftMentions[(editing?.id, replying?.id)] ?? const [],
      );

  Future<List<UserProfile>> searchMentionUsers(String query) async {
    final repo = profiles;
    final trimmed = query.trim();
    if (disposed || repo == null || trimmed.isEmpty) return const [];
    final slice = await repo.searchUsers(1, trimmed);
    if (disposed) return const [];
    return List.unmodifiable(slice.items.take(8));
  }

  void addDraftMention(
    CommentMention mention, {
    required int identityGeneration,
    Comment? editing,
    Comment? replying,
  }) {
    if (disposed ||
        !isLoggedIn ||
        session.generation != identityGeneration ||
        editing != null ||
        mention.id <= 0 ||
        mention.name.trim().isEmpty) {
      return;
    }
    final key = (editing?.id, replying?.id);
    final list = _draftMentions.putIfAbsent(key, () => <CommentMention>[]);
    list.add(CommentMention(id: mention.id, name: mention.name.trim()));
  }

  List<int> resolvedMentionUserIds(
    String text, {
    Comment? editing,
    Comment? replying,
  }) {
    if (editing != null) return const [];
    final tracked = _draftMentions[(editing?.id, replying?.id)];
    if (tracked == null || tracked.isEmpty) return const [];
    return resolveMentionUserIds(text, tracked, maxCount: maxMentionCount);
  }

  void _onAttachmentsChanged() {
    if (!disposed) notifyListeners();
  }

  ImageAttachmentListController _attachmentsFor((int?, int?) key) =>
      _draftAttachments.putIfAbsent(key, () {
        final generation = session.generation;
        final controller = ImageAttachmentListController(
          maxCount: maxAttachmentCount,
          idPrefix: 'comment-img-',
          picker: imagePicker,
          onUpload: repository.uploadCommentImage,
          canMutate: () => !disposed && !busy,
          isValid: () =>
              !disposed && isLoggedIn && session.generation == generation,
          onError: (message) {
            error = message;
            if (message != null && !disposed) notifyListeners();
          },
        );
        controller.addListener(_onAttachmentsChanged);
        return controller;
      });

  void _disposeAttachmentController((int?, int?) key) {
    final controller = _draftAttachments.remove(key);
    if (controller == null) return;
    controller.removeListener(_onAttachmentsChanged);
    controller.dispose();
  }

  void _disposeAllAttachmentControllers() {
    for (final controller in _draftAttachments.values) {
      controller.removeListener(_onAttachmentsChanged);
      controller.dispose();
    }
    _draftAttachments.clear();
  }

  List<CommentImageAttachment> draftAttachments({
    Comment? editing,
    Comment? replying,
  }) => _draftAttachments[(editing?.id, replying?.id)]?.items ?? const [];

  bool hasUploadingAttachments({Comment? editing, Comment? replying}) =>
      _draftAttachments[(editing?.id, replying?.id)]?.hasUploading ?? false;

  bool hasFailedAttachments({Comment? editing, Comment? replying}) =>
      _draftAttachments[(editing?.id, replying?.id)]?.hasFailed ?? false;

  List<String> uploadedAttachmentUrls({Comment? editing, Comment? replying}) =>
      _draftAttachments[(editing?.id, replying?.id)]?.uploadedUrls ?? const [];

  Future<void> pickAndUploadAttachment({
    required int identityGeneration,
    Comment? editing,
    Comment? replying,
  }) async {
    if (disposed ||
        busy ||
        imagePicker == null ||
        editing != null ||
        !isLoggedIn ||
        session.generation != identityGeneration) {
      return;
    }
    final key = (editing?.id, replying?.id);
    final existing = _draftAttachments[key];
    if (existing != null && existing.items.length >= maxAttachmentCount) {
      error = '单条评论最多上传 $maxAttachmentCount 张图片';
      notifyListeners();
      return;
    }
    final controller = _attachmentsFor(key);
    await controller.pickAndUpload();
    if (controller.items.isEmpty &&
        identical(_draftAttachments[key], controller)) {
      _disposeAttachmentController(key);
    }
  }

  Future<void> retryAttachment(
    String id, {
    required int identityGeneration,
    Comment? editing,
    Comment? replying,
  }) async {
    if (disposed ||
        busy ||
        !isLoggedIn ||
        session.generation != identityGeneration) {
      return;
    }
    final controller = _draftAttachments[(editing?.id, replying?.id)];
    if (controller == null) return;
    await controller.retry(id);
  }

  void removeAttachment(String id, {Comment? editing, Comment? replying}) {
    if (disposed || busy) return;
    final key = (editing?.id, replying?.id);
    final controller = _draftAttachments[key];
    if (controller == null) return;
    controller.remove(id);
    if (controller.items.isEmpty) {
      _disposeAttachmentController(key);
    }
  }

  void rememberDraft(
    String text, {
    required int identityGeneration,
    Comment? editing,
    Comment? replying,
  }) {
    if (disposed || !isLoggedIn || session.generation != identityGeneration) {
      return;
    }
    final key = (editing?.id, replying?.id);
    _drafts.remove(key);
    if (text.trim().isEmpty) {
      _draftMentions.remove(key);
    }
    if (text == (editing?.rawText ?? '')) return;
    _drafts[key] = text.characters.take(maxContentLength).toString();
    while (_drafts.length > 8) {
      _drafts.remove(_drafts.keys.first);
    }
  }

  bool owns(Comment comment) =>
      isLoggedIn &&
      !comment.authorGuest &&
      comment.authorId > 0 &&
      comment.authorId == session.profile?.id;

  void filter({CommentSort? order, bool? onlyAuthor}) {
    sort = order ?? sort;
    authorOnly = canFilterByAuthor && (onlyAuthor ?? authorOnly);
    _childPages.clear();
    loadingChildParents = const {};
    comments.refresh(discard: true);
    notifyListeners();
  }

  Future<Comment?> focusInitialComment() async {
    final targetId = initialCommentId;
    if (disposed ||
        forum ||
        targetId == null ||
        targetId <= 0 ||
        _initialCommentAttempted) {
      return null;
    }
    _initialCommentAttempted = true;
    for (final root in comments.items) {
      if (root.id == targetId) {
        highlightedCommentId = targetId;
        if (root.children.isNotEmpty || root.remainingReplies > 0) {
          expandedThreadRootId = root.id;
        }
        notifyListeners();
        return root;
      }
      if (root.children.any((child) => child.id == targetId)) {
        highlightedCommentId = targetId;
        expandedThreadRootId = root.id;
        notifyListeners();
        return root;
      }
    }
    final request = revision;
    try {
      final root = await repository.commentThread(postId, targetId);
      if (disposed || request != revision || root == null) return null;
      final existing = comments.items
          .where((item) => item.id == root.id)
          .firstOrNull;
      if (existing != null) {
        final seen = <int>{for (final item in existing.children) item.id};
        final merged = <Comment>[
          ...existing.children,
          for (final item in root.children)
            if (seen.add(item.id)) item,
        ];
        comments.replaceItem(
          _copy(
            existing,
            children: merged,
            remainingReplies: math.min(
              existing.remainingReplies,
              root.remainingReplies,
            ),
          ),
        );
      } else {
        comments.prepend(root);
      }
      highlightedCommentId = targetId;
      expandedThreadRootId = root.id;
      notifyListeners();
      return root;
    } catch (_) {
      return null;
    }
  }

  Future<void> loadMoreReplies(Comment parent) async {
    if (disposed || loadingChildParents.contains(parent.id)) return;
    final request = revision;
    final nextPage = (_childPages[parent.id] ?? 0) + 1;
    loadingChildParents = {...loadingChildParents, parent.id};
    notifyListeners();
    try {
      final slice = await repository.childReplies(postId, parent.id, nextPage);
      if (disposed || request != revision) return;
      _childPages[parent.id] = nextPage;
      final root = comments.items
          .where((item) => item.id == parent.id)
          .firstOrNull;
      if (root == null) return;
      final seen = <int>{for (final item in root.children) item.id};
      final merged = <Comment>[
        ...root.children,
        for (final item in slice.items)
          if (seen.add(item.id)) item,
      ];
      final addedCount = merged.length - root.children.length;
      final nextRemaining = slice.hasMore
          ? math.max(1, root.remainingReplies - addedCount)
          : 0;
      comments.replaceItem(
        _copy(root, children: merged, remainingReplies: nextRemaining),
      );
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '加载更多回复失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        loadingChildParents = {...loadingChildParents}..remove(parent.id);
        notifyListeners();
      }
    }
  }

  Future<bool> save(String text, {Comment? editing, Comment? replying}) async {
    if (busy || disposed) return false;
    if (editing != null && !canEdit) return false;
    if (editing == null &&
        hasUploadingAttachments(editing: editing, replying: replying)) {
      error = '图片正在上传中，请稍候';
      notifyListeners();
      return false;
    }
    if (editing == null &&
        hasFailedAttachments(editing: editing, replying: replying)) {
      error = '存在上传失败的图片，请重试或移除后再发送';
      notifyListeners();
      return false;
    }
    final attachedImages = editing == null
        ? uploadedAttachmentUrls(editing: editing, replying: replying)
        : const <String>[];
    if (text.trim().isEmpty && attachedImages.isEmpty) {
      error = '请填写评论内容';
      notifyListeners();
      return false;
    }
    if (text.characters.length > maxContentLength) {
      error = '评论不能超过 $maxContentLength 字';
      notifyListeners();
      return false;
    }
    return _mutate((isCurrent) async {
      Comment? created;
      if (editing != null) {
        await repository.edit(editing.id, text);
      } else {
        final key = (editing?.id, replying?.id);
        final trackedMentions = _draftMentions[key] ?? const <CommentMention>[];
        final activeClaims = claimCommentMentions(text, trackedMentions);
        final activeMentionIds = resolveMentionUserIds(
          text,
          trackedMentions,
          maxCount: maxMentionCount,
        );
        final activeMentions = [
          for (final claim in activeClaims)
            CommentMention(id: claim.id, name: claim.name),
        ];
        created = await repository.submit(
          postId,
          text,
          parentId: replying?.id ?? 0,
          images: attachedImages,
          mentionUserIds: activeMentionIds,
          mentions: activeMentions,
        );
      }
      if (isCurrent()) {
        pendingSubmitted = created?.pending == true;
        final key = (editing?.id, replying?.id);
        _drafts.remove(key);
        _disposeAttachmentController(key);
        _draftMentions.remove(key);
        _childPages.clear();
        await comments.refresh();
      }
    });
  }

  Future<bool> delete(Comment comment) => !canDelete
      ? Future.value(false)
      : _mutate((isCurrent) async {
          await repository.delete(comment.id);
          if (isCurrent()) {
            _childPages.clear();
            await comments.refresh();
          }
        });

  Future<bool> accept(Comment comment) {
    final handler = onAcceptReply;
    if (!canAcceptReplies || handler == null || comment.parentId != 0) {
      return Future.value(false);
    }
    return _mutate((isCurrent) async {
      await handler(comment.id);
      if (isCurrent()) {
        canAcceptReplies = false;
        await comments.refresh();
      }
    });
  }

  Future<void> reportComment(
    Comment comment, {
    required String reason,
    required String detail,
  }) async {
    final repo = profiles;
    if (repo == null) return;
    await repo.reportTarget(
      forum ? ReportTargetKind.reply : ReportTargetKind.comment,
      comment.id,
      reason: reason,
      description: detail,
    );
  }

  Future<bool> toggleSticky(Comment comment) => !canPinComment(comment)
      ? Future.value(false)
      : _mutate((isCurrent) async {
          final pinned = await repository.toggleSticky(comment.id);
          if (!isCurrent()) return;
          for (final item in comments.items) {
            if (item.id == comment.id) {
              if (item.isSticky != pinned) {
                comments.replaceItem(_copy(item, isSticky: pinned));
              }
            } else if (pinned && item.isSticky) {
              comments.replaceItem(_copy(item, isSticky: false));
            }
          }
          await comments.refresh();
        });

  Future<bool> like(Comment comment) => _mutate((isCurrent) async {
    final result = await repository.toggleLike(comment.id);
    if (!isCurrent()) return;
    for (final root in comments.items) {
      if (root.id == comment.id) {
        comments.replaceItem(_copy(root, like: result));
        break;
      }
      if (root.children.any((item) => item.id == comment.id)) {
        comments.replaceItem(
          _copy(
            root,
            children: [
              for (final child in root.children)
                child.id == comment.id ? _copy(child, like: result) : child,
            ],
          ),
        );
        break;
      }
    }
  });

  Comment _copy(
    Comment value, {
    LikeState? like,
    bool? isSticky,
    List<Comment>? children,
    int? remainingReplies,
  }) => Comment(
    value.id,
    value.author,
    value.avatar,
    value.text,
    value.date,
    authorId: value.authorId,
    authorLevel: value.authorLevel,
    authorGuest: value.authorGuest,
    parentId: value.parentId,
    rawText: value.rawText,
    likes: like?.count ?? value.likes,
    isLiked: like?.isLiked ?? value.isLiked,
    isSticky: isSticky ?? value.isSticky,
    isHighlighted: value.isHighlighted,
    isAccepted: value.isAccepted,
    pending: value.pending,
    floorNo: value.floorNo,
    replyTo: value.replyTo,
    editedAt: value.editedAt,
    remainingReplies: remainingReplies ?? value.remainingReplies,
    parts: value.parts,
    images: value.images,
    children: children ?? value.children,
  );

  Future<bool> _mutate(
    Future<void> Function(bool Function() isCurrent) action,
  ) async {
    if (busy || disposed) return false;
    if (!isLoggedIn) {
      error = '请先登录';
      notifyListeners();
      return false;
    }
    final request = revision;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action(() => !disposed && request == revision);
      return !disposed && request == revision;
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '操作失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    _drafts.clear();
    _disposeAllAttachmentControllers();
    _draftMentions.clear();
    _childPages.clear();
    loadingChildParents = const {};
    highlightedCommentId = null;
    expandedThreadRootId = null;
    _initialCommentAttempted = false;
    pendingSubmitted = false;
    comments.reset();
    busy = false;
    error = null;
    comments.loadNext();
  }

  @override
  void dispose() {
    _drafts.clear();
    _disposeAllAttachmentControllers();
    _draftMentions.clear();
    _childPages.clear();
    comments.dispose();
    super.dispose();
  }
}
