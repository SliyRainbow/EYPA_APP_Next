import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../../domain/models/page_slice.dart';
import '../utils/error_formatter.dart';

/// Coalesces page requests, discards stale responses, and keeps successful rows
/// on refresh failures. A new filter/identity can explicitly discard old rows.
class PagedListViewModel<T> extends ChangeNotifier {
  PagedListViewModel(this.fetch, this.identity);
  final Future<PageSlice<T>> Function(int page) fetch;
  final Object Function(T item) identity;
  final List<T> _items = [];
  final Set<Object> _ids = {};
  late final List<T> _readOnlyItems = UnmodifiableListView(_items);
  List<T> get items => _readOnlyItems;
  bool loading = false, hasMore = true, _disposed = false;
  String? error;
  int _page = 1, _revision = 0, _pagesWithoutNewItems = 0;
  Future<void>? _pending;
  bool _replacing = false;
  bool get started => loading || _page > 1 || error != null;
  bool get refreshing => loading && _replacing;

  /// Pause automatic requests on failure or repeated pages without progress.
  /// Manual continuation remains available, without claiming the feed is over.
  bool get canLoadNextAutomatically =>
      !loading && hasMore && error == null && _pagesWithoutNewItems < 2;

  void reset() {
    if (_disposed) return;
    _revision++;
    _page = 1;
    _pending = null;
    _replacing = false;
    _items.clear();
    _ids.clear();
    _pagesWithoutNewItems = 0;
    loading = false;
    hasMore = true;
    error = null;
    notifyListeners();
  }

  Future<void> refresh({bool discard = false}) {
    if (_disposed) return Future.value();
    _revision++;
    _page = 1;
    _replacing = true;
    hasMore = true;
    loading = false;
    _pending = null;
    _pagesWithoutNewItems = 0;
    if (discard) {
      _items.clear();
      _ids.clear();
    }
    return loadNext();
  }

  Future<void> loadNext() {
    if (_disposed || !hasMore) return Future.value();
    if (loading) return _pending ?? Future.value();
    final revision = _revision;
    loading = true;
    error = null;
    notifyListeners();
    return _pending = _load(revision);
  }

  Future<void> _load(int revision) async {
    try {
      final result = await fetch(_page);
      if (_disposed || revision != _revision) return;
      if (_replacing) {
        _items.clear();
        _ids.clear();
      }
      final previousLength = _items.length;
      _items.addAll(result.items.where((item) => _ids.add(identity(item))));
      _pagesWithoutNewItems = _items.length == previousLength
          ? _pagesWithoutNewItems + 1
          : 0;
      _replacing = false;
      hasMore = result.hasMore;
      _page++;
    } catch (exception) {
      if (!_disposed && revision == _revision) {
        error = formatUserError(exception, fallback: '加载失败，请稍后重试');
      }
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        _pending = null;
        notifyListeners();
      }
    }
  }

  void replaceItem(T item) {
    if (_disposed) return;
    final at = _items.indexWhere(
      (existing) => identity(existing) == identity(item),
    );
    if (at >= 0) {
      _items[at] = item;
      notifyListeners();
    }
  }

  /// Update row state without resetting pagination or scroll position.
  void updateItems(T Function(T item) update) {
    if (_disposed) return;
    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final previous = _items[i], next = update(_items[i]);
      assert(identity(previous) == identity(next));
      if (!identical(previous, next)) {
        _items[i] = next;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  bool containsId(Object id) => _ids.contains(id);

  void prepend(T item, {Comparator<T>? compare}) {
    if (_disposed) return;
    final id = identity(item);
    final isNew = _ids.add(id);
    if (!isNew) {
      _items.removeWhere((existing) => identity(existing) == id);
    }
    if (compare == null || _items.isEmpty || compare(item, _items.first) <= 0) {
      _items.insert(0, item);
    } else {
      _insertSorted(item, compare);
    }
    notifyListeners();
  }

  void _insertSorted(T item, Comparator<T> compare) {
    var low = 0;
    var high = _items.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (compare(item, _items[mid]) < 0) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    _items.insert(low, item);
  }

  void remove(Object id) {
    if (_disposed) return;
    _items.removeWhere((item) => identity(item) == id);
    _ids.remove(id);
    notifyListeners();
  }

  void restoreItems(List<({int index, T item})> entries) {
    if (_disposed || entries.isEmpty) return;
    final sorted = [...entries]..sort((a, b) => a.index.compareTo(b.index));
    var changed = false;
    for (final entry in sorted) {
      final id = identity(entry.item);
      if (_ids.add(id)) {
        final clamped = entry.index.clamp(0, _items.length);
        _items.insert(clamped, entry.item);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}
