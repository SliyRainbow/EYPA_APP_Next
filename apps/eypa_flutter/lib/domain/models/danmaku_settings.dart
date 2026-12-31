import 'resource.dart';

/// User-configurable danmaku display and client-side shield rules.
class DanmakuSettings {
  DanmakuSettings({
    double opacity = defaultOpacity,
    double speed = defaultSpeed,
    double fontSize = defaultFontSize,
    double displayArea = defaultDisplayArea,
    this.allowScroll = true,
    this.allowTop = true,
    this.allowBottom = true,
    Iterable<String> blockedKeywords = const [],
    Iterable<String> blockedRegexes = const [],
  }) : opacity = opacity.clamp(minOpacity, maxOpacity).toDouble(),
       speed = speed.clamp(minSpeed, maxSpeed).toDouble(),
       fontSize = fontSize.clamp(minFontSize, maxFontSize).toDouble(),
       displayArea = displayArea
           .clamp(minDisplayArea, maxDisplayArea)
           .toDouble(),
       blockedKeywords = List.unmodifiable(_normalizeKeywords(blockedKeywords)),
       blockedRegexes = List.unmodifiable(_normalizeRegexes(blockedRegexes));

  const DanmakuSettings.defaults()
    : opacity = defaultOpacity,
      speed = defaultSpeed,
      fontSize = defaultFontSize,
      displayArea = defaultDisplayArea,
      allowScroll = true,
      allowTop = true,
      allowBottom = true,
      blockedKeywords = const [],
      blockedRegexes = const [];

  static const double defaultOpacity = 0.9;
  static const double minOpacity = 0.2;
  static const double maxOpacity = 1.0;

  static const double defaultSpeed = 1.0;
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;

  static const double defaultFontSize = 13.5;
  static const double minFontSize = 10.0;
  static const double maxFontSize = 24.0;

  static const double defaultDisplayArea = 0.75;
  static const double minDisplayArea = 0.25;
  static const double maxDisplayArea = 1.0;

  static const double baseScrollDurationSec = 6.5;
  static const double pinnedDurationSec = 4.0;

  static const int maxKeywords = 50;
  static const int maxKeywordLength = 40;
  static const int maxRegexes = 20;
  static const int maxRegexLength = 64;

  static final RegExp _nestedQuantifierPattern = RegExp(
    r'\([^)]*[+*][^)]*\)[+*{]|([+*])\1',
  );

  static final Expando<DanmakuFilter> _filterCache = Expando<DanmakuFilter>(
    'DanmakuSettings.filter',
  );

  final double opacity;
  final double speed;
  final double fontSize;
  final double displayArea;
  final bool allowScroll;
  final bool allowTop;
  final bool allowBottom;
  final List<String> blockedKeywords;
  final List<String> blockedRegexes;

  /// Effective scroll duration in seconds derived from [speed].
  double get scrollDurationSec => baseScrollDurationSec / speed;

  static String? _validateRegexStructure(String pattern) {
    if (pattern.isEmpty) return '请输入正则表达式';
    if (pattern.length > maxRegexLength) {
      return '正则表达式长度不能超过 $maxRegexLength 个字符';
    }
    if (_nestedQuantifierPattern.hasMatch(pattern)) {
      return '正则表达式包含嵌套重复量词，可能影响性能';
    }
    return null;
  }

  /// Validates a user-entered regex pattern, returning a localized error message
  /// if invalid, overlong, or potentially catastrophic, or `null` if valid.
  static String? validateRegex(String rawPattern) {
    final pattern = rawPattern.trim();
    final structuralError = _validateRegexStructure(pattern);
    if (structuralError != null) return structuralError;
    try {
      RegExp(pattern, caseSensitive: false);
    } on FormatException {
      return '正则表达式语法无效';
    }
    return null;
  }

  static List<String> _normalizeKeywords(Iterable<String> raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final entry in raw) {
      final trimmed = entry.trim();
      if (trimmed.isEmpty || trimmed.length > maxKeywordLength) continue;
      final lower = trimmed.toLowerCase();
      if (seen.add(lower)) {
        result.add(trimmed);
        if (result.length >= maxKeywords) break;
      }
    }
    return result;
  }

  static List<String> _normalizeRegexes(Iterable<String> raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final entry in raw) {
      final trimmed = entry.trim();
      if (trimmed.isEmpty || validateRegex(trimmed) != null) continue;
      if (seen.add(trimmed)) {
        result.add(trimmed);
        if (result.length >= maxRegexes) break;
      }
    }
    return result;
  }

  DanmakuFilter compileFilter() => _filterCache[this] ??= DanmakuFilter._(this);

  bool shouldDisplay(VideoDanmakuItem item) =>
      compileFilter().shouldDisplay(item);

  DanmakuSettings copyWith({
    double? opacity,
    double? speed,
    double? fontSize,
    double? displayArea,
    bool? allowScroll,
    bool? allowTop,
    bool? allowBottom,
    Iterable<String>? blockedKeywords,
    Iterable<String>? blockedRegexes,
  }) => DanmakuSettings(
    opacity: opacity ?? this.opacity,
    speed: speed ?? this.speed,
    fontSize: fontSize ?? this.fontSize,
    displayArea: displayArea ?? this.displayArea,
    allowScroll: allowScroll ?? this.allowScroll,
    allowTop: allowTop ?? this.allowTop,
    allowBottom: allowBottom ?? this.allowBottom,
    blockedKeywords: blockedKeywords ?? this.blockedKeywords,
    blockedRegexes: blockedRegexes ?? this.blockedRegexes,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DanmakuSettings) return false;
    return opacity == other.opacity &&
        speed == other.speed &&
        fontSize == other.fontSize &&
        displayArea == other.displayArea &&
        allowScroll == other.allowScroll &&
        allowTop == other.allowTop &&
        allowBottom == other.allowBottom &&
        _listEquals(blockedKeywords, other.blockedKeywords) &&
        _listEquals(blockedRegexes, other.blockedRegexes);
  }

  @override
  int get hashCode => Object.hash(
    opacity,
    speed,
    fontSize,
    displayArea,
    allowScroll,
    allowTop,
    allowBottom,
    Object.hashAll(blockedKeywords),
    Object.hashAll(blockedRegexes),
  );

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Pre-compiled shield filter for fast per-frame danmaku matching.
class DanmakuFilter {
  DanmakuFilter._(DanmakuSettings settings)
    : allowScroll = settings.allowScroll,
      allowTop = settings.allowTop,
      allowBottom = settings.allowBottom,
      _lowerKeywords = settings.blockedKeywords
          .map((k) => k.toLowerCase())
          .toList(growable: false),
      _regexes = _compileRegexes(settings.blockedRegexes);

  final bool allowScroll;
  final bool allowTop;
  final bool allowBottom;
  final List<String> _lowerKeywords;
  final List<RegExp> _regexes;

  static List<RegExp> _compileRegexes(List<String> patterns) {
    final compiled = <RegExp>[];
    for (final rawPattern in patterns) {
      final pattern = rawPattern.trim();
      if (DanmakuSettings._validateRegexStructure(pattern) != null) continue;
      try {
        compiled.add(RegExp(pattern, caseSensitive: false));
      } on FormatException {
        // Guard against any malformed pattern slipping through persisted state.
      }
    }
    return List.unmodifiable(compiled);
  }

  bool allowsMode(int mode) => switch (mode) {
    1 => allowTop,
    2 => allowBottom,
    _ => allowScroll,
  };

  bool shouldDisplay(VideoDanmakuItem item) {
    if (!allowsMode(item.mode)) return false;
    if (_lowerKeywords.isEmpty && _regexes.isEmpty) return true;
    final text = item.text;
    if (_lowerKeywords.isNotEmpty) {
      final lower = text.toLowerCase();
      for (final keyword in _lowerKeywords) {
        if (lower.contains(keyword)) return false;
      }
    }
    for (final regex in _regexes) {
      if (regex.hasMatch(text)) return false;
    }
    return true;
  }
}
