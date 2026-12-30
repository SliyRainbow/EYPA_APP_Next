import 'dart:math' as math;
import 'package:flutter/widgets.dart' show StringCharacters;
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/comment_repository.dart';
import '../../domain/repositories/profile_repository.dart';

class CommentsViewModel extends SessionViewModel {
  CommentsViewModel(
    this.repository,
    this.postId,
    Session session, {
    this.profiles,
    this.forum = false,
    this.articleAuthorId = 0,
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
  final int postId;
  final bool forum;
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
  List<SmileyCategory> get smileyCategories =>
      capabilities?.smileyCategories ?? const [];

  late final PagedListViewModel<Comment> comments;
  CommentSort sort = CommentSort.recent;
  bool authorOnly = false, busy = false, pendingSubmitted = false;
  static const maxContentLength = 4000;

  // Per-page, per-account drafts; never persisted or shared between targets.
  final _drafts = <(int?, int?), String>{};
  final _childPages = <int, int>{};
  Set<int> loadingChildParents = const {};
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
    if (text.trim().isEmpty) {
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
        created = await repository.submit(
          postId,
          text,
          parentId: replying?.id ?? 0,
        );
      }
      if (isCurrent()) {
        pendingSubmitted = created?.pending == true;
        _drafts.remove((editing?.id, replying?.id));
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
    _childPages.clear();
    loadingChildParents = const {};
    pendingSubmitted = false;
    comments.reset();
    busy = false;
    error = null;
    comments.loadNext();
  }

  @override
  void dispose() {
    _drafts.clear();
    _childPages.clear();
    comments.dispose();
    super.dispose();
  }
}
