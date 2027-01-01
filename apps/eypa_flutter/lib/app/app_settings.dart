import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../domain/models/danmaku_settings.dart';
import '../domain/models/literature.dart';
import '../domain/models/playback_resume.dart';
import '../domain/models/search_history.dart';
import '../platform/preferences/preferences_store.dart';

// Keep the public `store` parameter name while retaining the private field.
// This is an intentional API boundary, so the initializing-formal suggestion
// does not apply here.
// ignore_for_file: prefer_initializing_formals

enum ReaderPaperPreset {
  followTheme('跟随主题'),
  warmPaper('羊皮暖纸'),
  eyeGreen('豆沙护眼'),
  nightDark('夜间深色');

  const ReaderPaperPreset(this.label);
  final String label;
}

enum MusicRepeatMode {
  off('不循环'),
  all('列表循环'),
  one('单曲循环');

  const MusicRepeatMode(this.label);
  final String label;

  MusicRepeatMode get next => switch (this) {
    MusicRepeatMode.off => MusicRepeatMode.all,
    MusicRepeatMode.all => MusicRepeatMode.one,
    MusicRepeatMode.one => MusicRepeatMode.off,
  };
}

class AppSettings extends ChangeNotifier {
  AppSettings({
    PreferencesStore? store,
    Duration persistDebounce = defaultPersistDebounce,
  }) : _store = store,
       _persistDebounce = persistDebounce;

  static const int maxLocalReadingProgressEntries = 80;
  static const int _maxPayloadBytes = 16000;
  static const Duration defaultPersistDebounce = Duration(milliseconds: 500);

  final PreferencesStore? _store;
  final Duration _persistDebounce;
  final ValueNotifier<ThemeMode> _themeModeNotifier = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );
  final ValueNotifier<int> _readingProgressNotifier = ValueNotifier<int>(0);
  double _readerFontSize = 17;
  double _readerLineHeight = 1.75;
  ReaderPaperPreset _readerPaper = ReaderPaperPreset.followTheme;
  bool _defaultDanmakuEnabled = true;
  bool _autoPlayVideo = false;
  bool _autoPlayNextEpisode = false;
  MusicRepeatMode _musicRepeatMode = MusicRepeatMode.off;
  bool _musicShuffleEnabled = false;
  DanmakuSettings _danmakuSettings = const DanmakuSettings.defaults();
  PlaybackResumeHistory _resumeHistory = PlaybackResumeHistory();
  SearchHistory _searchHistory = SearchHistory();
  final Map<int, LiteratureReadingProgress> _readingProgress = {};
  List<MapEntry<int, LiteratureReadingProgress>> _sortedReadingProgress =
      const [];
  bool _readingProgressSortDirty = false;
  Timer? _persistTimer;
  bool _persistDirty = false;
  bool _disposed = false;

  ThemeMode get themeMode => _themeModeNotifier.value;
  ValueListenable<ThemeMode> get themeModeListenable => _themeModeNotifier;
  ValueListenable<int> get readingProgressListenable =>
      _readingProgressNotifier;
  double get readerFontSize => _readerFontSize;
  double get readerLineHeight => _readerLineHeight;
  ReaderPaperPreset get readerPaper => _readerPaper;
  bool get defaultDanmakuEnabled => _defaultDanmakuEnabled;
  bool get autoPlayVideo => _autoPlayVideo;
  bool get autoPlayNextEpisode => _autoPlayNextEpisode;
  MusicRepeatMode get musicRepeatMode => _musicRepeatMode;
  bool get musicShuffleEnabled => _musicShuffleEnabled;
  DanmakuSettings get danmakuSettings => _danmakuSettings;
  List<String> get recentSearches => _searchHistory.entries;

  void recordRecentSearch(String query) {
    if (_disposed) return;
    if (!_searchHistory.record(query)) return;
    _notifyAndPersist();
  }

  void removeRecentSearch(String query) {
    if (_disposed) return;
    if (!_searchHistory.remove(query)) return;
    _notifyAndPersist();
  }

  void clearRecentSearches() {
    if (_disposed) return;
    if (!_searchHistory.clear()) return;
    _notifyAndPersist();
  }

  Duration? resumePositionFor(String key, {Duration? duration}) =>
      _resumeHistory.resolve(key, duration: duration);

  void saveResumePosition(
    String key,
    Duration position, {
    Duration? duration,
    bool immediate = false,
  }) {
    if (_disposed) return;
    if (!_resumeHistory.record(key, position, duration: duration)) return;
    if (immediate) {
      _persist();
    } else {
      _scheduleDebouncedPersist();
    }
  }

  void clearResumePosition(String key, {bool immediate = false}) {
    if (_disposed) return;
    if (!_resumeHistory.remove(key)) return;
    if (immediate) {
      _persist();
    } else {
      _scheduleDebouncedPersist();
    }
  }

  LiteratureReadingProgress? readingProgressFor(int articleId) =>
      _readingProgress[articleId];

  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    final raw = await store.read();
    if (_disposed || raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      var changed = false;
      var readingProgressChanged = false;
      final modeName = decoded['themeMode'];
      if (modeName is String) {
        final parsed = ThemeMode.values
            .where((item) => item.name == modeName)
            .firstOrNull;
        if (parsed != null && parsed != _themeModeNotifier.value) {
          _themeModeNotifier.value = parsed;
          changed = true;
        }
      }
      final fontSize = decoded['readerFontSize'];
      if (fontSize is num) {
        final clamped = fontSize.toDouble().clamp(14.0, 24.0);
        if (clamped != _readerFontSize) {
          _readerFontSize = clamped;
          changed = true;
        }
      }
      final lineHeight = decoded['readerLineHeight'];
      if (lineHeight is num) {
        final clamped = lineHeight.toDouble().clamp(1.45, 2.2);
        if (clamped != _readerLineHeight) {
          _readerLineHeight = clamped;
          changed = true;
        }
      }
      final paperName = decoded['readerPaper'];
      if (paperName is String) {
        final parsed = ReaderPaperPreset.values
            .where((item) => item.name == paperName)
            .firstOrNull;
        if (parsed != null && parsed != _readerPaper) {
          _readerPaper = parsed;
          changed = true;
        }
      }
      final danmaku = decoded['defaultDanmakuEnabled'];
      if (danmaku is bool && danmaku != _defaultDanmakuEnabled) {
        _defaultDanmakuEnabled = danmaku;
        changed = true;
      }
      final autoPlay = decoded['autoPlayVideo'];
      if (autoPlay is bool && autoPlay != _autoPlayVideo) {
        _autoPlayVideo = autoPlay;
        changed = true;
      }
      final autoPlayNext = decoded['autoPlayNextEpisode'];
      if (autoPlayNext is bool && autoPlayNext != _autoPlayNextEpisode) {
        _autoPlayNextEpisode = autoPlayNext;
        changed = true;
      }
      final repeatName = decoded['musicRepeatMode'];
      if (repeatName is String) {
        final parsed = MusicRepeatMode.values
            .where((item) => item.name == repeatName)
            .firstOrNull;
        if (parsed != null && parsed != _musicRepeatMode) {
          _musicRepeatMode = parsed;
          changed = true;
        }
      }
      final musicShuffle = decoded['musicShuffleEnabled'];
      if (musicShuffle is bool && musicShuffle != _musicShuffleEnabled) {
        _musicShuffleEnabled = musicShuffle;
        changed = true;
      }
      final rawDanmaku = decoded['danmakuSettings'];
      if (rawDanmaku is Map) {
        final parsedDanmaku = _decodeDanmakuSettings(rawDanmaku);
        if (parsedDanmaku != _danmakuSettings) {
          _danmakuSettings = parsedDanmaku;
          changed = true;
        }
      }
      final rawResume = decoded['playbackResume'];
      if (rawResume is Map) {
        final entries = <String, int>{};
        for (final entry in rawResume.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is String && value is num && value.isFinite) {
            entries[key] = value.toInt();
          }
        }
        _resumeHistory = PlaybackResumeHistory(initialEntries: entries);
      }
      final rawRecentSearches = decoded['recentSearches'];
      if (rawRecentSearches is List) {
        final restoredHistory = SearchHistory(
          initialEntries: rawRecentSearches.whereType<String>(),
        );
        if (!listEquals(_searchHistory.entries, restoredHistory.entries)) {
          _searchHistory = restoredHistory;
          changed = true;
        }
      }
      final rawProgress = decoded['literatureReadingProgress'];
      if (rawProgress is Map) {
        for (final entry in rawProgress.entries) {
          final articleId = int.tryParse('${entry.key}');
          final value = entry.value;
          if (articleId == null || articleId <= 0 || value is! Map) continue;
          final chapterId = int.tryParse('${value['chapterId']}');
          final rawRatio = value['scrollRatio'];
          final rawUpdatedAt = value['updatedAt'];
          final updatedAt = rawUpdatedAt is String
              ? DateTime.tryParse(rawUpdatedAt)?.toUtc()
              : null;
          if (chapterId == null ||
              chapterId <= 0 ||
              rawRatio is! num ||
              updatedAt == null) {
            continue;
          }
          final parsed = LiteratureReadingProgress(
            articleId: articleId,
            chapterId: chapterId,
            scrollRatio: rawRatio.toDouble(),
            updatedAt: updatedAt,
          );
          final existing = _readingProgress[articleId];
          final merged = LiteratureReadingProgress.mergeLatest(
            local: existing,
            remote: parsed,
          );
          if (merged != null && merged != existing) {
            _readingProgress[articleId] = merged;
            readingProgressChanged = true;
            changed = true;
          }
        }
        if (readingProgressChanged) {
          _readingProgressSortDirty = true;
          _pruneReadingProgress();
        }
      }
      if (readingProgressChanged) _readingProgressNotifier.value++;
      if (changed) notifyListeners();
    } on FormatException {
      // Ignore malformed historical local preference payload.
    }
  }

  void saveReadingProgress(LiteratureReadingProgress progress) {
    if (_disposed) return;
    if (progress.articleId <= 0 || progress.chapterId <= 0) return;
    final existing = _readingProgress[progress.articleId];
    if (existing != null && existing.updatedAt.isAfter(progress.updatedAt)) {
      return;
    }
    if (existing == progress) return;
    _readingProgress[progress.articleId] = progress;
    _readingProgressSortDirty = true;
    _pruneReadingProgress();
    _readingProgressNotifier.value++;
    _scheduleDebouncedPersist();
  }

  void clearReadingProgress(int articleId) {
    if (_disposed) return;
    if (_readingProgress.remove(articleId) == null) return;
    _readingProgressSortDirty = true;
    _readingProgressNotifier.value++;
    _scheduleDebouncedPersist();
  }

  void _pruneReadingProgress() {
    if (_readingProgress.length <= maxLocalReadingProgressEntries) return;
    final sorted = _readingProgress.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    final retained = sorted.take(maxLocalReadingProgressEntries).toList();
    _readingProgress
      ..clear()
      ..addEntries(retained);
    _sortedReadingProgress = retained;
    _readingProgressSortDirty = false;
  }

  List<MapEntry<int, LiteratureReadingProgress>> _getSortedReadingProgress() {
    if (_readingProgressSortDirty) {
      _sortedReadingProgress = _readingProgress.entries.toList()
        ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
      _readingProgressSortDirty = false;
    }
    return _sortedReadingProgress;
  }

  static DanmakuSettings _decodeDanmakuSettings(Map<dynamic, dynamic> map) {
    final opacity = map['opacity'];
    final speed = map['speed'];
    final fontSize = map['fontSize'];
    final displayArea = map['displayArea'];
    final allowScroll = map['allowScroll'];
    final allowTop = map['allowTop'];
    final allowBottom = map['allowBottom'];
    final rawKeywords = map['blockedKeywords'];
    final rawRegexes = map['blockedRegexes'];
    return DanmakuSettings(
      opacity: opacity is num && opacity.isFinite
          ? opacity.toDouble()
          : DanmakuSettings.defaultOpacity,
      speed: speed is num && speed.isFinite
          ? speed.toDouble()
          : DanmakuSettings.defaultSpeed,
      fontSize: fontSize is num && fontSize.isFinite
          ? fontSize.toDouble()
          : DanmakuSettings.defaultFontSize,
      displayArea: displayArea is num && displayArea.isFinite
          ? displayArea.toDouble()
          : DanmakuSettings.defaultDisplayArea,
      allowScroll: allowScroll is bool ? allowScroll : true,
      allowTop: allowTop is bool ? allowTop : true,
      allowBottom: allowBottom is bool ? allowBottom : true,
      blockedKeywords: rawKeywords is List
          ? rawKeywords.whereType<String>()
          : const [],
      blockedRegexes: rawRegexes is List
          ? rawRegexes.whereType<String>()
          : const [],
    );
  }

  static Map<String, Object> _encodeDanmakuSettings(DanmakuSettings settings) =>
      {
        'opacity': settings.opacity,
        'speed': settings.speed,
        'fontSize': settings.fontSize,
        'displayArea': settings.displayArea,
        'allowScroll': settings.allowScroll,
        'allowTop': settings.allowTop,
        'allowBottom': settings.allowBottom,
        'blockedKeywords': settings.blockedKeywords,
        'blockedRegexes': settings.blockedRegexes,
      };

  void setThemeMode(ThemeMode value) {
    if (_disposed || _themeModeNotifier.value == value) return;
    _themeModeNotifier.value = value;
    _notifyAndPersist();
  }

  void setReaderFontSize(double value) {
    final clamped = value.clamp(14.0, 24.0);
    if (_readerFontSize == clamped) return;
    _readerFontSize = clamped;
    _notifyAndPersist();
  }

  void setReaderLineHeight(double value) {
    final clamped = value.clamp(1.45, 2.2);
    if (_readerLineHeight == clamped) return;
    _readerLineHeight = clamped;
    _notifyAndPersist();
  }

  void setReaderPaper(ReaderPaperPreset value) {
    if (_readerPaper == value) return;
    _readerPaper = value;
    _notifyAndPersist();
  }

  void setDefaultDanmakuEnabled(bool value) {
    if (_defaultDanmakuEnabled == value) return;
    _defaultDanmakuEnabled = value;
    _notifyAndPersist();
  }

  void setAutoPlayVideo(bool value) {
    if (_autoPlayVideo == value) return;
    _autoPlayVideo = value;
    _notifyAndPersist();
  }

  void setAutoPlayNextEpisode(bool value) {
    if (_autoPlayNextEpisode == value) return;
    _autoPlayNextEpisode = value;
    _notifyAndPersist();
  }

  void setMusicRepeatMode(MusicRepeatMode value) {
    if (_musicRepeatMode == value) return;
    _musicRepeatMode = value;
    _notifyAndPersist();
  }

  void setMusicShuffleEnabled(bool value) {
    if (_musicShuffleEnabled == value) return;
    _musicShuffleEnabled = value;
    _notifyAndPersist();
  }

  void setDanmakuSettings(DanmakuSettings value) {
    if (_danmakuSettings == value) return;
    _danmakuSettings = value;
    _notifyAndPersist();
  }

  String _encodePayload() {
    Map<String, dynamic> buildMap(
      Iterable<MapEntry<int, LiteratureReadingProgress>> entries,
    ) => {
      'themeMode': _themeModeNotifier.value.name,
      'readerFontSize': _readerFontSize,
      'readerLineHeight': _readerLineHeight,
      'readerPaper': _readerPaper.name,
      'defaultDanmakuEnabled': _defaultDanmakuEnabled,
      'autoPlayVideo': _autoPlayVideo,
      'autoPlayNextEpisode': _autoPlayNextEpisode,
      'musicRepeatMode': _musicRepeatMode.name,
      'musicShuffleEnabled': _musicShuffleEnabled,
      'danmakuSettings': _encodeDanmakuSettings(_danmakuSettings),
      if (!_searchHistory.isEmpty) 'recentSearches': _searchHistory.entries,
      if (!_resumeHistory.isEmpty) 'playbackResume': _resumeHistory.entries,
      if (entries.isNotEmpty)
        'literatureReadingProgress': {
          for (final entry in entries)
            '${entry.key}': {
              'chapterId': entry.value.chapterId,
              'scrollRatio': entry.value.scrollRatio,
              'updatedAt': entry.value.updatedAt.toUtc().toIso8601String(),
            },
        },
    };
    final sorted = _getSortedReadingProgress();
    var readingCount = sorted.length;
    var payload = jsonEncode(buildMap(sorted));
    while (payload.length > _maxPayloadBytes &&
        (readingCount > 0 || !_resumeHistory.isEmpty)) {
      if (readingCount > 0 &&
          (_resumeHistory.isEmpty || readingCount >= _resumeHistory.length)) {
        readingCount--;
      } else if (!_resumeHistory.evictOldest()) {
        if (readingCount > 0) {
          readingCount--;
        } else {
          break;
        }
      }
      payload = jsonEncode(
        buildMap(
          readingCount == sorted.length ? sorted : sorted.take(readingCount),
        ),
      );
    }
    if (readingCount < sorted.length) {
      final retained = sorted.sublist(0, readingCount);
      _sortedReadingProgress = retained;
      _readingProgress
        ..clear()
        ..addEntries(retained);
    }
    return payload;
  }

  Future<void> flushPersistence() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (_disposed || !_persistDirty) return Future.value();
    return _persistNow();
  }

  void _notifyAndPersist() {
    if (_disposed) return;
    notifyListeners();
    _persist();
  }

  void _scheduleDebouncedPersist() {
    if (_disposed || _store == null) return;
    _persistDirty = true;
    _persistTimer?.cancel();
    if (_persistDebounce <= Duration.zero) {
      _persistTimer = null;
      unawaited(_persistNow());
      return;
    }
    _persistTimer = Timer(_persistDebounce, () {
      _persistTimer = null;
      if (_disposed || !_persistDirty) return;
      unawaited(_persistNow());
    });
  }

  void _persist() {
    if (_disposed || _store == null) return;
    _persistTimer?.cancel();
    _persistTimer = null;
    unawaited(_persistNow());
  }

  Future<void> _persistNow() {
    final store = _store;
    if (_disposed || store == null) return Future.value();
    _persistDirty = false;
    return store.write(_encodePayload());
  }

  @override
  void dispose() {
    if (_disposed) return;
    _persistTimer?.cancel();
    _persistTimer = null;
    if (_persistDirty) {
      _persistDirty = false;
      final store = _store;
      if (store != null) {
        unawaited(store.write(_encodePayload()));
      }
    }
    _disposed = true;
    _themeModeNotifier.dispose();
    _readingProgressNotifier.dispose();
    super.dispose();
  }
}
