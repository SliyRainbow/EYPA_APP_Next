import 'dart:math' as math;

/// Manages a deterministic-testable Fisher-Yates shuffled playback queue.
///
/// When shuffle is enabled on a queue with at least 2 tracks, [order] holds a
/// permutation of `0..trackCount - 1` and [cursor] tracks the active position
/// inside [order] so previous/next navigation preserves shuffled history.
///
/// When shuffle is disabled or the queue has fewer than 2 tracks, navigation
/// falls back to sequential stepping (or no-op for empty/single-track queues).
class MusicShuffleQueue {
  MusicShuffleQueue({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;
  int _trackCount = 0;
  bool _enabled = false;
  List<int> _order = const [];
  int _cursor = 0;

  bool get enabled => _enabled;
  int get trackCount => _trackCount;
  List<int> get order => _order;
  int get cursor => _cursor;
  bool get isActive =>
      _enabled && _trackCount >= 2 && _order.length == _trackCount;

  /// Synchronizes queue length, active track index, and shuffle flag.
  ///
  /// - Turning shuffle on with `trackCount >= 2` builds a Fisher-Yates order
  ///   with [activeIndex] pinned at position `0` and [cursor] set to `0`.
  /// - Turning shuffle off or having fewer than 2 tracks clears the shuffled
  ///   order without throwing.
  /// - Changing [activeIndex] while already active syncs [cursor] to the
  ///   chosen track inside the existing [order].
  /// - Changing [trackCount] while active rebuilds [order] cleanly.
  void sync({
    required int trackCount,
    required int activeIndex,
    required bool enabled,
  }) {
    if (trackCount <= 0) {
      _trackCount = 0;
      _enabled = enabled;
      _order = const [];
      _cursor = 0;
      return;
    }

    final clampedActive = activeIndex.clamp(0, trackCount - 1);
    if (!enabled || trackCount < 2) {
      _trackCount = trackCount;
      _enabled = enabled;
      _order = const [];
      _cursor = 0;
      return;
    }

    final wasActiveSameLength =
        _enabled && _trackCount == trackCount && _order.length == trackCount;
    _trackCount = trackCount;
    _enabled = true;
    if (!wasActiveSameLength) {
      _order = _buildPinnedOrder(trackCount, clampedActive);
      _cursor = 0;
      return;
    }

    selectTrack(clampedActive);
  }

  /// Restores a handed-off shuffle order and cursor when valid for
  /// [trackCount] and [activeIndex]; otherwise falls back to [sync].
  void restore({
    required int trackCount,
    required bool enabled,
    required int activeIndex,
    List<int>? order,
    int? cursor,
  }) {
    if (trackCount <= 0) {
      _trackCount = 0;
      _enabled = enabled;
      _order = const [];
      _cursor = 0;
      return;
    }

    final clampedActive = activeIndex.clamp(0, trackCount - 1);
    if (!enabled || trackCount < 2) {
      _trackCount = trackCount;
      _enabled = enabled;
      _order = const [];
      _cursor = 0;
      return;
    }

    if (order != null &&
        _isValidOrder(order, trackCount) &&
        cursor != null &&
        cursor >= 0 &&
        cursor < trackCount &&
        order[cursor] == clampedActive) {
      _trackCount = trackCount;
      _enabled = true;
      _order = List<int>.unmodifiable(order);
      _cursor = cursor;
      return;
    }

    _trackCount = trackCount;
    _enabled = true;
    _order = _buildPinnedOrder(trackCount, clampedActive);
    _cursor = 0;
  }

  /// Rebuilds the shuffled order with [activeIndex] pinned at position `0`.
  void rebuild({required int trackCount, required int activeIndex}) {
    if (trackCount <= 0) {
      _trackCount = 0;
      _order = const [];
      _cursor = 0;
      return;
    }
    final clampedActive = activeIndex.clamp(0, trackCount - 1);
    _trackCount = trackCount;
    if (!_enabled || trackCount < 2) {
      _order = const [];
      _cursor = 0;
      return;
    }
    _order = _buildPinnedOrder(trackCount, clampedActive);
    _cursor = 0;
  }

  /// Syncs [cursor] to [trackIndex] when the user selects a track manually.
  void selectTrack(int trackIndex) {
    if (!isActive || trackIndex < 0 || trackIndex >= _trackCount) return;
    if (_cursor >= 0 &&
        _cursor < _order.length &&
        _order[_cursor] == trackIndex) {
      return;
    }
    final found = _order.indexOf(trackIndex);
    if (found >= 0) {
      _cursor = found;
    }
  }

  /// Clears all queue state.
  void reset() {
    _trackCount = 0;
    _enabled = false;
    _order = const [];
    _cursor = 0;
  }

  bool hasPrevious(int activeIndex) {
    if (_trackCount < 2) return false;
    if (isActive) {
      final pos = _resolveCursor(activeIndex);
      return pos > 0;
    }
    return activeIndex > 0;
  }

  bool hasNext(int activeIndex) {
    if (_trackCount < 2) return false;
    if (isActive) {
      final pos = _resolveCursor(activeIndex);
      return pos + 1 < _order.length;
    }
    return activeIndex + 1 < _trackCount;
  }

  /// Moves one step backward and returns the target track index, or `null`
  /// when already at the beginning or when the queue has fewer than 2 tracks.
  int? previous(int activeIndex) {
    if (_trackCount < 2) return null;
    if (isActive) {
      final pos = _resolveCursor(activeIndex);
      if (pos <= 0) return null;
      _cursor = pos - 1;
      return _order[_cursor];
    }
    return activeIndex > 0 ? activeIndex - 1 : null;
  }

  /// Moves one step forward and returns the target track index, or `null`
  /// when already at the end or when the queue has fewer than 2 tracks.
  int? next(int activeIndex) {
    if (_trackCount < 2) return null;
    if (isActive) {
      final pos = _resolveCursor(activeIndex);
      if (pos + 1 >= _order.length) return null;
      _cursor = pos + 1;
      return _order[_cursor];
    }
    return activeIndex + 1 < _trackCount ? activeIndex + 1 : null;
  }

  /// Wraps to the start of the next cycle for `repeat == all`.
  ///
  /// - When shuffle is active with at least 2 tracks, generates a fresh
  ///   Fisher-Yates order whose first track differs from [activeIndex],
  ///   resets [cursor] to `0`, and returns the new first track.
  /// - When shuffle is off with at least 2 tracks, returns `0`.
  /// - Returns `null` when fewer than 2 tracks exist.
  int? wrapForRepeatAll(int activeIndex) {
    if (_trackCount < 2) return null;
    if (isActive) {
      final clampedActive = activeIndex.clamp(0, _trackCount - 1);
      _order = _buildReshuffledOrder(_trackCount, avoidFirst: clampedActive);
      _cursor = 0;
      return _order[0];
    }
    return 0;
  }

  int _resolveCursor(int activeIndex) {
    if (_cursor >= 0 &&
        _cursor < _order.length &&
        _order[_cursor] == activeIndex) {
      return _cursor;
    }
    final found = _order.indexOf(activeIndex);
    if (found >= 0) {
      _cursor = found;
      return _cursor;
    }
    return _cursor.clamp(0, _order.length - 1);
  }

  List<int> _buildPinnedOrder(int trackCount, int activeIndex) {
    final rest = <int>[
      for (var i = 0; i < trackCount; i++)
        if (i != activeIndex) i,
    ];
    _fisherYates(rest);
    return List<int>.unmodifiable(<int>[activeIndex, ...rest]);
  }

  List<int> _buildReshuffledOrder(int trackCount, {required int avoidFirst}) {
    final nextOrder = List<int>.generate(trackCount, (i) => i);
    _fisherYates(nextOrder);
    if (trackCount >= 2 && nextOrder.first == avoidFirst) {
      final swapIndex = 1 + _random.nextInt(trackCount - 1);
      final tmp = nextOrder[0];
      nextOrder[0] = nextOrder[swapIndex];
      nextOrder[swapIndex] = tmp;
    }
    return List<int>.unmodifiable(nextOrder);
  }

  void _fisherYates(List<int> items) {
    for (var i = items.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }

  static bool _isValidOrder(List<int> order, int trackCount) {
    if (order.length != trackCount) return false;
    final seen = List<bool>.filled(trackCount, false);
    for (final index in order) {
      if (index < 0 || index >= trackCount || seen[index]) return false;
      seen[index] = true;
    }
    return true;
  }
}
