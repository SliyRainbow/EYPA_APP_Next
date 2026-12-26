import 'package:eypa/domain/models/page_slice.dart';
import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/features/discover/discover_view_model.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:flutter_test/flutter_test.dart';

class ControlledResources extends DemoResourceRepository {
  final calls = <Completer<List<Resource>>>[];
  final requests = <({int page, String? query, int? category, int? seed})>[];
  @override
  Future<PageSlice<Resource>> recommendations(int page, {required int seed}) =>
      _fetch(page, seed: seed);
  @override
  Future<PageSlice<Resource>> page(int page, {String? query, int? category}) =>
      _fetch(page, query: query, category: category);

  Future<PageSlice<Resource>> _fetch(
    int page, {
    String? query,
    int? category,
    int? seed,
  }) {
    final call = Completer<List<Resource>>();
    calls.add(call);
    requests.add((page: page, query: query, category: category, seed: seed));
    return call.future.then((items) => PageSlice(items, items.isNotEmpty));
  }
}

List<Resource> resources(int start, int count) => List.generate(
  count,
  (index) => Resource(
    id: start + index,
    title: 'Resource ${start + index}',
    cover: '',
    author: '',
    authorId: 1,
    avatar: '',
    kind: ResourceKind.article,
  ),
);

void main() {
  test(
    'concurrent pagination does not duplicate the request or rows',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh();
      final second = model.loadNext();
      expect(repository.calls, hasLength(1));
      repository.calls[0].complete(resources(1, 20));
      await first;
      await second;
      final next = model.loadNext();
      repository.calls[1].complete(resources(15, 20));
      await next;
      expect(model.items, hasLength(34));
      expect(model.items.map((v) => v.id).toSet(), hasLength(34));
    },
  );
  test('late search response cannot overwrite the current query', () async {
    final repository = ControlledResources();
    final model = DiscoverViewModel(repository);
    addTearDown(model.dispose);
    final old = model.refresh(query: 'old');
    final current = model.refresh(query: 'new');
    repository.calls[1].complete(resources(100, 2));
    await current;
    repository.calls[0].complete(resources(1, 20));
    await old;
    expect(model.items.map((v) => v.id), [100, 101]);
    expect(model.loading, isFalse);
  });
  test(
    'short search pages keep loading until the repository reports the end',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh(query: 'video');
      repository.calls[0].complete(resources(1, 10));
      await first;
      expect(model.hasMore, isTrue);
      final next = model.loadNext();
      repository.calls[1].complete(resources(11, 3));
      await next;
      expect(model.hasMore, isTrue);
      final end = model.loadNext();
      repository.calls[2].complete([]);
      await end;
      expect(model.hasMore, isFalse);
      expect(model.items, hasLength(13));
    },
  );
  test('failure retains loaded rows and can retry the same page', () async {
    final repository = ControlledResources();
    final model = DiscoverViewModel(repository);
    addTearDown(model.dispose);
    final first = model.refresh();
    repository.calls[0].complete(resources(1, 20));
    await first;
    final next = model.loadNext();
    repository.calls[1].completeError(StateError('offline'));
    await next;
    expect(model.items, hasLength(20));
    expect(model.error, contains('offline'));
    final retry = model.loadNext();
    repository.calls[2].complete(resources(21, 2));
    await retry;
    expect(model.items, hasLength(22));
    expect(model.error, isNull);
    expect(repository.requests.map((r) => r.page), [1, 2, 2]);
    expect(repository.requests.map((r) => r.seed).toSet(), hasLength(1));
  });

  test(
    'recommendations keep their seed across short pages and change it on refresh',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh();
      final seed = repository.requests.single.seed!;
      expect(seed, inInclusiveRange(1, 0x7fffffff));
      repository.calls[0].complete(resources(1, 19));
      await first;
      final next = model.loadNext();
      repository.calls[1].complete(resources(20, 17));
      await next;
      expect(model.items, hasLength(36));
      expect(repository.requests[1].seed, seed);
      final refresh = model.reload();
      expect(repository.requests.last.page, 1);
      expect(repository.requests.last.seed, isNot(seed));
      repository.calls[2].complete(resources(50, 3));
      await refresh;
      expect(model.items.map((r) => r.id), [50, 51, 52]);
    },
  );

  test(
    'categories and search use their own queries without a recommendation seed',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final category = model.refresh(category: 0);
      repository.calls[0].complete(resources(1, 17));
      await category;
      final next = model.loadNext();
      repository.calls[1].complete(resources(18, 15));
      await next;
      expect(repository.requests.take(2).map((r) => r.category), [0, 0]);
      expect(repository.requests.take(2).map((r) => r.page), [1, 2]);
      final search = model.refresh(query: '  video  ', category: 0);
      expect(model.items, isEmpty);
      expect(repository.requests.last.query, 'video');
      expect(repository.requests.last.category, 0);
      expect(repository.requests.every((r) => r.seed == null), isTrue);
      repository.calls[2].complete(resources(100, 2));
      await search;
      final recommended = model.refresh();
      expect(repository.requests.last.seed, isNotNull);
      expect(repository.requests.last.page, 1);
      repository.calls[3].complete(resources(200, 2));
      await recommended;
    },
  );

  test(
    'refresh invalidates an in-flight recommendation page and retries the new seed',
    () async {
      final repository = ControlledResources();
      final model = DiscoverViewModel(repository);
      addTearDown(model.dispose);
      final first = model.refresh();
      repository.calls[0].complete(resources(1, 19));
      await first;
      final oldPage = model.loadNext();
      final refresh = model.reload();
      final seed = repository.requests.last.seed;
      repository.calls[2].completeError(StateError('offline'));
      await refresh;
      repository.calls[1].complete(resources(20, 17));
      await oldPage;
      expect(model.items, hasLength(19));
      expect(model.canLoadNextAutomatically, isFalse);
      final retry = model.loadNext();
      expect(repository.requests.last.page, 1);
      expect(repository.requests.last.seed, seed);
      repository.calls[3].complete(resources(100, 3));
      await retry;
      expect(model.items.map((r) => r.id), [100, 101, 102]);
      expect(model.canLoadNextAutomatically, isTrue);
    },
  );
  test('disposing during a query prevents notifications', () async {
    final repository = ControlledResources();
    final model = DiscoverViewModel(repository);
    final pending = model.refresh();
    model.dispose();
    repository.calls[0].complete(resources(1, 1));
    await pending;
  });
}
