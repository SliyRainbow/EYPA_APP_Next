import 'dart:async';
import 'package:flutter/foundation.dart';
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
      _notifyNonItemChange();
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

  static final RegExp _markupPattern = RegExp(
    r'<[^>]*>|\[(?:g=|/?[a-zA-Z]+)[^\]]*\]',
  );
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  bool _partitionDirty = true;
  List<CommunityPost> _pinnedItems = const [];
  List<CommunityPost> _regularItems = const [];
  final Map<int, ({String body, String title, String excerpt})> _excerptCache =
      {};
  int _excerptParseCount = 0;
  int _partitionComputeCount = 0;

  @visibleForTesting
  int get excerptParseCount => _excerptParseCount;

  @visibleForTesting
  int get partitionComputeCount => _partitionComputeCount;

  static String computePlainExcerpt(String raw, String title) {
    if (raw.trim().isEmpty) return '';
    final decoded = raw
        .replaceAll(_markupPattern, ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(_whitespacePattern, ' ')
        .trim();
    if (decoded.isEmpty || decoded == title.trim()) return '';
    return decoded;
  }

  List<CommunityPost> get pinnedItems {
    _syncItemCachesIfNeeded();
    return _pinnedItems;
  }

  List<CommunityPost> get regularItems {
    _syncItemCachesIfNeeded();
    return _regularItems;
  }

  String plainExcerptFor(CommunityPost post) {
    final cached = _excerptCache[post.id];
    if (cached != null &&
        cached.body == post.body &&
        cached.title == post.title) {
      return cached.excerpt;
    }
    _excerptParseCount++;
    final excerpt = computePlainExcerpt(post.body, post.title);
    _excerptCache[post.id] = (
      body: post.body,
      title: post.title,
      excerpt: excerpt,
    );
    return excerpt;
  }

  void _syncItemCachesIfNeeded() {
    if (!_partitionDirty) return;
    _partitionDirty = false;
    _partitionComputeCount++;
    final current = items;
    if (current.isEmpty) {
      _pinnedItems = const [];
      _regularItems = const [];
      _excerptCache.clear();
      return;
    }
    final pinned = <CommunityPost>[];
    final regular = <CommunityPost>[];
    final activeIds = <int>{};
    for (final item in current) {
      activeIds.add(item.id);
      if (item.isSticky) {
        pinned.add(item);
      } else {
        regular.add(item);
      }
    }
    _pinnedItems = List.unmodifiable(pinned);
    _regularItems = List.unmodifiable(regular);
    _excerptCache.removeWhere((id, _) => !activeIds.contains(id));
  }

  void _notifyNonItemChange() {
    super.notifyListeners();
  }

  @override
  void notifyListeners() {
    _partitionDirty = true;
    super.notifyListeners();
  }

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
      _notifyNonItemChange();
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
        _notifyNonItemChange();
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
    _notifyNonItemChange();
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
        _notifyNonItemChange();
      }
    }
  }

  Future<void> select(CommunityFeed value) {
    if (_closed || feed == value) return Future.value();
    _query.feed = value;
    _notifyNonItemChange();
    return refresh(discard: true);
  }

  Future<void> selectSort(CommunitySort value) {
    if (_closed || _query.sort == value) return Future.value();
    _query.sort = value;
    _notifyNonItemChange();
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
    _notifyNonItemChange();
    return refresh(discard: true);
  }

  Future<void> selectSubject(int? id) {
    if (_closed) return Future.value();
    final next = _query.subjectId == id ? null : id;
    if (_query.subjectId == next) return Future.value();
    _query.subjectId = next;
    _notifyNonItemChange();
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
