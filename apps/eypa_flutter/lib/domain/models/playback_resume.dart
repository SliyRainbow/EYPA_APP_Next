/// Bounded LRU store of per-episode local playback resume timestamps.
///
/// Positions within the first [edgeThresholdSeconds] or final
/// [edgeThresholdSeconds] of an episode are ignored so finished or barely
/// started episodes open cleanly from the beginning.
class PlaybackResumeHistory {
  PlaybackResumeHistory({
    this.maxEntries = defaultMaxEntries,
    Map<String, int>? initialEntries,
  }) : assert(maxEntries > 0) {
    if (initialEntries != null) {
      for (final entry in initialEntries.entries) {
        final key = entry.key.trim();
        final seconds = entry.value;
        if (key.isEmpty || seconds < edgeThresholdSeconds) continue;
        _entries.remove(key);
        _entries[key] = seconds;
      }
      _trimToCap();
    }
  }

  static const int defaultMaxEntries = 200;
  static const int edgeThresholdSeconds = 5;

  final int maxEntries;
  final Map<String, int> _entries = <String, int>{};

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  /// Ordered from least-recently-used to most-recently-used.
  Map<String, int> get entries => Map<String, int>.unmodifiable(_entries);

  /// Returns a valid resume position for [key], or `null` if none is stored or
  /// if the stored position falls within the first or final 5 seconds.
  Duration? resolve(String key, {Duration? duration}) {
    final normalized = key.trim();
    if (normalized.isEmpty) return null;
    final seconds = _entries[normalized];
    if (seconds == null || seconds < edgeThresholdSeconds) return null;
    if (duration != null && duration > Duration.zero) {
      final totalSeconds = duration.inSeconds;
      if (totalSeconds <= edgeThresholdSeconds * 2 ||
          seconds >= totalSeconds - edgeThresholdSeconds) {
        return null;
      }
    }
    return Duration(seconds: seconds);
  }

  /// Records [position] for [key], updating LRU recency.
  ///
  /// Clears the stored entry if [position] is within the first or final 5s.
  /// Returns `true` if the underlying map changed.
  bool record(String key, Duration position, {Duration? duration}) {
    final normalized = key.trim();
    if (normalized.isEmpty) return false;
    final seconds = position.inSeconds;
    final withinStart = seconds < edgeThresholdSeconds;
    final withinEnd =
        duration != null &&
        duration > Duration.zero &&
        (duration.inSeconds <= edgeThresholdSeconds * 2 ||
            seconds >= duration.inSeconds - edgeThresholdSeconds);
    if (withinStart || withinEnd) {
      return _entries.remove(normalized) != null;
    }
    final existing = _entries[normalized];
    final wasMostRecent =
        _entries.isNotEmpty && _entries.keys.last == normalized;
    if (existing == seconds && wasMostRecent) return false;
    _entries.remove(normalized);
    _entries[normalized] = seconds;
    _trimToCap();
    return true;
  }

  bool remove(String key) => _entries.remove(key.trim()) != null;

  bool evictOldest() {
    if (_entries.isEmpty) return false;
    _entries.remove(_entries.keys.first);
    return true;
  }

  void clear() => _entries.clear();

  void _trimToCap() {
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }
}
