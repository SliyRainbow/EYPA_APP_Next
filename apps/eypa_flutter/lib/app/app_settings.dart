import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../domain/models/danmaku_settings.dart';
import '../domain/models/playback_resume.dart';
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

  static const int _maxPayloadBytes = 16000;

  final PreferencesStore? _store;
  ThemeMode _themeMode = ThemeMode.system;
  double _readerFontSize = 17;
  double _readerLineHeight = 1.75;
  ReaderPaperPreset _readerPaper = ReaderPaperPreset.followTheme;
  bool _defaultDanmakuEnabled = true;
  bool _autoPlayVideo = false;
  bool _autoPlayNextEpisode = false;
  DanmakuSettings _danmakuSettings = const DanmakuSettings.defaults();
  PlaybackResumeHistory _resumeHistory = PlaybackResumeHistory();
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode;
  double get readerFontSize => _readerFontSize;
  double get readerLineHeight => _readerLineHeight;
  ReaderPaperPreset get readerPaper => _readerPaper;
  bool get defaultDanmakuEnabled => _defaultDanmakuEnabled;
  bool get autoPlayVideo => _autoPlayVideo;
  bool get autoPlayNextEpisode => _autoPlayNextEpisode;
  DanmakuSettings get danmakuSettings => _danmakuSettings;

  Duration? resumePositionFor(String key, {Duration? duration}) =>
      _resumeHistory.resolve(key, duration: duration);

  void saveResumePosition(String key, Duration position, {Duration? duration}) {
    if (_disposed) return;
    if (!_resumeHistory.record(key, position, duration: duration)) return;
    _persist();
  }

  void clearResumePosition(String key) {
    if (_disposed) return;
    if (!_resumeHistory.remove(key)) return;
    _persist();
  }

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
      final autoPlayNext = decoded['autoPlayNextEpisode'];
      if (autoPlayNext is bool && autoPlayNext != _autoPlayNextEpisode) {
        _autoPlayNextEpisode = autoPlayNext;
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
      if (changed) notifyListeners();
    } on FormatException {
      // Ignore malformed historical local preference payload.
    }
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

  void setAutoPlayNextEpisode(bool value) {
    if (_autoPlayNextEpisode == value) return;
    _autoPlayNextEpisode = value;
    _notifyAndPersist();
  }

  void setDanmakuSettings(DanmakuSettings value) {
    if (_danmakuSettings == value) return;
    _danmakuSettings = value;
    _notifyAndPersist();
  }

  void _notifyAndPersist() {
    if (_disposed) return;
    notifyListeners();
    _persist();
  }

  void _persist() {
    final store = _store;
    if (_disposed || store == null) return;
    String encodePayload() => jsonEncode({
      'themeMode': _themeMode.name,
      'readerFontSize': _readerFontSize,
      'readerLineHeight': _readerLineHeight,
      'readerPaper': _readerPaper.name,
      'defaultDanmakuEnabled': _defaultDanmakuEnabled,
      'autoPlayVideo': _autoPlayVideo,
      'autoPlayNextEpisode': _autoPlayNextEpisode,
      'danmakuSettings': _encodeDanmakuSettings(_danmakuSettings),
      if (!_resumeHistory.isEmpty) 'playbackResume': _resumeHistory.entries,
    });
    var payload = encodePayload();
    while (payload.length > _maxPayloadBytes && _resumeHistory.evictOldest()) {
      payload = encodePayload();
    }
    unawaited(store.write(payload));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
