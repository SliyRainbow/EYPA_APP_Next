/// Bounded, deduplicated recent search query history (most recent first).
///
/// Queries are trimmed with internal whitespace collapsed. Blank or overly long
/// queries are ignored so local preference storage stays compact and clean.
class SearchHistory {
  SearchHistory({
    this.maxEntries = defaultMaxEntries,
    this.maxQueryLength = defaultMaxQueryLength,
    Iterable<String>? initialEntries,
  }) : assert(maxEntries > 0),
       assert(maxQueryLength > 0) {
    if (initialEntries != null) {
      final seen = <String>{};
      for (final raw in initialEntries) {
        final normalized = normalizeQuery(raw, maxLength: maxQueryLength);
        if (normalized == null) continue;
        final key = normalized.toLowerCase();
        if (!seen.add(key)) continue;
        _entries.add(normalized);
        if (_entries.length >= maxEntries) break;
      }
    }
  }

  static const int defaultMaxEntries = 10;
  static const int defaultMaxQueryLength = 60;
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  final int maxEntries;
  final int maxQueryLength;
  final List<String> _entries = <String>[];

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  /// Ordered from most-recent to oldest.
  List<String> get entries => List<String>.unmodifiable(_entries);

  /// Trims and collapses whitespace, returning `null` if blank or longer than
  /// [maxLength].
  static String? normalizeQuery(
    String raw, {
    int maxLength = defaultMaxQueryLength,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final collapsed = trimmed.replaceAll(_whitespacePattern, ' ');
    if (collapsed.isEmpty || collapsed.length > maxLength) return null;
    return collapsed;
  }

  /// Inserts or promotes [rawQuery] to the front of history.
  ///
  /// Returns `true` if the stored list changed.
  bool record(String rawQuery) {
    final normalized = normalizeQuery(rawQuery, maxLength: maxQueryLength);
    if (normalized == null) return false;
    final key = normalized.toLowerCase();
    if (_entries.isNotEmpty && _entries.first == normalized) {
      return false;
    }
    _entries.removeWhere((item) => item.toLowerCase() == key);
    _entries.insert(0, normalized);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    return true;
  }

  /// Removes [query] from history (case-insensitive after normalization).
  ///
  /// Returns `true` if an entry was removed.
  bool remove(String query) {
    final normalized = normalizeQuery(query, maxLength: maxQueryLength);
    if (normalized == null) return false;
    final key = normalized.toLowerCase();
    final before = _entries.length;
    _entries.removeWhere((item) => item.toLowerCase() == key);
    return _entries.length != before;
  }

  /// Clears all stored queries. Returns `true` if history was non-empty.
  bool clear() {
    if (_entries.isEmpty) return false;
    _entries.clear();
    return true;
  }
}
