import 'dart:async';
import '../../core/auth/session.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/community_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/images/image_picker_service.dart';

class CommunityViewModel extends PagedListViewModel<CommunityPost> {
  CommunityViewModel(
    CommunityRepository repository, {
    Session? session,
    ProfileRepository? profiles,
    List<SmileyCategory> smileyCategories = const [],
    ImagePickerService? imagePicker,
  }) : this._(
         _CommunityQuery(repository),
         session: session,
         profiles: profiles,
         smileyCategories: smileyCategories,
         imagePicker: imagePicker,
       );

  CommunityViewModel._(
    this._query, {
    this.session,
    this.profiles,
    this.smileyCategories = const [],
    this.imagePicker,
  }) : super(_query.fetch, (post) => post.id) {
    _owner = session?.generation;
    session?.addListener(_identityChanged);
  }
  int? _owner;
  void _identityChanged() {
    if (_closed || _owner == session?.generation) return;
    _owner = session?.generation;
    boards = const [];
    boardsLoading = boardFollowBusy = false;
    boardActionError = null;
    if (started) {
      unawaited(refresh(discard: true));
    } else {
      notifyListeners();
    }
    unawaited(loadBoards());
  }

  final _CommunityQuery _query;
  final Session? session;
  final ProfileRepository? profiles;
  final List<SmileyCategory> smileyCategories;
  final ImagePickerService? imagePicker;

  CommunityRepository get repository => _query.repository;

  Future<List<UserProfile>> searchMentionUsers(String query) async {
    final repo = profiles;
    final trimmed = query.trim();
    if (_closed || repo == null || trimmed.isEmpty) return const [];
    final slice = await repo.searchUsers(1, trimmed);
    if (_closed) return const [];
    return List.unmodifiable(slice.items.take(8));
  }

  Future<String> uploadTopicImage(UploadableImage image) =>
      _query.repository.uploadTopicImage(image);
  List<ForumBoard> boards = const [];
  List<ForumHighlight> highlights = const [];
  List<ForumSubject> subjects = const [];
  bool boardsLoading = false;
  bool _discoveryLoaded = false;
  bool boardFollowBusy = false;
  String? boardActionError;
  bool _closed = false;

  CommunityFeed get feed => _query.feed;
  CommunitySort get sort => _query.sort;
  String? get boardSlug => _query.boardSlug;
  int? get subjectId => _query.subjectId;
  bool get isLoggedIn => session?.isLoggedIn ?? false;

  ForumBoard? get selectedBoard {
    final slug = boardSlug;
    if (slug == null) return null;
    return boards.where((b) => b.slug == slug).firstOrNull;
  }

  ForumSubject? get selectedSubject {
    final id = subjectId;
    if (id == null) return null;
    return subjects.where((s) => s.id == id).firstOrNull;
  }

  Future<void> initializeCommunity() async {
    await Future.wait([loadBoards(), _loadDiscovery()]);
  }

  Future<void> _loadDiscovery() async {
    if (_closed || _discoveryLoaded) return;
    _discoveryLoaded = true;
    try {
      final results = await Future.wait<Object>([
        _query.repository.highlights().catchError(
          (_) => const <ForumHighlight>[],
        ),
        _query.repository.subjects().catchError((_) => const <ForumSubject>[]),
      ]);
      if (_closed) return;
      highlights = List.unmodifiable(results[0] as List<ForumHighlight>);
      subjects = List.unmodifiable(results[1] as List<ForumSubject>);
      notifyListeners();
    } catch (_) {
      _discoveryLoaded = false;
    }
  }

  Future<void> loadBoards({bool force = false}) async {
    if (_closed || boardsLoading || (!force && boards.isNotEmpty)) return;
    final owner = _owner;
    boardsLoading = true;
    try {
      final result = await _query.repository.boards();
      if (_closed || owner != _owner) return;
      boards = List.unmodifiable(result);
    } catch (_) {
      /* Board chips degrade gracefully if board metadata is temporarily unreachable. */
    } finally {
      if (!_closed && owner == _owner) {
        boardsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> toggleSelectedBoardFollow() async {
    final board = selectedBoard;
    if (_closed || boardFollowBusy || board == null || !isLoggedIn) {
      return false;
    }
    final owner = _owner;
    boardFollowBusy = true;
    boardActionError = null;
    notifyListeners();
    try {
      final state = await _query.repository.setBoardFollowing(
        board.slug,
        !board.followed,
      );
      if (_closed || owner != _owner) return false;
      boards = List.unmodifiable([
        for (final item in boards)
          if (item.slug == board.slug)
            item.copyWith(followed: state.followed, followCount: state.count)
          else
            item,
      ]);
      return true;
    } catch (exception) {
      if (!_closed && owner == _owner) {
        boardActionError = formatUserError(
          exception,
          fallback: '更新板块关注状态失败，请稍后重试',
        );
      }
      return false;
    } finally {
      if (!_closed && owner == _owner) {
        boardFollowBusy = false;
        notifyListeners();
      }
    }
  }

  Future<void> select(CommunityFeed value) {
    if (_closed || feed == value) return Future.value();
    _query.feed = value;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> selectSort(CommunitySort value) {
    if (_closed || _query.sort == value) return Future.value();
    _query.sort = value;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> selectBoard(String? slug) {
    if (_closed) return Future.value();
    final normalized = slug != null && slug.trim().isNotEmpty
        ? slug.trim()
        : null;
    if (_query.boardSlug == normalized) return Future.value();
    _query.boardSlug = normalized;
    boardActionError = null;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<void> selectSubject(int? id) {
    if (_closed) return Future.value();
    final next = _query.subjectId == id ? null : id;
    if (_query.subjectId == next) return Future.value();
    _query.subjectId = next;
    notifyListeners();
    return refresh(discard: true);
  }

  Future<CommunityPost> createTopic(CreateForumTopic draft) async {
    final created = await _query.repository.createTopic(draft);
    if (!_closed) {
      await refresh();
    }
    return created;
  }

  @override
  void dispose() {
    if (_closed) return;
    session?.removeListener(_identityChanged);
    _closed = true;
    super.dispose();
  }
}

class _CommunityQuery {
  _CommunityQuery(this.repository);
  final CommunityRepository repository;
  CommunityFeed feed = CommunityFeed.latest;
  CommunitySort sort = CommunitySort.latestReply;
  String? boardSlug;
  int? subjectId;

  Future<PageSlice<CommunityPost>> fetch(int page) => repository.page(
    page,
    feed: feed,
    sort: feed == CommunityFeed.popular ? CommunitySort.hot : sort,
    boardSlug: boardSlug,
    subjectId: subjectId,
  );
}
