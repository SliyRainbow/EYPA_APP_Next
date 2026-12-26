import 'package:eypa/core/paging/paged_list_view_model.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'repeated pages pause automatic loading while manual continuation can recover',
    () async {
      final pages = <int>[];
      final model = PagedListViewModel<int>((page) async {
        pages.add(page);
        return PageSlice(
          page < 4
              ? [1]
              : page == 4
              ? [2]
              : [],
          page < 5,
        );
      }, (item) => item);
      addTearDown(model.dispose);
      await model.loadNext();
      await model.loadNext();
      expect(model.canLoadNextAutomatically, isTrue);
      await model.loadNext();
      expect(model.items, [1]);
      expect(model.hasMore, isTrue);
      expect(model.canLoadNextAutomatically, isFalse);
      await model.loadNext();
      expect(model.items, [1, 2]);
      expect(model.canLoadNextAutomatically, isTrue);
      await model.loadNext();
      expect(model.hasMore, isFalse);
      await model.loadNext();
      expect(pages, [1, 2, 3, 4, 5]);
      await model.refresh();
      expect(model.items, [1]);
      expect(model.canLoadNextAutomatically, isTrue);
    },
  );

  test('identity index follows prepend, remove, reset and refresh', () async {
    final model = PagedListViewModel<int>(
      (page) async => PageSlice(page == 1 ? [1, 1, 2] : [2, 3], true),
      (item) => item,
    );
    addTearDown(model.dispose);
    await model.loadNext();
    expect(model.items, [1, 2]);
    model.prepend(1);
    model.remove(2);
    await model.loadNext();
    expect(model.items, [1, 2, 3]);
    await model.refresh();
    expect(model.items, [1, 2]);
    model.reset();
    expect(model.items, isEmpty);
    await model.loadNext();
    expect(model.items, [1, 2]);
  });
}
