import 'dart:async';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/media_fixture.dart';

void main() {
  test(
    'a queued image with no remaining consumers never reaches the network',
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
      final gate = Completer<void>();
      fixture.getHandler = (_) async {
        await gate.future;
        return http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        );
      };
      final first = cache.load('https://media.example/first.png');
      final abandoned = cache.watch('https://media.example/abandoned.png');
      final queued = abandoned.loadBytes();
      final checked = expectLater(
        queued,
        throwsA(isA<ImageRequestCancelled>()),
      );
      await pumpEventQueue();
      abandoned.release();
      gate.complete();
      await first;
      await checked;
      expect(fixture.gets, 1);
      expect(cache.queuedLoads, 0);
    },
  );
  test(
    'the current image takes priority over older speculative work',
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
      final first = cache.load('https://media.example/first.png');
      final speculative = cache.watch(
        'https://media.example/speculative.png',
        priority: ImageLoadPriority.background,
      );
      final current = cache.watch('https://media.example/current.png');
      final second = speculative.loadBytes(), third = current.loadBytes();
      current.setPriority(ImageLoadPriority.foreground);
      await pumpEventQueue();
      gates[0].complete();
      await first;
      await pumpEventQueue();
      expect(fixture.edgeRequests[1].url.path, '/current.png');
      gates[1].complete();
      await third;
      await pumpEventQueue();
      gates[2].complete();
      await second;
      speculative.release();
      current.release();
    },
  );
  test(
    'one consumer leaving does not cancel another consumer of the same image',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      final gate = Completer<void>();
      fixture.grantGate = gate.future;
      final first = cache.watch('https://media.example/shared.png'),
          second = cache.watch('https://media.example/shared.png');
      final a = first.loadBytes(), b = second.loadBytes();
      expect(identical(a, b), isTrue);
      first.release();
      gate.complete();
      expect(await a, [1, 2, 3]);
      expect(await b, [1, 2, 3]);
      expect(fixture.gets, 1);
      second.release();
    },
  );
  test(
    'decoded identities survive byte eviction but expire with authorization and identity',
    () async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(
        fixture.access,
        fixture.session,
        maxBytes: 3,
      );
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      final first = cache.watch('https://media.example/a.png');
      final identity = first.identity;
      await first.loadBytes();
      first.release();
      await cache.load('https://media.example/b.png');
      final warm = cache.watch('https://media.example/a.png');
      expect(warm.identity, same(identity));
      warm.release();
      expect(cache.encodedBytes, 3);
      fixture.elapsed = const Duration(minutes: 3);
      final expired = cache.watch('https://media.example/a.png');
      expect(expired.identity, isNot(same(identity)));
      expired.release();
      await fixture.session.login('second', 'fixture');
      final changed = cache.watch('https://media.example/a.png');
      expect(changed.identity, isNot(same(identity)));
      changed.release();
    },
  );
  test(
    'clearing a cache cannot revive old bytes or evade the active download bound',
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
      final old = cache.load('https://media.example/old.png');
      final checked = expectLater(old, throwsA(isA<ApiException>()));
      await pumpEventQueue();
      cache.clear();
      final current = cache.load('https://media.example/new.png');
      await pumpEventQueue();
      expect(gates, hasLength(1));
      gates[0].complete();
      await checked;
      await pumpEventQueue();
      expect(gates, hasLength(2));
      gates[1].complete();
      await current;
      expect(cache.encodedBytes, 1);
    },
  );
}
