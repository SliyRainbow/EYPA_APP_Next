import 'dart:async';
import 'package:flutter/foundation.dart';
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
import '../comments/mention_user_search.dart';

/// Core post loading/error/content slice used by the post header and body.
@immutable
class CommunityDetailCoreState {
  const CommunityDetailCoreState({
    required this.loading,
    required this.error,
    required this.post,
  });

  final bool loading;
  final String? error;
  final CommunityPost? post;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommunityDetailCoreState &&
          other.loading == loading &&
          other.error == error &&
          identical(other.post, post);

  @override
  int get hashCode => Object.hash(loading, error, identityHashCode(post));
}

/// AppBar action state slice (edit/delete menu vs report button).
@immutable
class CommunityDetailAppBarState {
  const CommunityDetailAppBarState({
    required this.hasPost,
    required this.isOwnTopic,
    required this.deleting,
    required this.canReport,
  });

  final bool hasPost;
  final bool isOwnTopic;
  final bool deleting;
  final bool canReport;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommunityDetailAppBarState &&
          other.hasPost == hasPost &&
          other.isOwnTopic == isOwnTopic &&
          other.deleting == deleting &&
          other.canReport == canReport;

  @override
  int get hashCode => Object.hash(hasPost, isOwnTopic, deleting, canReport);
}

/// Poll display, selection, and submission slice.
@immutable
class CommunityDetailPollState {
  const CommunityDetailPollState({
    required this.poll,
    required this.selectedOptionIds,
    required this.submitting,
  });

  final ForumPoll? poll;
  final Set<int> selectedOptionIds;
  final bool submitting;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommunityDetailPollState &&
          identical(other.poll, poll) &&
          other.submitting == submitting &&
          setEquals(other.selectedOptionIds, selectedOptionIds);

  @override
  int get hashCode => Object.hash(
    identityHashCode(poll),
    submitting,
    Object.hashAllUnordered(selectedOptionIds),
  );
}

/// Bottom action bar state slice (vote, score, favorite, reply count).
@immutable
class CommunityDetailActionBarState {
  const CommunityDetailActionBarState({
    required this.hasPost,
    required this.score,
    required this.vote,
    required this.voting,
    required this.isFavorited,
    required this.favoriting,
    required this.replies,
  });

  final bool hasPost;
  final int score;
  final CommunityVote vote;
  final bool voting;
  final bool isFavorited;
  final bool favoriting;
  final int replies;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommunityDetailActionBarState &&
          other.hasPost == hasPost &&
          other.score == score &&
          other.vote == vote &&
          other.voting == voting &&
          other.isFavorited == isFavorited &&
          other.favoriting == favoriting &&
          other.replies == replies;

  @override
  int get hashCode => Object.hash(
    hasPost,
    score,
    vote,
    voting,
    isFavorited,
    favoriting,
    replies,
  );
}

class CommunityDetailViewModel extends SessionViewModel {
  CommunityDetailViewModel(
    this.repository,
    this.summary,
    Session session, {
    this.profiles,
    this.smileyCategories = const [],
    this.imagePicker,
  }) : super(session) {
    _actionBarState = ValueNotifier<CommunityDetailActionBarState>(
      _buildActionBarState(),
    );
  }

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

  final ValueNotifier<CommunityDetailCoreState> _coreState =
      ValueNotifier<CommunityDetailCoreState>(
        const CommunityDetailCoreState(loading: true, error: null, post: null),
      );
  final ValueNotifier<CommunityDetailAppBarState> _appBarState =
      ValueNotifier<CommunityDetailAppBarState>(
        const CommunityDetailAppBarState(
          hasPost: false,
          isOwnTopic: false,
          deleting: false,
          canReport: false,
        ),
      );
  final ValueNotifier<CommunityDetailPollState> _pollState =
      ValueNotifier<CommunityDetailPollState>(
        const CommunityDetailPollState(
          poll: null,
          selectedOptionIds: {},
          submitting: false,
        ),
      );
  final ValueNotifier<List<ForumHighlightReply>> _highlightedReplies =
      ValueNotifier<List<ForumHighlightReply>>(const []);
  final ValueNotifier<List<CommunityPost>> _relatedTopics =
      ValueNotifier<List<CommunityPost>>(const []);
  late final ValueNotifier<CommunityDetailActionBarState> _actionBarState;
  final ValueNotifier<String?> _actionError = ValueNotifier<String?>(null);

  ValueListenable<CommunityDetailCoreState> get coreStateListenable =>
      _coreState;
  ValueListenable<CommunityDetailAppBarState> get appBarListenable =>
      _appBarState;
  ValueListenable<CommunityDetailPollState> get pollListenable => _pollState;
  ValueListenable<List<ForumHighlightReply>> get highlightedRepliesListenable =>
      _highlightedReplies;
  ValueListenable<List<CommunityPost>> get relatedTopicsListenable =>
      _relatedTopics;
  ValueListenable<CommunityDetailActionBarState> get actionBarListenable =>
      _actionBarState;
  ValueListenable<String?> get actionErrorListenable => _actionError;

  bool get isFavorited => post?.isFavorited ?? summary.isFavorited;
  int get favoriteCount => post?.favorites ?? summary.favorites;
  bool get isOwnTopic {
    final ownerId = post?.authorId ?? summary.authorId;
    return isLoggedIn && ownerId > 0 && ownerId == session.profile?.id;
  }

  bool get canAcceptReply =>
      isOwnTopic && (post?.isQuestion ?? false) && !(post?.solved ?? true);

  void _syncCoreState() {
    if (disposed) return;
    _coreState.value = CommunityDetailCoreState(
      loading: loading,
      error: error,
      post: post,
    );
  }

  void _syncAppBarState() {
    if (disposed) return;
    final hasPost = post != null;
    final own = hasPost && isOwnTopic;
    _appBarState.value = CommunityDetailAppBarState(
      hasPost: hasPost,
      isOwnTopic: own,
      deleting: deleting,
      canReport: hasPost && !own && profiles != null,
    );
  }

  void _syncPollState() {
    if (disposed) return;
    _pollState.value = CommunityDetailPollState(
      poll: post?.poll,
      selectedOptionIds: selectedPollOptions.isEmpty
          ? const {}
          : Set<int>.unmodifiable(selectedPollOptions),
      submitting: pollVoting,
    );
  }

  CommunityDetailActionBarState _buildActionBarState() =>
      CommunityDetailActionBarState(
        hasPost: post != null,
        score: score?.score ?? 0,
        vote: score?.vote ?? CommunityVote.none,
        voting: voting,
        isFavorited: isFavorited,
        favoriting: favoriting,
        replies: post?.replies ?? 0,
      );

  void _syncActionBarState() {
    if (disposed) return;
    _actionBarState.value = _buildActionBarState();
  }

  void _syncActionError() {
    if (disposed) return;
    _actionError.value = actionError;
  }

  Future<void> load() async {
    if (disposed) return;
    final request = ++revision;
    loading = true;
    error = null;
    _syncCoreState();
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
        _syncCoreState();
        _syncAppBarState();
        _syncPollState();
        _syncActionBarState();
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
      final nextHighlights = List<ForumHighlightReply>.unmodifiable(
        results[0] as List<ForumHighlightReply>,
      );
      final nextRelated = List<CommunityPost>.unmodifiable(
        results[1] as List<CommunityPost>,
      );
      if (nextHighlights.isNotEmpty || highlightedReplies.isNotEmpty) {
        highlightedReplies = nextHighlights;
        _highlightedReplies.value = nextHighlights;
      }
      if (nextRelated.isNotEmpty || relatedTopics.isNotEmpty) {
        relatedTopics = nextRelated;
        _relatedTopics.value = nextRelated;
      }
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
    _syncPollState();
    notifyListeners();
  }

  Future<bool> submitPollVote() async {
    final poll = post?.poll;
    if (poll == null || pollVoting || disposed || selectedPollOptions.isEmpty) {
      return false;
    }
    if (!isLoggedIn) {
      actionError = '请先登录';
      _syncActionError();
      notifyListeners();
      return false;
    }
    final request = revision;
    pollVoting = true;
    actionError = null;
    _syncPollState();
    _syncActionError();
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
        _syncPollState();
        _syncActionError();
        notifyListeners();
      }
    }
  }

  Future<String> uploadTopicImage(UploadableImage image) =>
      repository.uploadTopicImage(image);

  Future<List<UserProfile>> searchMentionUsers(String query) =>
      searchMentionCandidates(profiles, query, isCancelled: () => disposed);

  Future<CommunityPost> updateTopic(UpdateForumTopic patch) async {
    final token = revision;
    final updated = await repository.updateTopic(summary.id, patch);
    if (!disposed && token == revision) {
      post = updated;
      score = CommunityScore(updated.score, updated.vote);
      changed = true;
      _syncCoreState();
      _syncAppBarState();
      _syncPollState();
      _syncActionBarState();
      notifyListeners();
    }
    return updated;
  }

  Future<bool> deleteTopic() async {
    if (deleting || disposed || !isOwnTopic) return false;
    final request = revision;
    deleting = true;
    actionError = null;
    _syncAppBarState();
    _syncActionError();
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
        _syncAppBarState();
        _syncActionError();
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
      _syncCoreState();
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
    _syncActionBarState();
    _syncActionError();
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
        _syncActionBarState();
        _syncActionError();
        notifyListeners();
      }
    }
  }

  Future<void> toggleFavorite() async {
    if (favoriting || disposed || post == null) return;
    if (!isLoggedIn) {
      actionError = '请先登录';
      _syncActionError();
      notifyListeners();
      return;
    }
    final request = revision;
    favoriting = true;
    actionError = null;
    _syncActionBarState();
    _syncActionError();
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
        _syncActionBarState();
        _syncActionError();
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
    _syncAppBarState();
    _syncPollState();
    _syncActionBarState();
    _highlightedReplies.value = const [];
    _relatedTopics.value = const [];
    _actionError.value = null;
    load();
  }

  @override
  void dispose() {
    _coreState.dispose();
    _appBarState.dispose();
    _pollState.dispose();
    _highlightedReplies.dispose();
    _relatedTopics.dispose();
    _actionBarState.dispose();
    _actionError.dispose();
    super.dispose();
  }
}
