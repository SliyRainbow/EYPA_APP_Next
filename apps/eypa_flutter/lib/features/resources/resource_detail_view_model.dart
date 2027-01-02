import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../app/app_settings.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/collection_folder.dart';
import '../../domain/models/literature.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/literature_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/resource_repository.dart';
import '../../domain/repositories/user_center_repository.dart';
import '../playback/subtitle_parser.dart';

/// Parsed timestamped LRC lyric line sorted chronologically.
class LrcLine {
  const LrcLine(
    this.time,
    this.text, {
    this.isCredit = false,
    this.isInterlude = false,
  });

  final Duration time;
  final String text;
  final bool isCredit;
  final bool isInterlude;
}

typedef SubtitleCueParser =
    Future<List<SubtitleCue>> Function(String raw, {required String format});

typedef LrcParser = Future<List<LrcLine>> Function(String raw, {int offsetMs});

class ResourceDetailViewModel extends SessionViewModel {
  ResourceDetailViewModel(
    this.repository,
    this.resource,
    Session session, {
    required this.profiles,
    this.literature,
    this.settings,
    this.userCenter,
    this.videoRoomGateway,
    SubtitleCueParser? parseSubtitle,
    LrcParser? parseLrc,
    bool initialDanmakuEnabled = true,
    int initialEpisode = 0,
  }) : _summary = resource,
       _parseSubtitle = parseSubtitle ?? SubtitleParser.parseAsync,
       _parseLrc = parseLrc ?? parseLrcAsync,
       _danmakuEnabledNotifier = ValueNotifier<bool>(initialDanmakuEnabled),
       episode = initialEpisode < 0 ? 0 : initialEpisode,
       _pendingInitialEpisode = initialEpisode > 0 ? initialEpisode : null,
       super(session);

  final ResourceRepository repository;
  final ProfileRepository profiles;
  final LiteratureRepository? literature;
  final AppSettings? settings;
  final UserCenterRepository? userCenter;
  final VideoEpisodeRoomGateway? videoRoomGateway;
  final SubtitleCueParser _parseSubtitle;
  final LrcParser _parseLrc;

  LiteratureChapter? inlineChapter;
  LiteratureReadingProgress? readingProgress;
  bool chapterLoading = false;
  String? chapterError;
  Future<void>? _chapterPending;

  final Resource _summary;
  Resource resource;
  int _contentVersion = 0;
  int get contentVersion => _contentVersion;
  bool loading = true, saving = false, changed = false;
  String? error, actionError;
  int episode;
  int? _pendingInitialEpisode;

  UserProfile? author;
  bool following = false, followBusy = false;

  bool relatedLoading = false;
  String? relatedError;
  List<Resource> related = const [];

  String? lyricsText;
  bool lyricsLoading = false;
  List<LrcLine> lrcLines = const [];
  int _lyricsRevision = 0;

  List<SubtitleCue> subtitleCues = const [];
  int? activeSubtitleTrackId;
  Duration subtitleOffset = Duration.zero;
  bool subtitleLoading = false;
  String? subtitleNotice;
  int _subtitleRevision = 0;
  bool _subtitleExplicitlyOff = false;
  String? _preferredSubtitleLanguageTag;

  Map<int, RevealedGameLink> revealedLinks = const {};
  Set<int> revealingLinkIds = const {};

  final ValueNotifier<List<VideoDanmakuItem>> _danmakuItemsNotifier =
      ValueNotifier<List<VideoDanmakuItem>>(const []);
  final ValueNotifier<bool> _danmakuEnabledNotifier;
  final ValueNotifier<int> _watchingCountNotifier = ValueNotifier<int>(0);

  ValueListenable<List<VideoDanmakuItem>> get danmakuItemsListenable =>
      _danmakuItemsNotifier;
  ValueListenable<bool> get danmakuEnabledListenable => _danmakuEnabledNotifier;
  ValueListenable<int> get watchingCountListenable => _watchingCountNotifier;

  List<VideoDanmakuItem> get danmakuItems => _danmakuItemsNotifier.value;
  bool get danmakuEnabled => _danmakuEnabledNotifier.value;
  int get watchingCount => _watchingCountNotifier.value;

  int _danmakuRevision = 0;
  VideoEpisodeRoomSession? _roomSession;
  StreamSubscription<VideoDanmakuItem>? _danmakuSub;
  StreamSubscription<int>? _watchingSub;

  bool get isOwnAuthor => resource.authorId == session.profile?.id;
  int get followers =>
      (author?.followers ?? 0) +
      (following == (author?.isFollowing ?? false)
          ? 0
          : following
          ? 1
          : -1);
  bool reactionsPending = false, reactionsFailed = false;
  ({int revision, bool liked, bool collected})? _resolvedReaction;
  bool get canReact =>
      !disposed && !saving && !loading && error == null && reactionsReady;
  bool get reactionsReady => !reactionsPending && !reactionsFailed;

  Future<void> refreshReactions() async {
    final source = repository;
    if (disposed ||
        saving ||
        !isLoggedIn ||
        reactionsPending ||
        source is! ResourceReactionRepository) {
      return;
    }
    final token = revision;
    _resolvedReaction = null;
    reactionsPending = true;
    reactionsFailed = false;
    notifyListeners();
    try {
      final state = await (source as ResourceReactionRepository).reactionStatus(
        resource.id,
      );
      if (!disposed && token == revision) {
        _resolvedReaction = (
          revision: token,
          liked: state.liked,
          collected: state.collected,
        );
        resource = resource.copyWith(
          like: LikeState(state.liked, resource.likes),
          isFavorited: state.collected,
        );
      }
    } catch (_) {
      if (!disposed && token == revision) reactionsFailed = true;
    } finally {
      if (!disposed && token == revision) {
        reactionsPending = false;
        notifyListeners();
      }
    }
  }

  bool get favorited => resource.isFavorited;

  static bool _hasLyricContent(MusicLyrics item) =>
      (item.contentText?.trim().isNotEmpty ?? false) ||
      item.source.trim().isNotEmpty;

  MusicLyrics? get activeLyrics {
    if (episode >= 0 && episode < resource.episodes.length) {
      final list = resource.episodes[episode].lyrics;
      final preferred = list.where((l) => l.isDefault && _hasLyricContent(l));
      if (preferred.isNotEmpty) return preferred.first;
      final any = list.where(_hasLyricContent);
      if (any.isNotEmpty) return any.first;
    }
    return null;
  }

  List<VideoSubtitleTrack> get activeSubtitleTracks {
    if (resource.kind != ResourceKind.video ||
        episode < 0 ||
        episode >= resource.episodes.length) {
      return const [];
    }
    return resource.episodes[episode].subtitles;
  }

  Future<void> load({bool discardCurrent = false}) async {
    if (disposed) return;
    if (discardCurrent) {
      resource = Resource(
        id: _summary.id,
        title: _summary.title,
        cover: _summary.cover,
        author: _summary.author,
        authorId: _summary.authorId,
        avatar: _summary.avatar,
        kind: _summary.kind,
        publicUrl: _summary.publicUrl,
        views: _summary.views,
      );
      _contentVersion++;
      episode = 0;
      _pendingInitialEpisode = null;
      saving = false;
      author = null;
      following = false;
      followBusy = false;
      related = const [];
      relatedLoading = false;
      relatedError = null;
      _lyricsRevision++;
      lyricsText = null;
      lyricsLoading = false;
      lrcLines = const [];
      _subtitleRevision++;
      subtitleCues = const [];
      activeSubtitleTrackId = null;
      subtitleLoading = false;
      subtitleNotice = null;
      revealedLinks = const {};
      revealingLinkIds = const {};
      _disposeEpisodeRoom();
      _danmakuItemsNotifier.value = const [];
      _watchingCountNotifier.value = 0;
    }
    final request = ++revision;
    _resolvedReaction = null;
    reactionsFailed = reactionsPending = false;
    saving = false;
    inlineChapter = null;
    readingProgress = null;
    chapterLoading = false;
    chapterError = null;
    _chapterPending = null;
    relatedLoading = false;
    loading = true;
    error = null;
    actionError = null;
    notifyListeners();
    try {
      final initialAuthorId = resource.authorId;
      final detailFuture = repository.detail(resource.id);
      unawaited(refreshReactions());
      unawaited(loadRelated());
      if (initialAuthorId > 0) {
        unawaited(_loadAuthor(request, authorId: initialAuthorId));
      }
      final result = await detailFuture;
      if (disposed || request != revision) return;
      final resolved = _resolvedReaction;
      resource = resolved != null && resolved.revision == request
          ? result.copyWith(
              like: LikeState(resolved.liked, result.likes),
              isFavorited: resolved.collected,
            )
          : result;
      _contentVersion++;
      if (resource.literature != null) {
        if (resource.literature!.chapters.length == 1) {
          unawaited(loadInlineChapter());
        }
        unawaited(loadReadingProgress());
      }
      final requestedEpisode = _pendingInitialEpisode;
      _pendingInitialEpisode = null;
      episode =
          requestedEpisode != null &&
              requestedEpisode >= 0 &&
              requestedEpisode < resource.episodes.length
          ? requestedEpisode
          : 0;
      if (resource.kind == ResourceKind.music) {
        unawaited(loadLyrics());
      } else if (resource.kind == ResourceKind.video) {
        unawaited(loadEpisodeDanmaku());
        unawaited(loadEpisodeSubtitles());
      }
      if (isLoggedIn && userCenter != null && resource.id > 0) {
        unawaited(_recordHistorySafe(resource.id));
      }
      if (result.authorId != initialAuthorId) {
        author = null;
        following = false;
        if (result.authorId > 0) {
          unawaited(_loadAuthor(request, authorId: result.authorId));
        }
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '加载资源详情失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _recordHistorySafe(int articleId) async {
    try {
      await userCenter?.recordHistory(articleId);
    } catch (_) {
      /* View history telemetry must never interrupt content presentation. */
    }
  }

  Future<void> loadLyrics() async {
    if (disposed) return;
    final current = activeLyrics;
    final token = ++_lyricsRevision;
    if (current == null || !_hasLyricContent(current)) {
      lyricsText = null;
      lyricsLoading = false;
      lrcLines = const [];
      notifyListeners();
      return;
    }
    final inlineText = current.contentText;
    final hasInline = inlineText != null && inlineText.trim().isNotEmpty;
    if (!hasInline && current.source.trim().isEmpty) {
      lyricsText = null;
      lyricsLoading = false;
      lrcLines = const [];
      notifyListeners();
      return;
    }
    lyricsLoading = true;
    lyricsText = null;
    lrcLines = const [];
    notifyListeners();
    try {
      final raw = hasInline
          ? inlineText
          : await repository.fetchLyricsText(current.source);
      if (disposed || token != _lyricsRevision) return;
      await _applyLyrics(raw, token, offsetMs: current.offsetMs);
    } catch (_) {
      if (!disposed && token == _lyricsRevision) {
        lyricsText = null;
        lrcLines = const [];
      }
    } finally {
      if (!disposed && token == _lyricsRevision) {
        lyricsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _applyLyrics(String raw, int token, {int offsetMs = 0}) async {
    final normalized = raw
        .replaceFirst(_bomPattern, '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (normalized.isEmpty) {
      lyricsText = null;
      lrcLines = const [];
      return;
    }
    final parsed = await _parseLrc(normalized, offsetMs: offsetMs);
    if (disposed || token != _lyricsRevision) return;
    lyricsText = normalized;
    lrcLines = parsed;
  }

  static const int _interludeMinDurationMs = 10000;
  static const int lrcIsolateThreshold = 4096;

  static final RegExp _bomPattern = RegExp(r'^\uFEFF');
  static final RegExp _whitespacePattern = RegExp(r'\s+');
  static final RegExp _lrcTagPattern = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );
  static final RegExp _lrcOffsetPattern = RegExp(
    r'^\s*\[offset:([+-]?\d+)\]\s*$',
    multiLine: true,
    caseSensitive: false,
  );
  static final RegExp _inlineWordTimePattern = RegExp(
    r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>',
  );
  static final RegExp _creditPrefixPattern = RegExp(
    r'^(?:作词|作曲|编曲|制作人|混音|母带|演唱|和声|词|曲|译配|翻译|Lyricist|Composer|Arranged by|Produced by)\s*[:：]',
    caseSensitive: false,
  );
  static final RegExp _interludeSymbolPattern = RegExp(r'^[-—~～·•.…\s]+$');

  static _RawLrcEntry? _parseJsonCreditLine(
    String rawLine,
    int order,
    int totalOffsetMs,
  ) {
    final trimmed = rawLine.trim();
    if (!trimmed.startsWith('{') || !trimmed.endsWith('}')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return null;
      final t = decoded['t'];
      final c = decoded['c'];
      if (t is! num || !t.isFinite || t < 0 || c is! List) return null;
      final buffer = StringBuffer();
      for (final part in c) {
        if (part is Map && part['tx'] is String) {
          buffer.write(part['tx'] as String);
        }
      }
      final creditText = buffer
          .toString()
          .replaceAll(_whitespacePattern, ' ')
          .trim();
      if (creditText.isEmpty) return null;
      return _RawLrcEntry(
        timeMs: math.max(0, t.round() + totalOffsetMs),
        order: order,
        text: creditText,
        isCredit: true,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<List<LrcLine>> parseLrcAsync(
    String raw, {
    int offsetMs = 0,
  }) async {
    if (raw.length < lrcIsolateThreshold) {
      return parseLrc(raw, offsetMs: offsetMs);
    }
    if (offsetMs == 0) {
      return compute(parseLrc, raw);
    }
    return compute(_parseLrcWithOffset, (raw, offsetMs));
  }

  static List<LrcLine> _parseLrcWithOffset((String, int) args) =>
      parseLrc(args.$1, offsetMs: args.$2);

  static List<LrcLine> parseLrc(String text, {int offsetMs = 0}) {
    final normalized = text
        .replaceFirst(_bomPattern, '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final offsetMatch = _lrcOffsetPattern.firstMatch(normalized);
    final headerOffset = offsetMatch != null
        ? (int.tryParse(offsetMatch.group(1) ?? '') ?? 0)
        : 0;
    final totalOffsetMs = offsetMs + headerOffset;

    final rawEntries = <_RawLrcEntry>[];
    final lines = normalized.split('\n');
    for (var order = 0; order < lines.length; order++) {
      final rawLine = lines[order];
      final jsonCredit = _parseJsonCreditLine(rawLine, order, totalOffsetMs);
      if (jsonCredit != null) {
        rawEntries.add(jsonCredit);
        continue;
      }
      final matches = _lrcTagPattern.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final rawContent = rawLine
          .replaceAll(_lrcTagPattern, '')
          .replaceAll(_inlineWordTimePattern, '')
          .trim();
      final explicitInterlude =
          rawContent.isNotEmpty && _interludeSymbolPattern.hasMatch(rawContent);
      final content = explicitInterlude ? '' : rawContent;
      final credit =
          content.isNotEmpty && _creditPrefixPattern.hasMatch(content);
      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '');
        final seconds = int.tryParse(match.group(2) ?? '');
        if (minutes == null || seconds == null || seconds >= 60) continue;
        final fracRaw = match.group(3);
        final millis = fracRaw == null || fracRaw.isEmpty
            ? 0
            : fracRaw.length == 1
            ? (int.tryParse(fracRaw) ?? 0) * 100
            : fracRaw.length == 2
            ? (int.tryParse(fracRaw) ?? 0) * 10
            : (int.tryParse(fracRaw.padRight(3, '0').substring(0, 3)) ?? 0);
        final rawMs = (minutes * 60 + seconds) * 1000 + millis;
        rawEntries.add(
          _RawLrcEntry(
            timeMs: math.max(0, rawMs + totalOffsetMs),
            order: order,
            text: content,
            isCredit: credit,
            explicitInterlude: explicitInterlude,
          ),
        );
      }
    }
    if (rawEntries.isEmpty) return const [];

    rawEntries.sort((a, b) {
      final cmp = a.timeMs.compareTo(b.timeMs);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });

    final hasVocal = rawEntries.any((e) => e.text.isNotEmpty);
    if (!hasVocal) return const [];

    // Precompute the next vocal timestamp for each index in a single O(N) reverse pass.
    final nextVocalMsByIndex = List<int?>.filled(rawEntries.length, null);
    int? upcomingVocalMs;
    for (var i = rawEntries.length - 1; i >= 0; i--) {
      nextVocalMsByIndex[i] = upcomingVocalMs;
      if (rawEntries[i].text.isNotEmpty) {
        upcomingVocalMs = rawEntries[i].timeMs;
      }
    }

    // Strip short phrase-ending blank timestamps, keeping only >=10s instrumental gaps.
    final cleaned = <LrcLine>[];
    for (var i = 0; i < rawEntries.length; i++) {
      final current = rawEntries[i];
      if (current.text.isNotEmpty) {
        final time = Duration(milliseconds: current.timeMs);
        // Merge bilingual/translation lines sharing the exact same timestamp.
        if (cleaned.isNotEmpty &&
            !cleaned.last.isInterlude &&
            cleaned.last.time == time) {
          final prev = cleaned.removeLast();
          if (prev.text == current.text) {
            cleaned.add(prev);
          } else {
            cleaned.add(
              LrcLine(
                time,
                '${prev.text}\n${current.text}',
                isCredit: prev.isCredit && current.isCredit,
              ),
            );
          }
        } else {
          cleaned.add(LrcLine(time, current.text, isCredit: current.isCredit));
        }
        continue;
      }

      if (cleaned.isEmpty || cleaned.last.isInterlude) continue;
      if (current.explicitInterlude) {
        cleaned.add(
          LrcLine(
            Duration(milliseconds: current.timeMs),
            '• • •',
            isInterlude: true,
          ),
        );
        continue;
      }
      final nextVocalMs = nextVocalMsByIndex[i];
      if (nextVocalMs != null &&
          nextVocalMs - current.timeMs >= _interludeMinDurationMs) {
        cleaned.add(
          LrcLine(
            Duration(milliseconds: current.timeMs),
            '• • •',
            isInterlude: true,
          ),
        );
      }
    }
    return List.unmodifiable(cleaned);
  }

  Future<RevealedGameLink?> revealGameLink(int linkId) async {
    if (disposed || linkId <= 0) return null;
    final cached = revealedLinks[linkId];
    if (cached != null) return cached;
    if (!isLoggedIn) {
      actionError = '请先登录以获取下载链接';
      notifyListeners();
      return null;
    }
    if (revealingLinkIds.contains(linkId)) return null;
    final request = revision;
    revealingLinkIds = {...revealingLinkIds, linkId};
    actionError = null;
    notifyListeners();
    try {
      final link = await repository.revealGameLink(linkId);
      if (disposed || request != revision) return null;
      revealedLinks = {...revealedLinks, linkId: link};
      return link;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '获取链接失败，请稍后重试');
      }
      return null;
    } finally {
      if (!disposed && request == revision) {
        revealingLinkIds = {...revealingLinkIds}..remove(linkId);
        notifyListeners();
      }
    }
  }

  Future<void> loadReadingProgress({bool remote = true}) async {
    final chapters = resource.literature?.chapters;
    if (disposed || chapters == null || chapters.isEmpty || resource.id <= 0) {
      if (readingProgress != null) {
        readingProgress = null;
        if (!disposed) notifyListeners();
      }
      return;
    }
    final request = revision;
    final generation = session.generation;
    bool hasChapter(int id) => chapters.any((item) => item.id == id);

    final localRaw = settings?.readingProgressFor(resource.id);
    final local = localRaw != null && hasChapter(localRaw.chapterId)
        ? localRaw
        : null;
    if (localRaw != null && local == null) {
      settings?.clearReadingProgress(resource.id);
    }
    if (local != readingProgress) {
      readingProgress = local;
      notifyListeners();
    }

    if (!remote || !isLoggedIn || literature == null) return;
    LiteratureReadingProgress? fetched;
    try {
      fetched = await literature!.fetchReadingProgress(resource.id);
    } catch (_) {
      return;
    }
    if (disposed || request != revision || session.generation != generation) {
      return;
    }
    final validRemote = fetched != null && hasChapter(fetched.chapterId)
        ? fetched
        : null;
    final merged = LiteratureReadingProgress.mergeLatest(
      local: local,
      remote: validRemote,
    );
    if (merged != null) {
      if (validRemote != null &&
          merged == validRemote &&
          (local == null || validRemote.updatedAt.isAfter(local.updatedAt))) {
        settings?.saveReadingProgress(validRemote);
      } else if (local != null &&
          merged == local &&
          (validRemote == null ||
              local.updatedAt.isAfter(validRemote.updatedAt))) {
        unawaited(_pushLocalProgressSafe(local, generation));
      }
    }
    if (merged != readingProgress) {
      readingProgress = merged;
      notifyListeners();
    }
  }

  Future<void> _pushLocalProgressSafe(
    LiteratureReadingProgress progress,
    int generation,
  ) async {
    try {
      final saved = await literature?.saveReadingProgress(progress);
      if (saved != null && session.generation == generation) {
        settings?.saveReadingProgress(saved);
      }
    } catch (_) {
      // Background sync failure must never interrupt reading.
    }
  }

  Future<void> loadInlineChapter() {
    if (disposed || resource.literature?.chapters.length != 1) {
      return Future.value();
    }
    if (_chapterPending != null) return _chapterPending!;
    final request = revision,
        chapterId = resource.literature!.chapters.single.id;
    chapterLoading = true;
    inlineChapter = null;
    chapterError = null;
    notifyListeners();
    late final Future<void> pending;
    pending = _readInline(request, chapterId).whenComplete(() {
      if (identical(_chapterPending, pending)) _chapterPending = null;
    });
    return _chapterPending = pending;
  }

  Future<void> _readInline(int request, int id) async {
    try {
      final source = literature;
      if (source == null) throw const ApiException('章节阅读暂不可用，请返回后重试');
      final value = await source.readChapter(resource.id, id);
      if (disposed || request != revision) return;
      if (value.articleId != resource.id || value.id != id) {
        throw const ApiException('章节正文响应无效');
      }
      inlineChapter = value;
    } catch (exception) {
      if (!disposed && request == revision) {
        chapterError = formatUserError(exception, fallback: '加载章节失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        chapterLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _loadAuthor(int request, {required int authorId}) async {
    if (authorId <= 0) return;
    try {
      final value = await profiles.get(authorId);
      if (disposed || request != revision || resource.authorId != authorId) {
        return;
      }
      author = value;
      following = value.isFollowing;
      notifyListeners();
    } catch (_) {
      /* Author statistics must not block the resource itself. */
    }
  }

  Future<void> loadRelated() async {
    if (disposed || relatedLoading || resource.id <= 0) return;
    final request = revision;
    relatedLoading = true;
    relatedError = null;
    notifyListeners();
    try {
      final items = await repository.related(resource);
      if (disposed || request != revision) return;
      final seen = <int>{resource.id};
      related = List.unmodifiable(
        items.where((item) => seen.add(item.id)).take(6),
      );
    } catch (_) {
      if (!disposed && request == revision) relatedError = '暂时无法加载相关推荐';
    } finally {
      if (!disposed && request == revision) {
        relatedLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> toggleFollow() async {
    if (disposed ||
        followBusy ||
        !isLoggedIn ||
        isOwnAuthor ||
        resource.authorId <= 0) {
      return false;
    }
    final request = revision;
    followBusy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await profiles.setFollowing(resource.authorId, !following);
      if (disposed || request != revision) return false;
      following = result;
      return true;
    } catch (_) {
      if (!disposed && request == revision) actionError = '关注状态更新失败，请重试';
      return false;
    } finally {
      if (!disposed && request == revision) {
        followBusy = false;
        notifyListeners();
      }
    }
  }

  void selectEpisode(int index) {
    if (index < 0 || index >= resource.episodes.length || disposed) return;
    episode = index;
    if (resource.kind == ResourceKind.music) {
      unawaited(loadLyrics());
    } else if (resource.kind == ResourceKind.video) {
      unawaited(loadEpisodeDanmaku());
      unawaited(loadEpisodeSubtitles());
    }
    notifyListeners();
  }

  Future<void> loadEpisodeSubtitles() async {
    if (disposed) return;
    final token = ++_subtitleRevision;
    final tracks = activeSubtitleTracks;
    subtitleCues = const [];
    subtitleNotice = null;
    subtitleLoading = false;
    if (tracks.isEmpty || _subtitleExplicitlyOff) {
      activeSubtitleTrackId = null;
      notifyListeners();
      return;
    }
    VideoSubtitleTrack? chosen;
    final preferredLang = _preferredSubtitleLanguageTag;
    if (preferredLang != null && preferredLang.isNotEmpty) {
      for (final track in tracks) {
        if (track.languageTag.trim().toLowerCase() == preferredLang) {
          chosen = track;
          break;
        }
      }
    }
    chosen ??= tracks.firstWhere(
      (track) => track.isDefault,
      orElse: () => tracks.first,
    );
    activeSubtitleTrackId = chosen.id;
    await _fetchAndParseSubtitle(chosen, token);
  }

  Future<void> selectSubtitleTrack(int? trackId) async {
    if (disposed) return;
    final token = ++_subtitleRevision;
    subtitleNotice = null;
    if (trackId == null) {
      _subtitleExplicitlyOff = true;
      activeSubtitleTrackId = null;
      subtitleCues = const [];
      subtitleLoading = false;
      notifyListeners();
      return;
    }
    VideoSubtitleTrack? chosen;
    for (final track in activeSubtitleTracks) {
      if (track.id == trackId) {
        chosen = track;
        break;
      }
    }
    if (chosen == null) return;
    _subtitleExplicitlyOff = false;
    activeSubtitleTrackId = chosen.id;
    final lang = chosen.languageTag.trim().toLowerCase();
    if (lang.isNotEmpty) {
      _preferredSubtitleLanguageTag = lang;
    }
    await _fetchAndParseSubtitle(chosen, token);
  }

  void setSubtitleOffset(Duration offset) {
    if (disposed) return;
    final clampedMs = offset.inMilliseconds.clamp(-30000, 30000);
    final next = Duration(milliseconds: clampedMs);
    if (subtitleOffset == next) return;
    subtitleOffset = next;
    notifyListeners();
  }

  Future<void> _fetchAndParseSubtitle(
    VideoSubtitleTrack track,
    int token,
  ) async {
    if (track.source.trim().isEmpty) {
      subtitleCues = const [];
      subtitleLoading = false;
      subtitleNotice = '字幕源不可用';
      notifyListeners();
      return;
    }
    subtitleLoading = true;
    subtitleCues = const [];
    subtitleNotice = null;
    notifyListeners();
    try {
      final raw = await repository.fetchSubtitleText(track.source);
      if (disposed || token != _subtitleRevision) return;
      final parsed = await _parseSubtitle(raw, format: track.format);
      if (disposed || token != _subtitleRevision) return;
      subtitleCues = parsed;
      if (parsed.isEmpty) {
        subtitleNotice = '字幕内容为空或格式不受支持';
      }
    } catch (exception) {
      if (disposed || token != _subtitleRevision) return;
      subtitleCues = const [];
      subtitleNotice = formatUserError(exception, fallback: '字幕加载失败');
    } finally {
      if (!disposed && token == _subtitleRevision) {
        subtitleLoading = false;
        notifyListeners();
      }
    }
  }

  void toggleDanmakuEnabled() {
    if (disposed) return;
    _danmakuEnabledNotifier.value = !_danmakuEnabledNotifier.value;
  }

  int _windowVersion = 0;
  int? _episodeId;
  int _window = -1;
  int? _pendingWindow;
  int? _requestedWindow;
  final _live = <VideoDanmakuItem>[];
  final _liveIds = <String>{};
  final _visibleIds = <String>{};
  final _incoming = <VideoDanmakuItem>[];
  Timer? _flushTimer;

  void _disposeEpisodeRoom() {
    _danmakuRevision++;
    _windowVersion++;
    _window = -1;
    _pendingWindow = _requestedWindow = _episodeId = null;
    _live.clear();
    _liveIds.clear();
    _visibleIds.clear();
    _incoming.clear();
    _flushTimer?.cancel();
    _flushTimer = null;
    unawaited(_danmakuSub?.cancel());
    unawaited(_watchingSub?.cancel());
    _danmakuSub = null;
    _watchingSub = null;
    _roomSession?.dispose();
    _roomSession = null;
  }

  Future<void> loadEpisodeDanmaku() async {
    _disposeEpisodeRoom();
    if (disposed ||
        resource.kind != ResourceKind.video ||
        episode < 0 ||
        episode >= resource.episodes.length) {
      if (!disposed) {
        _danmakuItemsNotifier.value = const [];
        _watchingCountNotifier.value = 0;
      }
      return;
    }
    final episodeId = resource.episodes[episode].id;
    final token = _danmakuRevision;
    _danmakuItemsNotifier.value = const [];
    _watchingCountNotifier.value = 0;
    if (episodeId <= 0) return;
    _episodeId = episodeId;

    final gateway = videoRoomGateway;
    if (gateway != null) {
      final room = gateway.connectEpisodeRoom(episodeId);
      _roomSession = room;
      _danmakuSub = room.danmakuStream.listen((incoming) {
        if (disposed || token != _danmakuRevision) return;
        final id = incoming.messageId;
        if (id != null && id.isNotEmpty && !_liveIds.add(id)) return;
        _live.add(incoming);
        if (_live.length > 500) _liveIds.remove(_live.removeAt(0).messageId);
        if (id != null && id.isNotEmpty && _visibleIds.contains(id)) return;
        _incoming.add(incoming);
        if (_incoming.length > 500) _incoming.removeAt(0);
        _flushTimer ??= Timer(Duration.zero, _flushIncoming);
      });
      _watchingSub = room.watchingStream.listen((count) {
        if (disposed || token != _danmakuRevision) return;
        _watchingCountNotifier.value = count;
      });
    }

    await Future.wait([_loadWindow(0), _loadWatching(episodeId, token)]);
  }

  Future<void> _loadWatching(int episodeId, int token) async {
    try {
      final count = await repository.fetchEpisodeWatching(episodeId);
      if (disposed || token != _danmakuRevision || watchingCount != 0) return;
      _watchingCountNotifier.value = count;
    } catch (_) {
      /* Playback is independent of presence. */
    }
  }

  // Overlap the previous block so moving captions survive a seek or boundary.
  // Coalesce rapid seeks to a single trailing fetch.
  void updateDanmakuPosition(Duration position) {
    if (disposed || _episodeId == null || !danmakuEnabled) return;
    final block = math.max(0, position.inSeconds) ~/ 120;
    if (_pendingWindow != null) {
      _requestedWindow = block;
    } else if (_window != block) {
      unawaited(_loadWindow(block));
    }
  }

  Future<void> _loadWindow(int block) async {
    final id = _episodeId;
    if (id == null || disposed) return;
    final version = ++_windowVersion;
    _pendingWindow = block;
    _requestedWindow = null;
    final start = block * 120000;
    try {
      final rows = await repository.fetchEpisodeDanmaku(
        id,
        fromMs: math.max(0, start - 12000),
        toMs: start + 150000,
      );
      if (disposed ||
          version != _windowVersion ||
          (_requestedWindow ?? block) != block) {
        return;
      }
      // The live buffer includes messages queued during the history fetch.
      _flushTimer?.cancel();
      _flushTimer = null;
      _incoming.clear();
      _visibleIds.clear();
      final merged = <VideoDanmakuItem>[];
      for (final row in rows.followedBy(_live)) {
        final key = row.messageId;
        if (key == null || key.isEmpty || _visibleIds.add(key)) merged.add(row);
      }
      merged.sort((a, b) => a.timeSeconds.compareTo(b.timeSeconds));
      _danmakuItemsNotifier.value = List.unmodifiable(merged);
    } catch (_) {
      // Retry on a new window or manual reload, never once per position tick.
    } finally {
      if (!disposed && version == _windowVersion) {
        _pendingWindow = null;
        final next = _requestedWindow;
        if (next != null && next != block) {
          if (next != _window) unawaited(_loadWindow(next));
        } else {
          _window = block;
        }
      }
    }
  }

  // One immutable snapshot per burst. Binary insertion for the common single
  // delivery case, linear merge for a sorted batch.
  void _flushIncoming() {
    _flushTimer = null;
    if (disposed || _incoming.isEmpty) return;
    final batch = <VideoDanmakuItem>[];
    for (final item in _incoming) {
      final key = item.messageId;
      if (key == null || key.isEmpty || _visibleIds.add(key)) batch.add(item);
    }
    _incoming.clear();
    if (batch.isEmpty) return;
    final current = _danmakuItemsNotifier.value;
    final result = <VideoDanmakuItem>[];
    if (batch.length == 1) {
      final row = batch.single;
      var lo = 0, hi = current.length;
      while (lo < hi) {
        final mid = (lo + hi) >>> 1;
        if (current[mid].timeSeconds <= row.timeSeconds) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      result
        ..addAll(current.take(lo))
        ..add(row)
        ..addAll(current.skip(lo));
    } else {
      batch.sort((a, b) => a.timeSeconds.compareTo(b.timeSeconds));
      var i = 0;
      for (final old in current) {
        while (i < batch.length && batch[i].timeSeconds < old.timeSeconds) {
          result.add(batch[i++]);
        }
        result.add(old);
      }
      result.addAll(batch.skip(i));
    }
    final excess = result.length - 2500;
    if (excess > 0) {
      for (final removed in result.take(excess)) {
        _visibleIds.remove(removed.messageId);
      }
      result.removeRange(0, excess);
    }
    _danmakuItemsNotifier.value = List.unmodifiable(result);
  }

  Future<bool> sendDanmaku(VideoDanmakuItem item) async {
    if (disposed) return false;
    actionError = null;
    final token = _danmakuRevision;
    if (!isLoggedIn) {
      actionError = '请先登录以发送弹幕';
      notifyListeners();
      return false;
    }
    final room = _roomSession;
    if (room == null) {
      if (videoRoomGateway != null) {
        actionError = '弹幕房间暂不可用，请重新加载';
        notifyListeners();
        return false;
      }
      _flushTimer?.cancel();
      _incoming.add(item);
      _flushIncoming();
      return true;
    }
    try {
      await room.sendDanmaku(item);
      return !disposed && token == _danmakuRevision;
    } catch (exception) {
      if (!disposed && token == _danmakuRevision) {
        actionError = formatUserError(exception, fallback: '发送弹幕失败，请稍后重试');
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> reportResource(String reason, String detail) =>
      profiles.reportTarget(
        ReportTargetKind.article,
        resource.id,
        reason: reason,
        description: detail,
      );

  void applyCollectionMembership(ArticleCollectionMembership membership) {
    if (disposed) return;
    final nextCollected =
        membership.collected || membership.collectionIds.isNotEmpty;
    final delta = nextCollected == resource.isFavorited
        ? 0
        : (nextCollected ? 1 : -1);
    resource = resource.copyWith(
      isFavorited: nextCollected,
      favorites: math.max(0, resource.favorites + delta),
    );
    changed = true;
    notifyListeners();
  }

  Future<bool> toggleFavorite() => _react(
    () async => resource.copyWith(
      isFavorited: await repository.setFavorite(
        resource.id,
        !resource.isFavorited,
      ),
    ),
  );

  Future<bool> toggleLike() => _react(
    () async => resource.copyWith(
      like: await repository.setLike(resource.id, !resource.isLiked),
    ),
  );

  Future<bool> _react(Future<Resource> Function() action) async {
    if (!canReact) return false;
    if (!isLoggedIn) {
      actionError = '请先登录';
      notifyListeners();
      return false;
    }
    final request = revision;
    saving = true;
    actionError = null;
    notifyListeners();
    try {
      final updated = await action();
      if (disposed || request != revision) return false;
      resource = updated;
      changed = true;
      return true;
    } catch (exception) {
      if (!disposed && request == revision) {
        actionError = formatUserError(exception, fallback: '操作失败，请稍后重试');
        if (repository is ResourceReactionRepository) reactionsFailed = true;
      }
      return false;
    } finally {
      if (!disposed && request == revision) {
        saving = false;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    load(discardCurrent: true);
  }

  @override
  void dispose() {
    _lyricsRevision++;
    _subtitleRevision++;
    _disposeEpisodeRoom();
    inlineChapter = null;
    _chapterPending = null;
    _danmakuItemsNotifier.dispose();
    _danmakuEnabledNotifier.dispose();
    _watchingCountNotifier.dispose();
    super.dispose();
  }
}

class _RawLrcEntry {
  const _RawLrcEntry({
    required this.timeMs,
    required this.order,
    required this.text,
    this.isCredit = false,
    this.explicitInterlude = false,
  });

  final int timeMs;
  final int order;
  final String text;
  final bool isCredit;
  final bool explicitInterlude;
}
