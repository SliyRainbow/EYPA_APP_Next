/// Pagination is supplied by the backend adapter, never inferred by a view.
class PageSlice<T> {
  PageSlice(Iterable<T> items, this.hasMore) : items = List.unmodifiable(items);
  final List<T> items;
  final bool hasMore;
}
