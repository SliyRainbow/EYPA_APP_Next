import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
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

  group('error formatting', () {
    test(
      'maps TimeoutException to friendly Chinese fallback message',
      () async {
        final model = PagedListViewModel<int>(
          (_) => Future<PageSlice<int>>.error(
            TimeoutException('request timed out'),
          ),
          (item) => item,
        );
        addTearDown(model.dispose);

        await model.loadNext();

        expect(model.error, '加载失败，请稍后重试');
        expect(model.error, isNot(contains('TimeoutException')));
        expect(model.loading, isFalse);
      },
    );

    test('maps FormatException to friendly Chinese fallback message', () async {
      final model = PagedListViewModel<int>(
        (_) => Future<PageSlice<int>>.error(
          const FormatException('Unexpected character'),
        ),
        (item) => item,
      );
      addTearDown(model.dispose);

      await model.loadNext();

      expect(model.error, '加载失败，请稍后重试');
      expect(model.error, isNot(contains('FormatException')));
      expect(model.loading, isFalse);
    });

    test('preserves localized ApiException message', () async {
      final model = PagedListViewModel<int>(
        (_) => Future<PageSlice<int>>.error(const ApiException('服务暂时不可用')),
        (item) => item,
      );
      addTearDown(model.dispose);

      await model.loadNext();

      expect(model.error, '服务暂时不可用');
      expect(model.loading, isFalse);
    });
  });
}
