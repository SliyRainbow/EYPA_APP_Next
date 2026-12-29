import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../domain/models/literature.dart';
import '../platform/preferences/preferences_store.dart';

// Keep the public `store` parameter name while retaining the private field.
// This is an intentional API boundary, so the initializing-formal suggestion
// does not apply here.
// ignore_for_file: prefer_initializing_formals

enum ReaderPaperPreset {
  followTheme('跟随主题'),
  warmPaper('羊皮暖纸'),
  eyeGreen('豆沙护眼');

  const ReaderPaperPreset(this.label);
  final String label;
}

class AppSettings extends ChangeNotifier {
  AppSettings({PreferencesStore? store}) : _store = store;

  static const int maxLocalReadingProgressEntries = 80;
  static const int _maxPayloadLength = 14000;

  final PreferencesStore? _store;
  ThemeMode _themeMode = ThemeMode.system;
  double _readerFontSize = 17;
  double _readerLineHeight = 1.75;
  ReaderPaperPreset _readerPaper = ReaderPaperPreset.followTheme;
  bool _defaultDanmakuEnabled = true;
  bool _autoPlayVideo = false;
  final Map<int, LiteratureReadingProgress> _readingProgress = {};
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode;
  double get readerFontSize => _readerFontSize;
  double get readerLineHeight => _readerLineHeight;
  ReaderPaperPreset get readerPaper => _readerPaper;
  bool get defaultDanmakuEnabled => _defaultDanmakuEnabled;
  bool get autoPlayVideo => _autoPlayVideo;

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
      final modeName = decoded['themeMode'];
      if (modeName is String) {
        final parsed = ThemeMode.values
            .where((item) => item.name == modeName)
            .firstOrNull;
        if (parsed != null && parsed != _themeMode) {
          _themeMode = parsed;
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
            changed = true;
          }
        }
        _pruneReadingProgress();
      }
      if (changed) notifyListeners();
    } on FormatException {
      // Ignore malformed historical local preference payload.
    }
  }

  void saveReadingProgress(LiteratureReadingProgress progress) {
    if (progress.articleId <= 0 || progress.chapterId <= 0) return;
    final existing = _readingProgress[progress.articleId];
    if (existing != null && existing.updatedAt.isAfter(progress.updatedAt)) {
      return;
    }
    if (existing == progress) return;
    _readingProgress[progress.articleId] = progress;
    _pruneReadingProgress();
    _notifyAndPersist();
  }

  void clearReadingProgress(int articleId) {
    if (_readingProgress.remove(articleId) == null) return;
    _notifyAndPersist();
  }

  void _pruneReadingProgress() {
    if (_readingProgress.length <= maxLocalReadingProgressEntries) return;
    final sorted = _readingProgress.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    _readingProgress
      ..clear()
      ..addEntries(sorted.take(maxLocalReadingProgressEntries));
  }

  void setThemeMode(ThemeMode value) {
    if (_themeMode == value) return;
    _themeMode = value;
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

  String _encodePayload() {
    Map<String, dynamic> buildMap(
      Iterable<MapEntry<int, LiteratureReadingProgress>> entries,
    ) => {
      'themeMode': _themeMode.name,
      'readerFontSize': _readerFontSize,
      'readerLineHeight': _readerLineHeight,
      'readerPaper': _readerPaper.name,
      'defaultDanmakuEnabled': _defaultDanmakuEnabled,
      'autoPlayVideo': _autoPlayVideo,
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
    var sorted = _readingProgress.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    var payload = jsonEncode(buildMap(sorted));
    while (payload.length > _maxPayloadLength && sorted.isNotEmpty) {
      sorted = sorted.sublist(0, sorted.length - 1);
      payload = jsonEncode(buildMap(sorted));
    }
    if (sorted.length < _readingProgress.length) {
      _readingProgress
        ..clear()
        ..addEntries(sorted);
    }
    return payload;
  }

  void _notifyAndPersist() {
    if (_disposed) return;
    notifyListeners();
    final store = _store;
    if (store == null) return;
    unawaited(store.write(_encodePayload()));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
