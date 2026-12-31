import 'dart:async';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/community_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/images/image_picker_service.dart';

class CommunityDetailViewModel extends SessionViewModel {
  CommunityDetailViewModel(
    this.repository,
    this.summary,
    Session session, {
    this.profiles,
    this.smileyCategories = const [],
    this.imagePicker,
  }) : super(session);

  final CommunityRepository repository;
  final ProfileRepository? profiles;
  final List<SmileyCategory> smileyCategories;
  final ImagePickerService? imagePicker;
  final CommunityPost summary;
  CommunityPost? post;
  CommunityScore? score;
  List<ForumBoard> boards = const [];
  List<ForumHighlightReply> highlightedReplies = const [];
  List<CommunityPost> relatedTopics = const [];
  Set<int> selectedPollOptions = const {};
  bool loading = true,
      voting = false,
      favoriting = false,
      pollVoting = false,
      deleting = false,
      deleted = false,
      changed = false;
  String? error, actionError;

  bool get isFavorited => post?.isFavorited ?? summary.isFavorited;
  int get favoriteCount => post?.favorites ?? summary.favorites;
  bool get isOwnTopic {
    final ownerId = post?.authorId ?? summary.authorId;
    return isLoggedIn && ownerId > 0 && ownerId == session.profile?.id;
  }

  bool get canAcceptReply =>
      isOwnTopic && (post?.isQuestion ?? false) && !(post?.solved ?? true);

  Future<void> load() async {
    if (disposed) return;
    final request = ++revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final detailFuture = repository.detail(summary.id);
      unawaited(_loadExtras(request, summary.id));
      final result = await detailFuture;
      if (disposed || request != revision) return;
      post = result;
      score = CommunityScore(result.score, result.vote);
      selectedPollOptions = {...?result.poll?.votedOptionIds};
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '加载帖子详情失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _loadExtras(int request, int topicId) async {
    try {
      final results = await Future.wait<Object>([
        repository
            .highlightedReplies(topicId)
            .catchError((_) => const <ForumHighlightReply>[]),
        repository
            .relatedTopics(topicId)
            .catchError((_) => const <CommunityPost>[]),
      ]);
      if (disposed || request != revision) return;
      highlightedReplies = List.unmodifiable(
        results[0] as List<ForumHighlightReply>,
      );
      relatedTopics = List.unmodifiable(results[1] as List<CommunityPost>);
      notifyListeners();
    } catch (_) {}
  }

  Future<List<ForumBoard>> ensureBoards() async {
    if (boards.isNotEmpty) return boards;
    final token = revision;
    try {
      final loaded = await repository.boards();
      if (disposed || token != revision) return const [];
      boards = List.unmodifiable(loaded);
    } catch (_) {}
    return boards;
  }

  void togglePollOption(int optionId) {
    final poll = post?.poll;
    if (poll == null || poll.ended || poll.hasVoted || pollVoting) return;
    if (poll.kind == ForumPollKind.multiple) {
      final next = {...selectedPollOptions};
      if (!next.remove(optionId) && next.length < 8) {
        next.add(optionId);
      }
      selectedPollOptions = next;
    } else {
      selectedPollOptions = {optionId};
    }
    notifyListeners();
  }

  Future<bool> submitPollVote() async {
    final poll = post?.poll;
    if (poll == null || pollVoting || disposed || selectedPollOptions.isEmpty) {
      return false;
    }
    if (!isLoggedIn) {
      actionError = '请先登录';
      notifyListeners();
      return false;
    }
    final request = revision;
    pollVoting = true;
    actionError = null;
    notifyListeners();
    try {
      final updated = await repository.votePoll(
        summary.id,
        selectedPollOptions.toList(growable: false),
      );
      if (disposed || request != revision) return false;
      post = post?.copyWith(poll: updated);
      selectedPollOptions = {...updated.votedOptionIds};
      changed = true;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '投票失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        pollVoting = false;
        notifyListeners();
      }
    }
  }

  Future<String> uploadTopicImage(UploadableImage image) =>
      repository.uploadTopicImage(image);

  Future<List<UserProfile>> searchMentionUsers(String query) async {
    final repo = profiles;
    final trimmed = query.trim();
    if (disposed || repo == null || trimmed.isEmpty) return const [];
    final slice = await repo.searchUsers(1, trimmed);
    if (disposed) return const [];
    return List.unmodifiable(slice.items.take(8));
  }

  Future<CommunityPost> updateTopic(UpdateForumTopic patch) async {
    final token = revision;
    final updated = await repository.updateTopic(summary.id, patch);
    if (!disposed && token == revision) {
      post = updated;
      score = CommunityScore(updated.score, updated.vote);
      changed = true;
      notifyListeners();
    }
    return updated;
  }

  Future<bool> deleteTopic() async {
    if (deleting || disposed || !isOwnTopic) return false;
    final request = revision;
    deleting = true;
    actionError = null;
    notifyListeners();
    try {
      await repository.deleteTopic(summary.id);
      if (disposed || request != revision) return false;
      deleted = true;
      changed = true;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '删除帖子失败，请稍后重试');
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        deleting = false;
        notifyListeners();
      }
    }
  }

  Future<void> acceptReply(int replyId) async {
    final token = revision;
    await repository.acceptReply(summary.id, replyId);
    if (!disposed && token == revision) {
      post = post?.copyWith(solved: true, acceptedReplyId: replyId);
      changed = true;
      notifyListeners();
    }
  }

  Future<void> reportTopic(String reason, String detail) async {
    final repo = profiles;
    if (repo == null) return;
    await repo.reportTarget(
      ReportTargetKind.topic,
      summary.id,
      reason: reason,
      description: detail,
    );
  }

  Future<void> vote(bool positive) async {
    if (voting || disposed) return;
    final request = revision;
    voting = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await repository.vote(summary.id, positive: positive);
      if (!disposed && request == revision) {
        score = result;
        post = post?.copyWith(scoreState: result);
        changed = true;
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '操作失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        voting = false;
        notifyListeners();
      }
    }
  }

  Future<void> toggleFavorite() async {
    if (favoriting || disposed || post == null) return;
    if (!isLoggedIn) {
      actionError = '请先登录';
      notifyListeners();
      return;
    }
    final request = revision;
    favoriting = true;
    actionError = null;
    notifyListeners();
    try {
      final state = await repository.setTopicFavorite(summary.id, !isFavorited);
      if (!disposed && request == revision) {
        post = post?.copyWith(favorite: state);
        changed = true;
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '更新收藏状态失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        favoriting = false;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    post = null;
    changed = deleted = false;
    boards = const [];
    relatedTopics = const [];
    highlightedReplies = const [];
    score = null;
    selectedPollOptions = const {};
    voting = false;
    favoriting = false;
    pollVoting = false;
    deleting = false;
    actionError = null;
    load();
  }
}
