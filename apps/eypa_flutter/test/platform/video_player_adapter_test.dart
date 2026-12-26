import 'dart:async';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/platform/playback/playback_source.dart';
import 'package:eypa/platform/playback/video_player_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/media_fixture.dart';

class PendingTransport implements MediaTransport {
  final ready = Completer<PlaybackSource>();
  @override
  Future<PlaybackSource> open(String source) => ready.future;
  @override
  Future<void> close() async {}
}

class TestSource implements PlaybackSource {
  bool closed = false;
  @override
  Uri get uri => Uri.parse('https://media.example/video.mp4');
  @override
  Future<void> close() async => closed = true;
}

void main() {
  test('failed preparation always resumes background image work', () async {
    final fixture = MediaFixture();
    final transport = PendingTransport();
    var resumed = 0;
    final player = VideoPlayerAdapter(
      transport,
      fixture.session,
      deferBackgroundLoads: () =>
          () => resumed++,
    );
    final opening = player.open(MediaFixture.source);
    await pumpEventQueue();
    transport.ready.completeError(const ApiException('Unavailable'));
    await opening;
    expect(player.error, 'Unavailable');
    expect(resumed, 1);
    player.dispose();
    expect(resumed, 1);
    fixture.dispose();
  });

  test(
    'leaving during authorization resumes images and closes a late source',
    () async {
      final fixture = MediaFixture();
      final transport = PendingTransport();
      final resume = fixture.access.deferImageLoads();
      final player = VideoPlayerAdapter(
        transport,
        fixture.session,
        deferBackgroundLoads: () => resume,
      );
      final opening = player.open(MediaFixture.source);
      await pumpEventQueue();
      player.dispose();
      // Dispose releases priority immediately, without waiting for authorization.
      expect(
        await fixture.access.imageBytes(
          'https://media.example/uploads/cover.png',
        ),
        [1, 2, 3],
      );
      final source = TestSource();
      transport.ready.complete(source);
      await opening;
      expect(source.closed, isTrue);
      fixture.dispose();
    },
  );
}
