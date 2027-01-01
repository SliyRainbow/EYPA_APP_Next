import 'dart:async';
import '../../app/app_settings.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/literature.dart';
import '../../domain/models/resource.dart';
import '../../domain/repositories/literature_repository.dart';

class LiteratureReaderViewModel extends SessionViewModel {
  LiteratureReaderViewModel(
    this.repository,
    this.book,
    this.chapterId,
    Session session, {
    this.settings,
    double? initialScrollRatio,
    this.restoreSavedProgress = false,
    DateTime Function()? now,
    this.syncThrottle = const Duration(seconds: 3),
  }) : _now = now ?? (() => DateTime.now().toUtc()),
       _initialScrollRatio = initialScrollRatio == null
           ? null
           : clampReadingScrollRatio(initialScrollRatio),
       super(session);

  final LiteratureRepository repository;
  final Resource book;
  final AppSettings? settings;
  final bool restoreSavedProgress;
  final Duration syncThrottle;
  final DateTime Function() _now;
  final double? _initialScrollRatio;

  int chapterId;
  LiteratureChapter? chapter;
  bool loading = false, identityInvalid = false;
  String? error;

  double _currentScrollRatio = 0;
  double? _pendingScrollRatio;
  int contentGeneration = 0;
  bool _initialResolved = false;

  Future<void>? _pending;
  Timer? _syncTimer;
  DateTime? _lastSyncAt;
  bool _dirtyProgress = false;
  LiteratureReadingProgress? _lastPersistedProgress;

  double? get pendingScrollRatio => _pendingScrollRatio;

  double? consumePendingScrollRatio() {
    final value = _pendingScrollRatio;
    _pendingScrollRatio = null;
    return value;
  }

  Future<void> load([int? id]) {
    if (disposed || identityInvalid) return Future.value();
    final manualSwitch = id != null;
    final selected = id ?? chapterId;
    if (loading && selected == chapterId) return _pending ?? Future.value();
    if (selected == chapter?.id && error == null) return Future.value();
    if (manualSwitch && chapter != null && chapter!.id != selected) {
      flushProgress();
    }
    chapterId = selected;
    chapter = null;
    error = null;
    loading = true;
    _pendingScrollRatio = null;
    final request = ++revision;
    notifyListeners();
    return _pending = _load(request, selected, manualSwitch: manualSwitch);
  }

  Future<void> _load(
    int request,
    int selected, {
    required bool manualSwitch,
  }) async {
    try {
      var targetChapterId = selected;
      var targetScrollRatio = 0.0;
      var resolvedFromProgress = false;
      Future<LiteratureChapter>? prefetchedChapter;
      int? prefetchedChapterId;
      final chapters =
          book.literature?.chapters ?? const <LiteratureChapterSummary>[];
      bool hasChapter(int id) =>
          chapters.isEmpty || chapters.any((item) => item.id == id);

      if (!manualSwitch && !_initialResolved) {
        _initialResolved = true;
        if (restoreSavedProgress) {
          final local = settings?.readingProgressFor(book.id);
          LiteratureReadingProgress? remote;
          if (isLoggedIn) {
            final predictedChapterId =
                local != null && hasChapter(local.chapterId)
                ? local.chapterId
                : (hasChapter(selected) ? selected : chapters.first.id);
            final remoteFuture = _fetchRemoteSafe(session.generation);
            prefetchedChapterId = predictedChapterId;
            prefetchedChapter = Future<LiteratureChapter>.sync(
              () => repository.readChapter(book.id, predictedChapterId),
            )..ignore();
            remote = await remoteFuture;
            if (disposed || request != revision) return;
          }
          final merged = LiteratureReadingProgress.mergeLatest(
            local: local,
            remote: remote,
          );
          if (merged != null) {
            if (remote != null &&
                merged == remote &&
                (local == null || remote.updatedAt.isAfter(local.updatedAt))) {
              settings?.saveReadingProgress(remote);
            } else if (isLoggedIn &&
                local != null &&
                merged == local &&
                hasChapter(local.chapterId) &&
                (remote == null || local.updatedAt.isAfter(remote.updatedAt))) {
              unawaited(_saveRemoteSafe(local, session.generation));
            }
          }

          if (merged != null) {
            if (hasChapter(merged.chapterId)) {
              targetChapterId = merged.chapterId;
              targetScrollRatio = merged.scrollRatio;
              resolvedFromProgress = true;
            } else if (chapters.isNotEmpty) {
              settings?.clearReadingProgress(book.id);
              targetChapterId = chapters.first.id;
              targetScrollRatio = 0;
            }
          } else if (_initialScrollRatio != null) {
            if (hasChapter(selected)) {
              targetScrollRatio = _initialScrollRatio;
              resolvedFromProgress = true;
            } else if (chapters.isNotEmpty) {
              targetChapterId = chapters.first.id;
              targetScrollRatio = 0;
            }
          } else if (!hasChapter(selected) && chapters.isNotEmpty) {
            targetChapterId = chapters.first.id;
            targetScrollRatio = 0;
          }
        } else {
          if (!hasChapter(selected) && chapters.isNotEmpty) {
            targetChapterId = chapters.first.id;
            targetScrollRatio = 0;
          } else if (_initialScrollRatio != null) {
            targetScrollRatio = _initialScrollRatio;
            resolvedFromProgress = true;
          }
        }
        chapterId = targetChapterId;
      }

      LiteratureChapter value;
      try {
        value =
            await (prefetchedChapter != null &&
                    prefetchedChapterId == targetChapterId
                ? prefetchedChapter
                : repository.readChapter(book.id, targetChapterId));
      } on ApiException catch (exception) {
        if (exception.statusCode == 404 &&
            chapters.isNotEmpty &&
            targetChapterId != chapters.first.id &&
            (resolvedFromProgress || restoreSavedProgress)) {
          settings?.clearReadingProgress(book.id);
          targetChapterId = chapters.first.id;
          chapterId = targetChapterId;
          targetScrollRatio = 0;
          resolvedFromProgress = false;
          value = await repository.readChapter(book.id, targetChapterId);
        } else {
          rethrow;
        }
      }
      if (disposed || request != revision) return;
      if (value.id != targetChapterId || value.articleId != book.id) {
        throw const ApiException('章节正文响应无效');
      }
      chapter = value;
      _currentScrollRatio = clampReadingScrollRatio(targetScrollRatio);
      _pendingScrollRatio = _currentScrollRatio;
      contentGeneration++;
      if (manualSwitch ||
          !resolvedFromProgress ||
          settings?.readingProgressFor(book.id)?.chapterId != value.id) {
        _persistCurrentProgress(_now());
      } else {
        _lastPersistedProgress = LiteratureReadingProgress(
          articleId: book.id,
          chapterId: value.id,
          scrollRatio: _currentScrollRatio,
          updatedAt: _now(),
        );
      }
    } catch (exception) {
      if (!disposed && request == revision) {
        error = formatUserError(exception, fallback: '加载章节失败，请稍后重试');
      }
    } finally {
      if (!disposed && request == revision) {
        loading = false;
        _pending = null;
        notifyListeners();
      }
    }
  }

  void recordScrollRatio(double ratio) {
    if (disposed || identityInvalid || loading || chapter == null) return;
    final clamped = clampReadingScrollRatio(ratio);
    if ((clamped - _currentScrollRatio).abs() < 0.001 &&
        _lastPersistedProgress?.chapterId == chapter!.id) {
      return;
    }
    _currentScrollRatio = clamped;
    _dirtyProgress = true;
    final now = _now();
    final elapsed = _lastSyncAt == null ? null : now.difference(_lastSyncAt!);
    if (elapsed == null || elapsed >= syncThrottle) {
      _syncTimer?.cancel();
      _syncTimer = null;
      _persistCurrentProgress(now);
      return;
    }
    _syncTimer ??= Timer(syncThrottle - elapsed, () {
      _syncTimer = null;
      if (disposed || identityInvalid || !_dirtyProgress || chapter == null) {
        return;
      }
      _persistCurrentProgress(_now());
    });
  }

  void flushProgress({bool force = false}) {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (disposed || identityInvalid || chapter == null) {
      unawaited(settings?.flushPersistence());
      return;
    }
    if (force || _dirtyProgress) {
      _persistCurrentProgress(_now());
    }
    unawaited(settings?.flushPersistence());
  }

  void _persistCurrentProgress(DateTime timestamp) {
    final active = chapter;
    if (active == null || identityInvalid) return;
    final progress = LiteratureReadingProgress(
      articleId: book.id,
      chapterId: active.id,
      scrollRatio: _currentScrollRatio,
      updatedAt: timestamp,
    );
    _dirtyProgress = false;
    _lastSyncAt = timestamp;
    _lastPersistedProgress = progress;
    settings?.saveReadingProgress(progress);
    if (isLoggedIn) {
      unawaited(_saveRemoteSafe(progress, session.generation));
    }
  }

  Future<LiteratureReadingProgress?> _fetchRemoteSafe(int generation) async {
    try {
      final result = await repository.fetchReadingProgress(book.id);
      if (session.generation != generation) return null;
      return result;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveRemoteSafe(
    LiteratureReadingProgress progress,
    int generation,
  ) async {
    try {
      final saved = await repository.saveReadingProgress(progress);
      if (session.generation == generation) {
        settings?.saveReadingProgress(saved);
      }
    } catch (_) {
      // Reading progress sync fails silently in the background.
    }
  }

  @override
  void onIdentityChanged() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _dirtyProgress = false;
    identityInvalid = true;
    chapter = null;
    loading = false;
    _pending = null;
    _pendingScrollRatio = null;
    error = '登录状态已改变，请返回作品后重新打开章节';
  }

  @override
  void dispose() {
    flushProgress();
    _syncTimer?.cancel();
    _syncTimer = null;
    chapter = null;
    _pending = null;
    super.dispose();
  }
}
