import 'dart:async';

import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/media_fixture.dart';

void main() {
  test(
    'playback cancels an active image response and resumes with fresh bytes',
    () async {
      final fixture = MediaFixture();
      var reads = 0, cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      final access = MediaAccessCoordinator(
        fixture.access.gateway,
        fixture.session,
        transport: MockClient.streaming((request, _) async {
          if (request.url.path.endsWith('/authorize')) {
            final scope = request.url.pathSegments[1];
            return http.StreamedResponse(
              const Stream.empty(),
              204,
              headers: {
                'set-cookie': 'lease=ok; Path=/v3/$scope/; Secure; HttpOnly',
              },
            );
          }
          reads++;
          return http.StreamedResponse(
            reads == 1 ? body.stream : Stream.value([7, 8]),
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
      final image = access.imageBytes(
        'https://media.example/uploads/cover.png',
      );
      await pumpEventQueue();
      body.add([1, 2]);
      await pumpEventQueue();
      final resume = access.deferImageLoads();
      body.add([3, 4]);
      await pumpEventQueue();
      expect(cancelled, isTrue);
      expect(reads, 1);
      resume();
      expect(await image, [7, 8]);
      expect(reads, 2);
      await body.close();
      access.dispose();
      fixture.dispose();
    },
  );

  test(
    'playback preparation defers images without blocking media grants',
    () async {
      final fixture = MediaFixture();
      final resumeFirst = fixture.access.deferImageLoads();
      final resumeSecond = fixture.access.deferImageLoads();
      final image = fixture.access.imageBytes(
        'https://media.example/uploads/cover.png',
      );
      await pumpEventQueue();
      expect(fixture.grants, 0);
      await fixture.access.authorize(MediaFixture.source);
      expect(fixture.grants, 1);
      resumeFirst();
      resumeFirst();
      await pumpEventQueue();
      expect(fixture.gets, 0);
      resumeSecond();
      expect(await image, [1, 2, 3]);
      expect(fixture.gets, 1);
      fixture.dispose();
    },
  );

  test(
    'disposing the coordinator releases deferred images with an error',
    () async {
      final fixture = MediaFixture();
      final resume = fixture.access.deferImageLoads();
      final image = fixture.access.imageBytes(
        'https://media.example/uploads/cover.png',
      );
      final failed = expectLater(
        image,
        throwsA(
          predicate<Object>((error) => error.toString().contains('登录状态已改变')),
        ),
      );
      fixture.dispose();
      resume();
      await failed;
      expect(fixture.grants, 0);
    },
  );

  test(
    'image downloads are bounded and duplicate queued work is coalesced',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxConcurrentLoads: 2,
      );
      final gates = <Completer<void>>[];
      var active = 0, peak = 0;
      fixture.getHandler = (_) async {
        active++;
        if (active > peak) peak = active;
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        active--;
        return http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'image/png'},
        );
      };
      final futures = [
        for (var i = 0; i < 4; i++)
          cache.load('https://media.example/uploads/image-$i.png'),
      ];
      final duplicate = cache.load('https://media.example/uploads/image-3.png');
      await pumpEventQueue();
      expect(gates, hasLength(2));
      gates[0].complete();
      await pumpEventQueue();
      expect(gates, hasLength(3));
      gates[1].complete();
      await pumpEventQueue();
      expect(gates, hasLength(4));
      gates[2].complete();
      gates[3].complete();
      final results = await Future.wait([...futures, duplicate]);
      expect(results.every((bytes) => bytes.length == 3), isTrue);
      expect(peak, 2);
      expect(fixture.gets, 4);
      cache.dispose();
      fixture.dispose();
    },
  );

  test(
    'logout discards queued images before they request authorization',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxConcurrentLoads: 1,
      );
      final gate = Completer<void>();
      fixture.getHandler = (_) async {
        await gate.future;
        return http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        );
      };
      final first = cache.load('https://media.example/uploads/first.png');
      final firstError = expectLater(
        first,
        throwsA(
          predicate<Object>((error) => error.toString().contains('登录状态已改变')),
        ),
      );
      final queued = cache.load('https://media.example/uploads/queued.png');
      final queuedError = expectLater(
        queued,
        throwsA(isA<ImageRequestCancelled>()),
      );
      await pumpEventQueue();
      expect(fixture.gets, 1);
      expect(fixture.grants, 1);
      await fixture.session.logout();
      gate.complete();
      await Future.wait([firstError, queuedError]);
      expect(fixture.grants, 1);
      expect(fixture.gets, 1);
      cache.dispose();
      fixture.dispose();
    },
  );

  test(
    'dequeues strictly by priority tier with FIFO order within each tier',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxConcurrentLoads: 1,
      );
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      final gates = <Completer<void>>[];
      fixture.getHandler = (_) async {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        return http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        );
      };

      final activeRef = cache.watch('https://media.example/active.png');
      final activeFuture = activeRef.loadBytes();
      await pumpEventQueue();

      final bg1 = cache.watch(
        'https://media.example/bg-1.png',
        priority: ImageLoadPriority.background,
      );
      final normal1 = cache.watch(
        'https://media.example/normal-1.png',
        priority: ImageLoadPriority.normal,
      );
      final fg1 = cache.watch(
        'https://media.example/fg-1.png',
        priority: ImageLoadPriority.foreground,
      );
      final bg2 = cache.watch(
        'https://media.example/bg-2.png',
        priority: ImageLoadPriority.background,
      );
      final normal2 = cache.watch(
        'https://media.example/normal-2.png',
        priority: ImageLoadPriority.normal,
      );
      final fg2 = cache.watch(
        'https://media.example/fg-2.png',
        priority: ImageLoadPriority.foreground,
      );

      final pending = <Future<Object>>[
        activeFuture,
        bg1.loadBytes(),
        normal1.loadBytes(),
        fg1.loadBytes(),
        bg2.loadBytes(),
        normal2.loadBytes(),
        fg2.loadBytes(),
      ];
      expect(cache.queuedLoads, 6);

      for (var i = 0; i < 7; i++) {
        await pumpEventQueue();
        expect(gates.length, i + 1);
        gates[i].complete();
      }
      await Future.wait(pending);

      expect(fixture.edgeRequests.map((req) => req.url.path).toList(), [
        '/active.png',
        '/fg-1.png',
        '/fg-2.png',
        '/normal-1.png',
        '/normal-2.png',
        '/bg-1.png',
        '/bg-2.png',
      ]);
      expect(cache.queuedLoads, 0);

      for (final ref in [activeRef, bg1, normal1, fg1, bg2, normal2, fg2]) {
        ref.release();
      }
    },
  );

  test(
    'dynamic reprioritization moves queued entries across buckets including when highest-priority watcher unmounts',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxConcurrentLoads: 1,
      );
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      final gates = <Completer<void>>[];
      fixture.getHandler = (_) async {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        return http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        );
      };

      final activeRef = cache.watch('https://media.example/active.png');
      final activeFuture = activeRef.loadBytes();
      await pumpEventQueue();

      final promotedRef = cache.watch(
        'https://media.example/promoted.png',
        priority: ImageLoadPriority.background,
      );
      final demotedRef = cache.watch(
        'https://media.example/demoted.png',
        priority: ImageLoadPriority.foreground,
      );
      final sharedLowRef = cache.watch(
        'https://media.example/shared.png',
        priority: ImageLoadPriority.background,
      );
      final normalRef = cache.watch(
        'https://media.example/normal.png',
        priority: ImageLoadPriority.normal,
      );

      final pending = <Future<Object>>[
        activeFuture,
        promotedRef.loadBytes(),
        demotedRef.loadBytes(),
        sharedLowRef.loadBytes(),
        normalRef.loadBytes(),
      ];

      // Promote a background entry to foreground and demote a foreground entry to background.
      promotedRef.setPriority(ImageLoadPriority.foreground);
      demotedRef.setPriority(ImageLoadPriority.background);

      // Adding a foreground watcher promotes shared.png; releasing it must recompute back to background.
      final sharedHighRef = cache.watch(
        'https://media.example/shared.png',
        priority: ImageLoadPriority.foreground,
      );
      sharedHighRef.release();

      expect(cache.queuedLoads, 4);

      for (var i = 0; i < 5; i++) {
        await pumpEventQueue();
        expect(gates.length, i + 1);
        gates[i].complete();
      }
      await Future.wait(pending);

      expect(fixture.edgeRequests.map((req) => req.url.path).toList(), [
        '/active.png',
        '/promoted.png',
        '/normal.png',
        '/demoted.png',
        '/shared.png',
      ]);
      expect(cache.queuedLoads, 0);

      for (final ref in [
        activeRef,
        promotedRef,
        demotedRef,
        sharedLowRef,
        normalRef,
      ]) {
        ref.release();
      }
    },
  );

  test(
    'cancelling queued entries updates bucket counts and frees queue capacity',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxConcurrentLoads: 1,
        maxQueuedLoads: 2,
      );
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      final gates = <Completer<void>>[];
      fixture.getHandler = (_) async {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        return http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        );
      };

      final activeRef = cache.watch('https://media.example/active.png');
      final activeFuture = activeRef.loadBytes();
      await pumpEventQueue();

      final queuedFg = cache.watch(
        'https://media.example/queued-fg.png',
        priority: ImageLoadPriority.foreground,
      );
      final queuedBg = cache.watch(
        'https://media.example/queued-bg.png',
        priority: ImageLoadPriority.background,
      );
      final overflowRef = cache.watch(
        'https://media.example/overflow.png',
        priority: ImageLoadPriority.normal,
      );

      final fgFuture = queuedFg.loadBytes();
      final bgFuture = queuedBg.loadBytes();
      expect(cache.queuedLoads, 2);

      await expectLater(overflowRef.loadBytes(), throwsA(isA<ApiException>()));

      final fgCancelled = expectLater(
        fgFuture,
        throwsA(isA<ImageRequestCancelled>()),
      );
      queuedFg.release();
      await fgCancelled;
      expect(cache.queuedLoads, 1);

      // Capacity is freed immediately so overflowRef can now enqueue and preempt queuedBg.
      final replacementFuture = overflowRef.loadBytes();
      expect(cache.queuedLoads, 2);

      for (var i = 0; i < 3; i++) {
        await pumpEventQueue();
        expect(gates.length, i + 1);
        gates[i].complete();
      }
      await Future.wait([activeFuture, replacementFuture, bgFuture]);

      expect(fixture.edgeRequests.map((req) => req.url.path).toList(), [
        '/active.png',
        '/overflow.png',
        '/queued-bg.png',
      ]);
      expect(cache.queuedLoads, 0);

      activeRef.release();
      queuedBg.release();
      overflowRef.release();
    },
  );

  test(
    'evicts idle entries in LRU order at maxEntries and never evicts active or in-flight entries',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxEntries: 2,
        maxConcurrentLoads: 2,
      );
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });

      // Fill cache with two idle entries: a then b.
      final a1 = cache.watch('https://media.example/a.png');
      final aId = a1.identity;
      a1.release();

      final b1 = cache.watch('https://media.example/b.png');
      final bId = b1.identity;
      b1.release();

      // Re-watch and release a so b becomes the least-recently-idle entry.
      final a2 = cache.watch('https://media.example/a.png');
      expect(a2.identity, same(aId));
      a2.release();

      // Watching c evicts b, preserving a's identity.
      final c1 = cache.watch('https://media.example/c.png');
      final cId = c1.identity;
      c1.release();

      final a3 = cache.watch('https://media.example/a.png');
      expect(a3.identity, same(aId));
      a3.release();

      final b2 = cache.watch('https://media.example/b.png');
      expect(b2.identity, isNot(same(bId)));

      // Both a and b are now in cache (b is actively watched, a is idle).
      // Watching d must evict idle a (not watched b).
      final d1 = cache.watch('https://media.example/d.png');
      expect(
        () => cache.watch('https://media.example/e.png'),
        throwsA(isA<ApiException>()),
      );

      // Start an in-flight fetch on d and release its watcher before the fetch completes.
      final gate = Completer<void>();
      fixture.getHandler = (_) async {
        await gate.future;
        return http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'image/png'},
        );
      };
      final dLoad = d1.loadBytes();
      await pumpEventQueue();
      d1.release();

      // d still has an active job, so neither b nor d is idle.
      expect(
        () => cache.watch('https://media.example/e.png'),
        throwsA(isA<ApiException>()),
      );

      // Once d's fetch finishes, d becomes idle and can be evicted by e.
      gate.complete();
      await dLoad;
      await pumpEventQueue();

      final e1 = cache.watch('https://media.example/e.png');
      expect(e1.identity, isNot(same(cId)));
      b2.release();
      e1.release();
    },
  );
}
