import 'dart:async';

import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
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
}
