import '../../core/network/api_client.dart';
import '../../domain/models/page_slice.dart';
import 'next_response.dart';

class NextCursorPager<T> {
  final _queries = <String, _CursorQuery<T>>{};

  Future<PageSlice<T>> page(
    String key,
    int page,
    Future<JsonMap> Function(String? cursor) fetch,
    T Function(JsonMap) decode, {
    String itemsKey = 'items',
  }) {
    var state = _queries.remove(key);
    if (page == 1 && state?.pending[1] == null) state = null;
    state ??= _CursorQuery<T>();
    _queries[key] = state;
    while (_queries.length > 16) {
      _queries.remove(_queries.keys.first);
    }
    final pending = state.pending[page];
    if (pending != null) return pending;
    if (!state.cursors.containsKey(page)) {
      return Future.error(const ApiException('列表已更新，请刷新后继续'));
    }
    final query = state;
    final operation = () async {
      final result = await fetch(query.cursors[page]);
      if (result['hasMore'] is! bool) {
        throw const ApiException('列表数据格式异常，请稍后重试');
      }
      final cursor = result['nextCursor'];
      if (result['hasMore'] == true &&
          (cursor == null || '$cursor'.isEmpty || '$cursor'.length > 256)) {
        throw const ApiException('未能获取下一页数据，请刷新重试');
      }
      if (identical(_queries[key], query) && result['hasMore'] == true) {
        query.cursors[page + 1] = '$cursor';
        while (query.cursors.length > 128) {
          query.cursors.remove(
            query.cursors.keys.firstWhere((value) => value != 1),
          );
        }
      }
      return PageSlice(
        objects(result[itemsKey]).map(decode),
        result['hasMore'] == true,
      );
    }();
    state.pending[page] = operation;
    return operation.whenComplete(() => query.pending.remove(page));
  }

  void clear() => _queries.clear();
}

class _CursorQuery<T> {
  final cursors = <int, String?>{1: null};
  final pending = <int, Future<PageSlice<T>>>{};
}
