import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/app_settings.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/clipboard_utils.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/app_system_ui.dart';
import '../../design_system/components/content_report_dialog.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/danmaku_settings.dart';
import '../../domain/models/download_request.dart';
import '../../domain/models/literature.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_profile.dart';
import '../../platform/playback/media_session_service.dart';
import '../../platform/playback/playback_adapter.dart';
import '../../platform/sharing/share_service.dart';
import '../comments/comment_editor.dart';
import '../comments/comments_panel.dart';
import '../comments/comments_view_model.dart';
import '../literature/literature_chapter_tile.dart';
import '../playback/background_music.dart';
import '../playback/danmaku_control_pill.dart';
import '../playback/danmaku_list_sheet.dart';
import '../playback/danmaku_overlay.dart';
import '../playback/danmaku_settings_sheet.dart';
import '../playback/episode_picker.dart';
import '../playback/music_shuffle_queue.dart';
import '../playback/player_panel.dart';
import 'collection_picker_sheet.dart';
import 'game_info_section.dart';
import 'game_showcase_strip.dart';
import 'game_trailer_player_screen.dart';
import 'music_player_panel.dart';
import 'related_resource_list.dart';
import 'resource_actions.dart';
import 'resource_author_bar.dart';
import 'resource_body.dart';
import 'resource_detail_view_model.dart';
import 'resource_download_sheet.dart';
import 'resource_gallery_pager.dart';
import 'resource_share_sheet.dart';

class ResourceDetailScreen extends StatefulWidget {
  const ResourceDetailScreen({
    super.key,
    required this.model,
    required this.sharing,
    required this.comments,
    required this.images,
    required this.player,
    required this.onAuthor,
    required this.onComments,
    required this.onLogin,
    required this.onGallery,
    required this.onDownload,
    required this.onOpenResource,
    this.onOpenChapter,
    this.onOpenTag,
    this.initialCommentId,
    this.onOpenCommentThread,
    this.backgroundMusic,
    this.settings,
    this.mediaSession = const NoopMediaSessionService(),
    this.demo = false,
    this.reattachedSource,
    this.reattachedShuffleOrder,
    this.reattachedShuffleCursor,
    this.shuffleRandom,
  });

  final ResourceDetailViewModel model;
  final ShareService sharing;
  final MediaSessionService mediaSession;
  final BackgroundMusic? backgroundMusic;
  final AppSettings? settings;
  final CommentsViewModel comments;
  final MediaImageCache images;
  final PlaybackAdapter player;
  final ValueChanged<int> onAuthor, onComments;
  final VoidCallback onLogin;
  final void Function(List<String> images, int index) onGallery;
  final ValueChanged<DownloadRequest> onDownload;
  final ValueChanged<Resource> onOpenResource;
  final void Function(int chapterId, {bool resume})? onOpenChapter;
  final ValueChanged<String>? onOpenTag;
  final int? initialCommentId;
  final void Function(int postId, int commentId)? onOpenCommentThread;
  final bool demo;
  final String? reattachedSource;
  final List<int>? reattachedShuffleOrder;
  final int? reattachedShuffleCursor;
  final math.Random? shuffleRandom;

  @override
  State<ResourceDetailScreen> createState() => _ResourceDetailScreenState();
}

class _ResourceDetailScreenState extends State<ResourceDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final AppSettings _localSettings = AppSettings();
  late final MusicShuffleQueue _shuffleQueue = MusicShuffleQueue(
    random: widget.shuffleRandom,
  );
  final _playerKey = GlobalKey();
  final Object _sessionOwner = Object();

  AppSettings get _settings => widget.settings ?? _localSettings;
  late (MusicRepeatMode, bool, bool) _lastPlaybackSettings;
  List<int>? _pendingReattachShuffleOrder;
  int? _pendingReattachShuffleCursor;
  String _shuffleQueueKey = '';
  int? _lastQueueResourceId;
  List<Episode>? _lastQueueEpisodes;
  int _lastQueueEpisodesLength = -1;
  String _lastQueueSignature = '';
  bool _expanded = false,
      _commentsVisited = false,
      _sessionAttached = false,
      _initialCommentSheetOpened = false;
  int _tabIndex = 0;
  MediaSessionMetadata? _lastSentMeta;
  bool? _lastSentPlaying, _lastSentBuffering;
  int _lastSentPosMs = -1, _lastSentDurMs = -1, _lastStatePushEpochMs = 0;
  Duration _lastPlayerDuration = Duration.zero;
  String _artworkSource = '';
  Uint8List? _artworkBytes;

  @override
  void initState() {
    super.initState();
    _pendingReattachShuffleOrder = widget.reattachedShuffleOrder;
    _pendingReattachShuffleCursor = widget.reattachedShuffleCursor;
    final initialCommentId = widget.initialCommentId;
    final hasInitialComment = initialCommentId != null && initialCommentId > 0;
    final mediaTop =
        widget.model.resource.kind == ResourceKind.video ||
        widget.model.resource.kind == ResourceKind.music;
    if (hasInitialComment && mediaTop) {
      _tabIndex = 1;
      _commentsVisited = true;
    }
    _tabs = TabController(length: 2, initialIndex: _tabIndex, vsync: this)
      ..addListener(_tabChanged);
    widget.model.addListener(_syncMediaSession);
    widget.player.addListener(_onPlayerTick);
    _lastPlaybackSettings = _playbackSettingsSlice();
    _settings.addListener(_onSettingsChanged);
    widget.comments.setArticleAuthorId(
      widget.model.resource.authorId,
      notify: false,
    );
    widget.model.load();
    _syncShuffleQueue();
    _syncMediaSession();
    if (hasInitialComment && !mediaTop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _initialCommentSheetOpened) return;
        _initialCommentSheetOpened = true;
        final handler = widget.onOpenCommentThread;
        if (handler != null) {
          handler(widget.model.resource.id, initialCommentId);
        } else {
          widget.onComments(widget.model.resource.id);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ResourceDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSettings = oldWidget.settings ?? _localSettings;
    if (!identical(oldSettings, _settings)) {
      oldSettings.removeListener(_onSettingsChanged);
      _lastPlaybackSettings = _playbackSettingsSlice();
      _settings.addListener(_onSettingsChanged);
    }
    if (oldWidget.reattachedShuffleOrder != widget.reattachedShuffleOrder ||
        oldWidget.reattachedShuffleCursor != widget.reattachedShuffleCursor) {
      _pendingReattachShuffleOrder = widget.reattachedShuffleOrder;
      _pendingReattachShuffleCursor = widget.reattachedShuffleCursor;
    }
    if (oldWidget.mediaSession != widget.mediaSession && _sessionAttached) {
      oldWidget.mediaSession.detachOwner(_sessionOwner);
      _sessionAttached = false;
      _lastSentMeta = null;
    }
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerTick);
      widget.player.addListener(_onPlayerTick);
    }
    if (oldWidget.model != widget.model) {
      oldWidget.model.removeListener(_syncMediaSession);
      widget.model.addListener(_syncMediaSession);
      _expanded = false;
      _commentsVisited = false;
      _lastSentMeta = null;
      _lastPlayerDuration = Duration.zero;
      _shuffleQueueKey = '';
      _lastQueueResourceId = null;
      _lastQueueEpisodes = null;
      _lastQueueEpisodesLength = -1;
      _lastQueueSignature = '';
      _shuffleQueue.reset();
      widget.model.load();
    }
    if (oldWidget.model != widget.model ||
        oldWidget.comments != widget.comments) {
      widget.comments.setArticleAuthorId(
        widget.model.resource.authorId,
        notify: false,
      );
    }
    _syncShuffleQueue();
    _syncMediaSession();
  }

  (MusicRepeatMode, bool, bool) _playbackSettingsSlice() => (
    _settings.musicRepeatMode,
    _settings.autoPlayNextEpisode,
    _settings.musicShuffleEnabled,
  );

  void _onSettingsChanged() {
    final next = _playbackSettingsSlice();
    if (next == _lastPlaybackSettings) return;
    _lastPlaybackSettings = next;
    _syncShuffleQueue();
    _syncMediaSession();
  }

  String _queueSignature(Resource resource) {
    final episodes = resource.episodes;
    if (_lastQueueResourceId == resource.id &&
        identical(episodes, _lastQueueEpisodes) &&
        episodes.length == _lastQueueEpisodesLength) {
      return _lastQueueSignature;
    }
    final buffer = StringBuffer('${resource.id}:${episodes.length}');
    for (final ep in episodes) {
      buffer
        ..write('|')
        ..write(ep.id)
        ..write(':')
        ..write(ep.url);
    }
    final signature = buffer.toString();
    _lastQueueResourceId = resource.id;
    _lastQueueEpisodes = episodes;
    _lastQueueEpisodesLength = episodes.length;
    _lastQueueSignature = signature;
    return signature;
  }

  void _syncShuffleQueue() {
    final model = widget.model;
    final resource = model.resource;
    if (resource.kind != ResourceKind.music) {
      _shuffleQueueKey = '';
      _shuffleQueue.reset();
      return;
    }
    final episodes = resource.episodes;
    if (episodes.isEmpty) {
      _shuffleQueueKey = '';
      _shuffleQueue.sync(
        trackCount: 0,
        activeIndex: 0,
        enabled: _settings.musicShuffleEnabled,
      );
      return;
    }

    final signature = _queueSignature(resource);
    final pendingOrder = _pendingReattachShuffleOrder;
    final pendingCursor = _pendingReattachShuffleCursor;
    if (pendingOrder != null && pendingCursor != null) {
      _pendingReattachShuffleOrder = null;
      _pendingReattachShuffleCursor = null;
      _shuffleQueueKey = signature;
      _shuffleQueue.restore(
        trackCount: episodes.length,
        enabled: _settings.musicShuffleEnabled,
        activeIndex: model.episode,
        order: pendingOrder,
        cursor: pendingCursor,
      );
      return;
    }

    if (_shuffleQueueKey.isNotEmpty && _shuffleQueueKey != signature) {
      _shuffleQueueKey = signature;
      _shuffleQueue.sync(
        trackCount: episodes.length,
        activeIndex: model.episode,
        enabled: _settings.musicShuffleEnabled,
      );
      _shuffleQueue.rebuild(
        trackCount: episodes.length,
        activeIndex: model.episode,
      );
      return;
    }

    _shuffleQueueKey = signature;
    _shuffleQueue.sync(
      trackCount: episodes.length,
      activeIndex: model.episode,
      enabled: _settings.musicShuffleEnabled,
    );
  }

  void _previousTrack() {
    final m = widget.model;
    if (m.resource.episodes.length < 2) return;
    if (m.resource.kind == ResourceKind.music) {
      _syncShuffleQueue();
      final target = _shuffleQueue.previous(m.episode);
      if (target != null) m.selectEpisode(target);
      return;
    }
    if (m.episode > 0) {
      m.selectEpisode(m.episode - 1);
    }
  }

  void _nextTrack() {
    final m = widget.model;
    if (m.resource.episodes.length < 2) return;
    if (m.resource.kind == ResourceKind.music) {
      _syncShuffleQueue();
      final target = _shuffleQueue.next(m.episode);
      if (target != null) m.selectEpisode(target);
      return;
    }
    if (m.episode + 1 < m.resource.episodes.length) {
      m.selectEpisode(m.episode + 1);
    }
  }

  void _wrapMusicTrack() {
    final m = widget.model;
    if (m.resource.episodes.length < 2) return;
    _syncShuffleQueue();
    final target = _shuffleQueue.wrapForRepeatAll(m.episode);
    if (target != null) m.selectEpisode(target);
  }

  void _ensureSessionAttached() {
    if (_sessionAttached) return;
    _sessionAttached = true;
    widget.mediaSession.attachOwner(
      _sessionOwner,
      MediaSessionCommandHandler(
        onPlay: () => unawaited(widget.player.play()),
        onPause: () => unawaited(widget.player.pause()),
        onToggle: () => unawaited(widget.player.toggle()),
        onSeek: (pos) => unawaited(widget.player.seek(pos)),
        onPrevious: _previousTrack,
        onNext: _nextTrack,
      ),
    );
  }

  Future<void> _loadSessionArtwork(String source) async {
    _artworkSource = source;
    _artworkBytes = null;
    if (source.isEmpty) return;
    try {
      Uint8List bytes;
      if (source.startsWith('asset:')) {
        final data = await rootBundle.load(source.substring(6));
        bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } else {
        bytes = await widget.images.load(source);
      }
      if (!mounted || _artworkSource != source) return;
      _artworkBytes = bytes;
      _syncMediaSession();
    } catch (_) {
      // Missing cover art must never interrupt media session control.
    }
  }

  int _effectiveDurationMs(Resource resource, Episode activeTrack) {
    final playerDurMs = widget.player.duration.inMilliseconds;
    return playerDurMs > 0
        ? playerDurMs
        : (activeTrack.durationMs ?? resource.durationMs ?? 0);
  }

  void _onPlayerTick() {
    if (!mounted) return;
    final model = widget.model;
    final resource = model.resource;
    final isVideo = resource.kind == ResourceKind.video;
    final isMusic = resource.kind == ResourceKind.music;
    if (isVideo && !model.loading && widget.player.initialized) {
      model.updateDanmakuPosition(widget.player.position);
    }
    if (model.loading ||
        (!isVideo && !isMusic) ||
        model.error != null ||
        resource.episodes.isEmpty ||
        model.episode < 0 ||
        model.episode >= resource.episodes.length) {
      if (_sessionAttached) {
        _syncMediaSession();
      }
      return;
    }
    if (!_sessionAttached || widget.player.duration != _lastPlayerDuration) {
      _syncMediaSession();
      return;
    }
    final activeTrack = resource.episodes[model.episode];
    _pushPlaybackState(_effectiveDurationMs(resource, activeTrack));
  }

  void _pushPlaybackState(int effectiveDurMs) {
    final playing = widget.player.playing;
    final buffering = widget.player.buffering;
    final posMs = widget.player.position.inMilliseconds;
    final nowEpochMs = DateTime.now().millisecondsSinceEpoch;
    final elapsedSincePush = (nowEpochMs - _lastStatePushEpochMs).clamp(
      0,
      3600000,
    );
    final expectedPosMs = _lastSentPlaying == true
        ? _lastSentPosMs + elapsedSincePush
        : _lastSentPosMs;
    final stateChanged =
        playing != _lastSentPlaying ||
        buffering != _lastSentBuffering ||
        effectiveDurMs != _lastSentDurMs ||
        _lastSentPosMs < 0 ||
        (posMs - expectedPosMs).abs() > 1500 ||
        (playing && elapsedSincePush >= 15000);
    if (stateChanged) {
      _lastSentPlaying = playing;
      _lastSentBuffering = buffering;
      _lastSentPosMs = posMs;
      _lastSentDurMs = effectiveDurMs;
      _lastStatePushEpochMs = nowEpochMs;
      unawaited(
        widget.mediaSession.updatePlaybackState(
          _sessionOwner,
          MediaSessionPlaybackState(
            playing: playing,
            buffering: buffering,
            positionMs: posMs,
            durationMs: effectiveDurMs,
          ),
        ),
      );
    }
  }

  void _syncMediaSession() {
    if (!mounted) return;
    final model = widget.model;
    final resource = model.resource;
    widget.comments.setArticleAuthorId(resource.authorId);
    final isVideo = resource.kind == ResourceKind.video;
    final isMusic = resource.kind == ResourceKind.music;
    if (isVideo && !model.loading && widget.player.initialized) {
      model.updateDanmakuPosition(widget.player.position);
    }
    if (model.loading ||
        (!isVideo && !isMusic) ||
        model.error != null ||
        resource.episodes.isEmpty ||
        model.episode < 0 ||
        model.episode >= resource.episodes.length) {
      if (_sessionAttached) {
        _sessionAttached = false;
        _lastSentMeta = null;
        _lastSentPosMs = -1;
        _lastPlayerDuration = Duration.zero;
        _artworkSource = '';
        _artworkBytes = null;
        widget.mediaSession.detachOwner(_sessionOwner);
      }
      return;
    }

    _ensureSessionAttached();
    _lastPlayerDuration = widget.player.duration;

    final cover = resource.cover.trim();
    if (cover != _artworkSource) {
      unawaited(_loadSessionArtwork(cover));
    }

    if (isMusic) {
      _syncShuffleQueue();
    }

    final activeTrack = resource.episodes[model.episode];
    final resolvedTitle = activeTrack.title.trim().isNotEmpty
        ? activeTrack.title.trim()
        : resource.title.trim();
    final resolvedArtist = activeTrack.artist.trim().isNotEmpty
        ? activeTrack.artist.trim()
        : (resource.music?.albumArtist ?? '').trim().isNotEmpty
        ? resource.music!.albumArtist.trim()
        : resource.author.trim();
    final resolvedAlbum = (resource.music?.albumTitle ?? '').trim();
    final effectiveDurMs = _effectiveDurationMs(resource, activeTrack);

    final meta = MediaSessionMetadata(
      assetId:
          '${resource.id}:${activeTrack.id > 0 ? activeTrack.id : model.episode}',
      title: resolvedTitle.isEmpty ? 'EYPA' : resolvedTitle,
      artist: resolvedArtist,
      album: resolvedAlbum,
      durationMs: effectiveDurMs,
      lyric: isMusic && model.lrcLines.isNotEmpty ? model.lyricsText : null,
      artworkBytes: _artworkBytes,
      isVideo: isVideo,
      canSkipPrevious: isMusic
          ? _shuffleQueue.hasPrevious(model.episode)
          : resource.episodes.length > 1 && model.episode > 0,
      canSkipNext: isMusic
          ? _shuffleQueue.hasNext(model.episode)
          : resource.episodes.length > 1 &&
                model.episode + 1 < resource.episodes.length,
    );
    if (!meta.sameContentAs(_lastSentMeta)) {
      if (meta.assetId != _lastSentMeta?.assetId) _lastSentPosMs = -1;
      _lastSentMeta = meta;
      unawaited(widget.mediaSession.updateMetadata(_sessionOwner, meta));
    }

    _pushPlaybackState(effectiveDurMs);
  }

  void _tabChanged() {
    if (_tabs.index != _tabIndex) {
      setState(() {
        _tabIndex = _tabs.index;
        _commentsVisited = _commentsVisited || _tabIndex == 1;
      });
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_syncMediaSession);
    widget.player.removeListener(_onPlayerTick);
    _settings.removeListener(_onSettingsChanged);
    _syncShuffleQueue();
    final meta = _lastSentMeta;
    final retained =
        _sessionAttached &&
        meta != null &&
        !meta.isVideo &&
        widget.model.resource.kind == ResourceKind.music &&
        widget.backgroundMusic?.retain(
              widget.player,
              meta,
              widget.model.resource.episodes,
              widget.model.episode,
              resource: widget.model.resource,
              repeatMode: _settings.musicRepeatMode,
              autoPlayNext: _settings.autoPlayNextEpisode,
              shuffleEnabled: _settings.musicShuffleEnabled,
              shuffleOrder: _shuffleQueue.order,
              shuffleCursor: _shuffleQueue.cursor,
            ) ==
            true;
    if (_sessionAttached) {
      _sessionAttached = false;
      widget.mediaSession.detachOwner(_sessionOwner);
    }
    _tabs.dispose();
    _localSettings.dispose();
    widget.comments.dispose();
    if (!retained) widget.player.dispose();
    widget.model.dispose();
    super.dispose();
  }

  void _writeComment() => showCommentEditor(
    context,
    model: widget.comments,
    onLogin: widget.onLogin,
  );

  Future<void> _retryReactions() async {
    await widget.model.refreshReactions();
    if (mounted && widget.model.reactionsFailed) {
      showAppSnackBar(context, '互动状态暂不可用，请稍后重试');
    }
  }

  Future<void> _react(bool favorite) async {
    if (favorite) {
      if (!widget.model.isLoggedIn && !widget.demo) {
        widget.onLogin();
        return;
      }
      await showCollectionPickerSheet(
        context,
        repository: widget.model.repository,
        articleId: widget.model.resource.id,
        onMembershipChanged: widget.model.applyCollectionMembership,
      );
      return;
    }
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    await widget.model.toggleLike();
    _showActionError();
  }

  Future<void> _follow() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    await widget.model.toggleFollow();
    _showActionError();
  }

  void _showActionError() {
    if (mounted && widget.model.actionError != null) {
      showAppSnackBar(context, widget.model.actionError!);
    }
  }

  void _openAuthor() {
    widget.player.pause();
    widget.onAuthor(widget.model.resource.authorId);
  }

  void _openResource(Resource item) {
    widget.player.pause();
    widget.onOpenResource(item);
  }

  bool get _hasDownloads =>
      widget.model.error == null &&
      !widget.model.loading &&
      resourceHasDownloads(widget.model.resource);

  void _openDownloads() {
    if (!_hasDownloads) return;
    widget.player.pause();
    showResourceDownloadSheet(
      context,
      model: widget.model,
      onDownload: widget.onDownload,
      onLogin: widget.onLogin,
    );
  }

  void _share() {
    final resource = widget.model.resource,
        url = widget.model.resource.publicUrl;
    if (url == null) return;
    widget.player.pause();
    showResourceShareSheet(
      context,
      title: resource.title,
      url: url,
      sharing: widget.sharing,
    );
  }

  Future<void> _reportResource() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final ok = await showContentReportDialog(
      context,
      kind: ReportTargetKind.article,
      currentIdentityGeneration: () => widget.model.session.generation,
      onSubmit: widget.model.reportResource,
    );
    if (mounted && ok) {
      showAppSnackBar(context, '举报已提交');
    }
  }

  Future<void> _openDanmakuComposer() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final posSec = widget.player.position.inMilliseconds / 1000.0;
    await showDanmakuComposerSheet(
      context,
      currentSeconds: posSec,
      onSend: widget.model.sendDanmaku,
    );
    _showActionError();
  }

  Future<void> _openDanmakuSettings() async {
    await showDanmakuSettingsSheet(
      context,
      listenable: _settings,
      settingsBuilder: () => _settings.danmakuSettings,
      onChanged: _settings.setDanmakuSettings,
    );
  }

  Future<void> _openDanmakuList() async {
    await showDanmakuListSheet(
      context,
      listenable: Listenable.merge([
        widget.model.danmakuItemsListenable,
        _settings,
      ]),
      itemsBuilder: () => widget.model.danmakuItems,
      settingsBuilder: () => _settings.danmakuSettings,
      onSeek: (target) {
        final clamped = clampDanmakuSeekPosition(
          target,
          widget.player.duration,
        );
        unawaited(widget.player.seek(clamped));
        widget.model.updateDanmakuPosition(clamped);
      },
    );
  }

  String _resumeKeyFor(Resource resource, int episodeIndex) {
    if (episodeIndex >= 0 && episodeIndex < resource.episodes.length) {
      final ep = resource.episodes[episodeIndex];
      if (ep.id > 0) return 'ep:${ep.id}';
    }
    return 'r:${resource.id}:$episodeIndex';
  }

  String _date(String value) =>
      RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(value)?.group(0) ?? '';

  Widget _author({bool compact = false}) =>
      _ModelSliceBuilder<
        (String, String, int, bool, int, int?, bool, bool, bool)
      >(
        listenable: widget.model,
        selector: () {
          final model = widget.model, resource = model.resource;
          return (
            resource.author,
            resource.avatar,
            resource.authorId,
            model.author != null,
            model.followers,
            model.author?.posts,
            model.following,
            model.followBusy,
            model.isOwnAuthor,
          );
        },
        builder: (context, slice) {
          final (
            name,
            avatar,
            authorId,
            hasAuthor,
            followers,
            posts,
            following,
            followBusy,
            isOwnAuthor,
          ) = slice;
          return ResourceAuthorBar(
            name: name,
            avatar: avatar,
            images: widget.images,
            compact: compact,
            subtitle: hasAuthor ? '$followers 粉丝 · $posts 作品' : null,
            following: following,
            busy: followBusy,
            onOpen: authorId > 0 ? _openAuthor : null,
            onFollow: hasAuthor && !isOwnAuthor ? _follow : null,
          );
        },
      );

  Widget _metadata() => _ModelSliceBuilder<(ResourceKind, int, String)>(
    listenable: widget.model,
    selector: () {
      final resource = widget.model.resource;
      return (resource.kind, resource.views, resource.date);
    },
    builder: (context, slice) {
      final (kind, views, rawDate) = slice;
      final date = _date(rawDate);
      final style = Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
      if (kind != ResourceKind.video) {
        return Text(
          '$views 次浏览${date.isEmpty ? '' : ' · $date'}',
          style: style,
        );
      }
      return ValueListenableBuilder<int>(
        valueListenable: widget.model.watchingCountListenable,
        builder: (context, watchingCount, _) {
          final watching = watchingCount > 0 ? ' · $watchingCount 人正在看' : '';
          return Text(
            '$views 次浏览$watching${date.isEmpty ? '' : ' · $date'}',
            style: style,
          );
        },
      );
    },
  );

  Widget _tags(Resource resource) {
    if (resource.tags.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final tag in resource.tags)
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: widget.onOpenTag == null
                  ? null
                  : () => widget.onOpenTag!(tag),
              onLongPress: () => copyToClipboard(
                tag,
                context: context,
                feedbackMessage: '已复制标签 #$tag',
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '#$tag',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _actionToolbar() =>
      _ModelSliceBuilder<(bool, bool, bool, Uri?, bool, bool, int, int, int)>(
        listenable: widget.model,
        selector: () {
          final model = widget.model, resource = model.resource;
          return (
            model.reactionsFailed,
            model.canReact,
            _hasDownloads,
            resource.publicUrl,
            resource.isLiked,
            model.favorited,
            resource.likes,
            resource.favorites,
            resource.comments,
          );
        },
        builder: (context, slice) {
          final (
            reactionsFailed,
            canReact,
            hasDownloads,
            publicUrl,
            isLiked,
            favorited,
            likes,
            favorites,
            comments,
          ) = slice;
          return Row(
            children: [
              if (reactionsFailed)
                Expanded(
                  flex: 2,
                  child: ResourceActionButton(
                    vertical: true,
                    icon: Icons.refresh,
                    label: '重试点赞与收藏状态',
                    onPressed: _retryReactions,
                  ),
                )
              else ...[
                Expanded(
                  child: ResourceActionButton(
                    vertical: true,
                    icon: isLiked ? Icons.thumb_up : Icons.thumb_up_outlined,
                    label: isLiked ? '取消点赞' : '点赞',
                    selected: isLiked,
                    count: likes,
                    onPressed: !canReact ? null : () => _react(false),
                  ),
                ),
                Expanded(
                  child: ResourceActionButton(
                    vertical: true,
                    icon: favorited ? Icons.star : Icons.star_outline,
                    label: favorited ? '已收藏' : '收藏',
                    selected: favorited,
                    count: favorites,
                    onPressed: !canReact ? null : () => _react(true),
                  ),
                ),
              ],
              Expanded(
                child: ResourceActionButton(
                  vertical: true,
                  icon: Icons.chat_bubble_outline,
                  label: '评论',
                  count: comments,
                  onPressed: () => _tabs.animateTo(1),
                ),
              ),
              if (hasDownloads)
                Expanded(
                  child: ResourceActionButton(
                    vertical: true,
                    icon: Icons.download_outlined,
                    label: '下载',
                    onPressed: _openDownloads,
                  ),
                ),
              Expanded(
                child: ResourceActionButton(
                  vertical: true,
                  icon: Icons.share_outlined,
                  label: '分享',
                  onPressed: publicUrl == null ? null : _share,
                ),
              ),
            ],
          );
        },
      );

  Widget _interactionBar({required bool mediaTop}) =>
      _ModelSliceBuilder<
        (bool, bool, bool, int, Uri?, bool, bool, int, int, int)
      >(
        listenable: widget.model,
        selector: () {
          final model = widget.model, resource = model.resource;
          return (
            model.reactionsFailed,
            model.canReact,
            _hasDownloads,
            resource.id,
            resource.publicUrl,
            resource.isLiked,
            model.favorited,
            resource.likes,
            resource.favorites,
            resource.comments,
          );
        },
        builder: (context, slice) {
          final (
            reactionsFailed,
            canReact,
            hasDownloads,
            resourceId,
            publicUrl,
            isLiked,
            favorited,
            likes,
            favorites,
            comments,
          ) = slice;
          return ResourceInteractionBar(
            showReactions: !reactionsFailed,
            onRetryReactions: reactionsFailed ? _retryReactions : null,
            showComments: !mediaTop,
            onWrite: _writeComment,
            onComments: mediaTop
                ? () => _tabs.animateTo(1)
                : () => widget.onComments(resourceId),
            onLike: !canReact ? null : () => _react(false),
            onFavorite: !canReact ? null : () => _react(true),
            onDownload: hasDownloads ? _openDownloads : null,
            onShare: publicUrl == null ? null : _share,
            liked: isLiked,
            favorited: favorited,
            likes: likes,
            favorites: favorites,
            comments: comments,
          );
        },
      );

  Widget _body() => _ModelSliceBuilder<(bool, String?, String)>(
    listenable: widget.model,
    selector: () {
      final model = widget.model;
      return (model.loading, model.error, model.resource.body);
    },
    builder: (context, slice) {
      final (loading, error, body) = slice;
      if (error != null) {
        return StatePanel(
          message: error,
          action: widget.model.load,
          icon: Icons.lock_outline,
        );
      }
      if (loading) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: ShimmerSweep(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBlock(height: 14),
                SizedBox(height: 10),
                SkeletonBlock(width: 280, height: 14),
                SizedBox(height: 10),
                SkeletonBlock(width: 220, height: 14),
              ],
            ),
          ),
        );
      }
      if (body.isEmpty) return const Text('暂无介绍');
      return ResourceBody(content: body, images: widget.images);
    },
  );

  Widget _episodes() => _ModelSliceBuilder<(int, bool, int, ResourceKind)>(
    listenable: widget.model,
    selector: () {
      final model = widget.model;
      return (
        model.contentVersion,
        model.error != null,
        model.episode,
        model.resource.kind,
      );
    },
    builder: (context, slice) {
      final model = widget.model, resource = model.resource;
      if (resource.episodes.length < 2 || model.error != null) {
        return const SizedBox.shrink();
      }
      return EpisodeSectionCard(
        episodes: resource.episodes,
        activeIndex: model.episode,
        onSelect: model.selectEpisode,
        onOpenSheet: _selectEpisode,
        isMusic: resource.kind == ResourceKind.music,
      );
    },
  );

  void _selectEpisode() {
    showEpisodePickerSheet(
      context,
      listenable: widget.model,
      episodesBuilder: () => widget.model.resource.episodes,
      activeIndexBuilder: () => widget.model.episode,
      onSelect: widget.model.selectEpisode,
      autoPlayNextListenable: _settings,
      autoPlayNextBuilder: () => _settings.autoPlayNextEpisode,
      onToggleAutoPlayNext: _settings.setAutoPlayNextEpisode,
      isMusic: widget.model.resource.kind == ResourceKind.music,
    );
  }

  Widget _related() =>
      _ModelSliceBuilder<(bool, String?, List<Resource>, int, ResourceKind)>(
        listenable: widget.model,
        selector: () {
          final model = widget.model;
          return (
            model.relatedLoading,
            model.relatedError,
            model.related,
            model.resource.authorId,
            model.resource.kind,
          );
        },
        builder: (context, slice) {
          final (relatedLoading, relatedError, related, authorId, kind) = slice;
          final showLoading = relatedLoading && related.isEmpty;
          if (!showLoading && related.isEmpty && relatedError == null) {
            return const SizedBox.shrink();
          }
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 3.5,
                    height: 15,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '相关推荐',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (showLoading)
                const RelatedResourceSkeletonList()
              else if (relatedError != null)
                TextButton.icon(
                  onPressed: widget.model.loadRelated,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重新加载相关推荐'),
                )
              else
                RelatedResourceList(
                  items: related,
                  images: widget.images,
                  currentAuthorId: authorId,
                  currentKind: kind,
                  onOpen: _openResource,
                ),
            ],
          );
        },
      );

  Widget _overview() {
    final resource = widget.model.resource, theme = Theme.of(context);
    return ListView(
      key: const PageStorageKey('resource-overview'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _author(),
        const SizedBox(height: 10),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topLeft,
                  child: Text(
                    resource.title,
                    key: const ValueKey('resource-title'),
                    maxLines: _expanded ? null : 2,
                    overflow: _expanded ? null : TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(height: 1.38),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 32,
                height: (MediaQuery.textScalerOf(context).scale(
                  (theme.textTheme.titleLarge?.fontSize ?? 22) * 1.38,
                )).roundToDouble(),
                child: Tooltip(
                  message: _expanded ? '收起简介' : '展开简介',
                  child: Center(
                    child: Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 22,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        _metadata(),
        _tags(resource),
        const SizedBox(height: 12),
        _actionToolbar(),
        const SizedBox(height: 12),
        _episodes(),
        if (widget.model.error != null)
          _body()
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topLeft,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _body(),
                  )
                : const SizedBox(width: double.infinity),
          ),
        _related(),
      ],
    );
  }

  Widget _mediaDetail() {
    final model = widget.model, resource = model.resource;
    final isMusic = resource.kind == ResourceKind.music;
    return LayoutBuilder(
      builder: (context, constraints) {
        final videoHeight = math.min(
          constraints.maxWidth * 9 / 16,
          MediaQuery.sizeOf(context).height * .4,
        );

        return Column(
          children: [
            if (isMusic)
              _ModelSliceBuilder<
                (int, bool, bool, int, List<LrcLine>, String?, bool, bool)
              >(
                listenable: widget.model,
                selector: () => (
                  model.contentVersion,
                  model.loading,
                  model.error != null,
                  model.episode,
                  model.lrcLines,
                  model.lyricsText,
                  model.lyricsLoading,
                  model.isOwnAuthor,
                ),
                builder: (context, _) {
                  final current = model.resource;
                  final activeTrack =
                      current.episodes.isNotEmpty &&
                          model.episode < current.episodes.length
                      ? current.episodes[model.episode]
                      : null;
                  final resolvedTrackTitle =
                      activeTrack != null && activeTrack.title.trim().isNotEmpty
                      ? activeTrack.title.trim()
                      : current.title.trim();
                  final rawArtist =
                      (activeTrack?.artist ?? '').trim().isNotEmpty
                      ? activeTrack!.artist.trim()
                      : (current.music?.albumArtist ?? '').trim().isNotEmpty
                      ? current.music!.albumArtist.trim()
                      : current.author.trim();
                  final rawAlbum = (current.music?.albumTitle ?? '').trim();
                  final artistParts = <String>[
                    if (rawArtist.isNotEmpty) rawArtist,
                    if (rawAlbum.isNotEmpty &&
                        rawAlbum != resolvedTrackTitle &&
                        rawAlbum != current.title.trim() &&
                        rawAlbum != rawArtist)
                      rawAlbum,
                  ];
                  return _SettingsSliceBuilder<(MusicRepeatMode, bool, bool)>(
                    listenable: _settings,
                    selector: _playbackSettingsSlice,
                    builder: (context, playbackSettings) {
                      _syncShuffleQueue();
                      final (repeatMode, autoPlayNext, shuffleEnabled) =
                          playbackSettings;
                      return MusicPlayerPanel(
                        key: _playerKey,
                        player: widget.player,
                        source:
                            activeTrack != null &&
                                !model.loading &&
                                model.error == null
                            ? activeTrack.url
                            : '',
                        cover: current.cover,
                        trackTitle: resolvedTrackTitle,
                        artistLabel: artistParts.join(' · '),
                        fallbackDurationMs:
                            activeTrack?.durationMs ?? current.durationMs,
                        images: widget.images,
                        lrcLines: model.lrcLines,
                        lyricsText: model.lyricsText,
                        lyricsLoading: model.lyricsLoading,
                        repeatMode: repeatMode,
                        autoPlayNext: autoPlayNext,
                        onRepeatModeChanged: _settings.setMusicRepeatMode,
                        shuffleEnabled: shuffleEnabled,
                        onShuffleChanged: current.episodes.length > 1
                            ? _settings.setMusicShuffleEnabled
                            : null,
                        onPrevious: _shuffleQueue.hasPrevious(model.episode)
                            ? _previousTrack
                            : null,
                        onNext: _shuffleQueue.hasNext(model.episode)
                            ? _nextTrack
                            : null,
                        onWrapToFirst: current.episodes.length > 1
                            ? _wrapMusicTrack
                            : null,
                        onOpenQueue: current.episodes.length > 1
                            ? _selectEpisode
                            : null,
                        onReport: model.isOwnAuthor ? null : _reportResource,
                        reattachedSource: widget.reattachedSource,
                      );
                    },
                  );
                },
              )
            else
              SizedBox(
                width: double.infinity,
                height: videoHeight,
                child:
                    _ModelSliceBuilder<
                      (
                        int,
                        bool,
                        bool,
                        int,
                        int?,
                        List<Object>,
                        Duration,
                        bool,
                        String?,
                        bool,
                      )
                    >(
                      listenable: widget.model,
                      selector: () => (
                        model.contentVersion,
                        model.loading,
                        model.error != null,
                        model.episode,
                        model.activeSubtitleTrackId,
                        model.subtitleCues,
                        model.subtitleOffset,
                        model.subtitleLoading,
                        model.subtitleNotice,
                        model.isOwnAuthor,
                      ),
                      builder: (context, _) {
                        final current = model.resource;
                        if (current.episodes.isEmpty ||
                            model.loading ||
                            model.error != null) {
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              MediaImage(
                                source: current.cover,
                                cache: widget.images,
                              ),
                              Positioned(
                                left: 8,
                                top: 4,
                                child: BackButton(
                                  color: Colors.white,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black38,
                                  ),
                                ),
                              ),
                              if (!model.isOwnAuthor)
                                Positioned(
                                  right: 8,
                                  top: 4,
                                  child: IconButton(
                                    tooltip: '举报作品',
                                    color: Colors.white,
                                    style: IconButton.styleFrom(
                                      backgroundColor: Colors.black38,
                                    ),
                                    onPressed: _reportResource,
                                    icon: const Icon(
                                      Icons.flag_outlined,
                                      size: 20,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        }
                        return _SettingsSliceBuilder<(bool, DanmakuSettings)>(
                          listenable: _settings,
                          selector: () => (
                            _settings.autoPlayNextEpisode,
                            _settings.danmakuSettings,
                          ),
                          builder: (context, videoSettings) {
                            final (autoPlayNext, danmakuSettings) =
                                videoSettings;
                            return PlayerPanel(
                              key: _playerKey,
                              player: widget.player,
                              source: current.episodes[model.episode].url,
                              title: current.title,
                              episodes: current.episodes,
                              activeEpisodeIndex: model.episode,
                              onSelectEpisode: model.selectEpisode,
                              autoPlayNext: autoPlayNext,
                              onToggleAutoPlayNext:
                                  _settings.setAutoPlayNextEpisode,
                              danmakuItemsListenable:
                                  model.danmakuItemsListenable,
                              danmakuEnabledListenable:
                                  model.danmakuEnabledListenable,
                              danmakuSettings: danmakuSettings,
                              onToggleDanmaku: model.toggleDanmakuEnabled,
                              onComposeDanmaku: _openDanmakuComposer,
                              onOpenDanmakuList: _openDanmakuList,
                              onOpenDanmakuSettings: _openDanmakuSettings,
                              subtitleTracks: model.activeSubtitleTracks,
                              activeSubtitleTrackId:
                                  model.activeSubtitleTrackId,
                              subtitleCues: model.subtitleCues,
                              subtitleOffset: model.subtitleOffset,
                              subtitleLoading: model.subtitleLoading,
                              subtitleNotice: model.subtitleNotice,
                              onSelectSubtitleTrack: (trackId) =>
                                  unawaited(model.selectSubtitleTrack(trackId)),
                              onChangeSubtitleOffset: model.setSubtitleOffset,
                              resumeKey: _resumeKeyFor(current, model.episode),
                              resolveResumePosition: (duration) =>
                                  _settings.resumePositionFor(
                                    _resumeKeyFor(current, model.episode),
                                    duration: duration,
                                  ),
                              onSaveResumePosition: (position, duration) =>
                                  _settings.saveResumePosition(
                                    _resumeKeyFor(current, model.episode),
                                    position,
                                    duration: duration,
                                  ),
                              onClearResumePosition: () =>
                                  _settings.clearResumePosition(
                                    _resumeKeyFor(current, model.episode),
                                  ),
                              watchingCountListenable:
                                  model.watchingCountListenable,
                              showTopBar: true,
                              onReport: model.isOwnAuthor
                                  ? null
                                  : _reportResource,
                              poster: MediaImage(
                                source: current.cover,
                                cache: widget.images,
                              ),
                            );
                          },
                        );
                      },
                    ),
              ),
            _ModelSliceBuilder<(int, bool, bool)>(
              listenable: widget.model,
              selector: () {
                final current = model.resource;
                return (
                  current.comments,
                  current.kind == ResourceKind.music,
                  current.episodes.isNotEmpty,
                );
              },
              builder: (context, slice) {
                final (comments, musicKind, hasEpisodes) = slice;
                return Row(
                  children: [
                    Expanded(
                      child: TabBar(
                        controller: _tabs,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        tabs: [
                          const Tab(text: '简介'),
                          Tab(text: comments > 0 ? '评论 $comments' : '评论'),
                        ],
                      ),
                    ),
                    if (!musicKind && hasEpisodes)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: ValueListenableBuilder<bool>(
                          valueListenable: model.danmakuEnabledListenable,
                          builder: (context, danmakuEnabled, _) =>
                              DanmakuControlPill(
                                key: const ValueKey('video-danmaku-pill'),
                                composeKey: const ValueKey(
                                  'video-danmaku-compose',
                                ),
                                toggleKey: const ValueKey(
                                  'video-danmaku-toggle',
                                ),
                                listKey: const ValueKey('video-danmaku-list'),
                                settingsKey: const ValueKey(
                                  'video-danmaku-settings',
                                ),
                                enabled: danmakuEnabled,
                                onToggle: model.toggleDanmakuEnabled,
                                onCompose: _openDanmakuComposer,
                                onOpenList: _openDanmakuList,
                                onSettings: _openDanmakuSettings,
                                placeholder: '点我发弹幕',
                                toggleLeading: false,
                                tone: DanmakuControlTone.surface,
                                composeMinWidth: 92,
                                composeMaxWidth: 136,
                              ),
                        ),
                      ),
                  ],
                );
              },
            ),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  _overview(),
                  if (_commentsVisited)
                    CommentsPanel(
                      model: widget.comments,
                      images: widget.images,
                      onLogin: widget.onLogin,
                      showComposer: false,
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openGameTrailer(
    List<GameShowcaseMedia> trailers,
    int initialIndex,
    String posterSource,
  ) async {
    if (trailers.isEmpty) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GameTrailerPlayerScreen(
          player: widget.player,
          trailers: trailers,
          initialIndex: initialIndex,
          gameTitle: widget.model.resource.title,
          images: widget.images,
          posterSource: posterSource,
        ),
      ),
    );
    if (mounted) {
      unawaited(widget.player.pause());
    }
  }

  Widget _article() {
    final model = widget.model, resource = model.resource;
    if (resource.literature != null) return _literature();
    final gameMedia = resource.game?.media ?? const <GameShowcaseMedia>[];
    final gameTrailers = resource.game?.trailers ?? const <GameShowcaseMedia>[];
    final showGameShowcase =
        resource.kind == ResourceKind.game &&
        !model.loading &&
        model.error == null &&
        gameTrailers.isNotEmpty;
    final gameShots = resource.game?.screenshots ?? const [];
    final sources = model.loading || model.error != null
        ? <String>[]
        : resource.gallery.isNotEmpty
        ? resource.gallery
        : gameShots.isNotEmpty
        ? gameShots
        : resource.cover.isNotEmpty
        ? [resource.cover]
        : <String>[];
    final showcaseImages = [
      for (final item in gameMedia)
        if (item.isImage) item.source,
    ];
    final trailerPoster = resource.cover.isNotEmpty
        ? resource.cover
        : showcaseImages.isNotEmpty
        ? showcaseImages.first
        : '';
    return ListView(
      key: const PageStorageKey('resource-article'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (showGameShowcase)
          GameShowcaseStrip(
            key: ValueKey(Object.hashAll(gameMedia.map((e) => e.source))),
            items: gameMedia,
            images: widget.images,
            fallbackPoster: trailerPoster,
            onOpenImage: (index) {
              if (showcaseImages.isNotEmpty) {
                widget.onGallery(showcaseImages, index);
              }
            },
            onOpenTrailer: (index) =>
                unawaited(_openGameTrailer(gameTrailers, index, trailerPoster)),
          )
        else if (sources.isNotEmpty)
          ResourceGalleryPager(
            key: ValueKey(Object.hashAll(sources)),
            sources: sources,
            images: widget.images,
            aspectRatio: resource.gallery.isNotEmpty ? 4 / 5 : 16 / 10,
            onOpen: (index) => widget.onGallery(sources, index),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                resource.title,
                key: const ValueKey('resource-title'),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(height: 1.5),
              ),
              _tags(resource),
              if (resource.game != null && model.error == null) ...[
                const SizedBox(height: 16),
                _ModelSliceBuilder<
                  (int, bool, bool, Map<int, RevealedGameLink>, Set<int>)
                >(
                  listenable: widget.model,
                  selector: () => (
                    model.contentVersion,
                    model.error == null,
                    model.isLoggedIn,
                    model.revealedLinks,
                    model.revealingLinkIds,
                  ),
                  builder: (context, _) {
                    final game = model.resource.game;
                    if (game == null || model.error != null) {
                      return const SizedBox.shrink();
                    }
                    return GameInfoSection(
                      game: game,
                      isLoggedIn: model.isLoggedIn,
                      revealedLinks: model.revealedLinks,
                      revealingLinkIds: model.revealingLinkIds,
                      onRevealLink: (id) async {
                        final link = await model.revealGameLink(id);
                        _showActionError();
                        return link;
                      },
                      onDownload: widget.onDownload,
                      onLogin: widget.onLogin,
                    );
                  },
                ),
              ],
              const SizedBox(height: 14),
              _body(),
              const SizedBox(height: 16),
              _metadata(),
              _related(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _literature() {
    final model = widget.model,
        resource = model.resource,
        literature = resource.literature!;
    if (model.loading || model.error != null) {
      return ListView(padding: const EdgeInsets.all(16), children: [_body()]);
    }
    final chapters = literature.chapters;
    final single = chapters.length == 1;

    String resumeLabelFor(LiteratureReadingProgress saved, int savedIndex) {
      final percent = (saved.scrollRatio * 100).round();
      return percent > 0
          ? '继续阅读 · 第 ${savedIndex + 1} 章 ($percent%)'
          : '继续阅读 · 第 ${savedIndex + 1} 章';
    }

    return SelectionArea(
      child: CustomScrollView(
        key: const PageStorageKey('literature-detail'),
        slivers: [
          if (resource.cover.isNotEmpty)
            SliverToBoxAdapter(
              child: ResourceGalleryPager(
                sources: [resource.cover],
                images: widget.images,
                aspectRatio: 16 / 10,
                onOpen: (index) => widget.onGallery([resource.cover], index),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    resource.title,
                    key: const ValueKey('resource-title'),
                    style: Theme.of(
                      context,
                    ).textTheme.titleLarge?.copyWith(height: 1.5),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${literature.wordCount} 字${literature.readingMinutes > 0 ? ' · 约 ${literature.readingMinutes} 分钟' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  _tags(resource),
                  if (resource.body.trim().isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text('简介', style: Theme.of(context).textTheme.titleMedium),
                  ],
                ],
              ),
            ),
          ),
          if (resource.body.trim().isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: ResourceBody(
                content: resource.body,
                images: widget.images,
                asSliver: true,
              ),
            ),
          if (single)
            _ModelSliceBuilder<
              (LiteratureReadingProgress?, bool, String?, LiteratureChapter?)
            >(
              listenable: widget.model,
              selector: () => (
                model.readingProgress,
                model.chapterLoading,
                model.chapterError,
                model.inlineChapter,
              ),
              builder: (context, slice) {
                final (saved, chapterLoading, chapterError, chapter) = slice;
                final savedIndex = saved == null
                    ? -1
                    : chapters.indexWhere((item) => item.id == saved.chapterId);
                final hasSavedProgress = saved != null && savedIndex >= 0;
                return SliverMainAxisGroup(
                  slivers: [
                    if (hasSavedProgress && widget.onOpenChapter != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.icon(
                              key: const ValueKey('literature-resume-button'),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: Text(resumeLabelFor(saved, savedIndex)),
                              onPressed: () => widget.onOpenChapter!(
                                saved.chapterId,
                                resume: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (chapter != null &&
                        chapter.title.trim() != resource.title.trim())
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                          child: Text(
                            chapter.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ),
                    if (chapterLoading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: ShimmerSweep(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SkeletonBlock(height: 15),
                                SizedBox(height: 10),
                                SkeletonBlock(width: 300, height: 15),
                                SizedBox(height: 10),
                                SkeletonBlock(width: 240, height: 15),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (chapterError != null)
                      SliverToBoxAdapter(
                        child: StatePanel(
                          message: chapterError,
                          action: model.loadInlineChapter,
                          icon: Icons.menu_book_outlined,
                        ),
                      )
                    else if (chapter == null || chapter.body.trim().isEmpty)
                      const SliverToBoxAdapter(
                        child: StatePanel(message: '本章暂无正文'),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: ResourceBody(
                          key: ValueKey('inline-chapter-${chapter.id}'),
                          content: chapter.body,
                          images: widget.images,
                          asSliver: true,
                        ),
                      ),
                  ],
                );
              },
            )
          else
            _ModelSliceBuilder<LiteratureReadingProgress?>(
              listenable: widget.model,
              selector: () => model.readingProgress,
              builder: (context, saved) {
                final savedIndex = saved == null
                    ? -1
                    : chapters.indexWhere((item) => item.id == saved.chapterId);
                final hasSavedProgress = saved != null && savedIndex >= 0;
                return SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '目录 · ${chapters.length} 章',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (chapters.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              if (hasSavedProgress)
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      key: const ValueKey(
                                        'literature-resume-button',
                                      ),
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                      ),
                                      label: Text(
                                        resumeLabelFor(saved, savedIndex),
                                      ),
                                      onPressed: widget.onOpenChapter == null
                                          ? null
                                          : () => widget.onOpenChapter!(
                                              saved.chapterId,
                                              resume: true,
                                            ),
                                    ),
                                    OutlinedButton(
                                      onPressed: widget.onOpenChapter == null
                                          ? null
                                          : () => widget.onOpenChapter!(
                                              chapters.first.id,
                                            ),
                                      child: const Text('从头开始'),
                                    ),
                                  ],
                                )
                              else
                                FilledButton.icon(
                                  icon: const Icon(Icons.menu_book_outlined),
                                  label: const Text('开始阅读'),
                                  onPressed: widget.onOpenChapter == null
                                      ? null
                                      : () => widget.onOpenChapter!(
                                          chapters.first.id,
                                        ),
                                ),
                            ] else
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Text('暂无章节'),
                              ),
                          ],
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: chapters.length,
                      itemBuilder: (context, index) => LiteratureChapterTile(
                        chapter: chapters[index],
                        number: index + 1,
                        selected: chapters[index].id == saved?.chapterId,
                        onTap: widget.onOpenChapter == null
                            ? null
                            : () => widget.onOpenChapter!(chapters[index].id),
                      ),
                    ),
                  ],
                );
              },
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [_metadata(), _related()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _ModelSliceBuilder<(bool, String?, int, ResourceKind)>(
        listenable: widget.model,
        selector: () {
          final model = widget.model, resource = model.resource;
          return (model.loading, model.error, resource.id, resource.kind);
        },
        builder: (context, slice) {
          final (_, _, _, kind) = slice;
          final isVideo = kind == ResourceKind.video;
          final isMusic = kind == ResourceKind.music;
          final mediaTop = isVideo || isMusic;
          final theme = Theme.of(context);
          final surface = theme.colorScheme.surface;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: AppSystemUi.style(theme.brightness, video: isVideo),
            child: Scaffold(
              appBar: mediaTop
                  ? null
                  : AppBar(
                      titleSpacing: 0,
                      toolbarHeight:
                          56 + MediaQuery.textScalerOf(context).scale(14) - 14,
                      title: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: _author(compact: true),
                      ),
                      actions: [
                        _ModelSliceBuilder<bool>(
                          listenable: widget.model,
                          selector: () => widget.model.isOwnAuthor,
                          builder: (context, isOwnAuthor) => isOwnAuthor
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: '举报作品',
                                  onPressed: _reportResource,
                                  icon: const Icon(Icons.flag_outlined),
                                ),
                        ),
                      ],
                    ),
              body: ColoredBox(
                key: const ValueKey('resource-page-background'),
                color: surface,
                child: Column(
                  children: [
                    if (isVideo)
                      ColoredBox(
                        color: Colors.black,
                        child: SizedBox(
                          height: MediaQuery.paddingOf(context).top,
                          width: double.infinity,
                        ),
                      ),
                    Expanded(
                      child: SafeArea(
                        bottom: mediaTop && _tabIndex == 0,
                        top: false,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 840),
                            child: ColoredBox(
                              color: Theme.of(context).colorScheme.surface,
                              child: mediaTop ? _mediaDetail() : _article(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              bottomNavigationBar: mediaTop && _tabIndex == 0
                  ? null
                  : _interactionBar(mediaTop: mediaTop),
            ),
          );
        },
      );
}

class _ModelSliceBuilder<T> extends StatefulWidget {
  const _ModelSliceBuilder({
    required this.listenable,
    required this.selector,
    required this.builder,
  });

  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T slice) builder;

  @override
  State<_ModelSliceBuilder<T>> createState() => _ModelSliceBuilderState<T>();
}

class _ModelSliceBuilderState<T> extends State<_ModelSliceBuilder<T>> {
  late T _slice;

  @override
  void initState() {
    super.initState();
    _slice = widget.selector();
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _ModelSliceBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
    }
    _slice = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final next = widget.selector();
    if (next != _slice) {
      setState(() => _slice = next);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _slice);
}

class _SettingsSliceBuilder<T> extends StatefulWidget {
  const _SettingsSliceBuilder({
    required this.listenable,
    required this.selector,
    required this.builder,
  });

  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T slice) builder;

  @override
  State<_SettingsSliceBuilder<T>> createState() =>
      _SettingsSliceBuilderState<T>();
}

class _SettingsSliceBuilderState<T> extends State<_SettingsSliceBuilder<T>> {
  late T _slice;

  @override
  void initState() {
    super.initState();
    _slice = widget.selector();
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _SettingsSliceBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
    }
    _slice = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final next = widget.selector();
    if (next != _slice) {
      setState(() => _slice = next);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _slice);
}
