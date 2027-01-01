import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestPlaybackAdapter extends PlaybackAdapter {
  _TestPlaybackAdapter({
    this.initialized = true,
    this.playing = false,
    this.looping = false,
    this.position = Duration.zero,
    this.duration = const Duration(seconds: 10),
    this.error,
  });

  @override
  bool initialized;

  @override
  bool playing;

  @override
  bool get buffering => false;

  @override
  Duration position;

  @override
  Duration duration;

  @override
  double get aspectRatio => 16 / 9;

  @override
  bool looping;

  @override
  String? error;

  @override
  Future<void> open(String source) async {}

  @override
  Future<void> toggle() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> pause() async {}

  @override
  Widget surface() => const SizedBox.shrink();
}

void main() {
  group('PlaybackAdapter.isAtTrackEnd', () {
    test('returns false when uninitialized, errored, or looping', () {
      final uninitialized = _TestPlaybackAdapter(
        initialized: false,
        position: const Duration(seconds: 10),
      );
      expect(uninitialized.isAtTrackEnd, isFalse);

      final errored = _TestPlaybackAdapter(
        error: 'decode error',
        position: const Duration(seconds: 10),
      );
      expect(errored.isAtTrackEnd, isFalse);

      final looping = _TestPlaybackAdapter(
        looping: true,
        position: const Duration(seconds: 10),
      );
      expect(looping.isAtTrackEnd, isFalse);
    });

    test('enforces minimum 1s duration threshold', () {
      final tooShort = _TestPlaybackAdapter(
        duration: const Duration(milliseconds: 999),
        position: const Duration(milliseconds: 999),
      );
      expect(tooShort.isAtTrackEnd, isFalse);

      final exactMinimum = _TestPlaybackAdapter(
        duration: const Duration(seconds: 1),
        position: const Duration(milliseconds: 650),
      );
      expect(exactMinimum.isAtTrackEnd, isTrue);
    });

    test('enforces 350ms end threshold and playing state', () {
      final beforeThreshold = _TestPlaybackAdapter(
        duration: const Duration(seconds: 10),
        position: const Duration(milliseconds: 9649),
        playing: false,
      );
      expect(beforeThreshold.isAtTrackEnd, isFalse);

      final atThresholdPaused = _TestPlaybackAdapter(
        duration: const Duration(seconds: 10),
        position: const Duration(milliseconds: 9650),
        playing: false,
      );
      expect(atThresholdPaused.isAtTrackEnd, isTrue);

      final atThresholdPlaying = _TestPlaybackAdapter(
        duration: const Duration(seconds: 10),
        position: const Duration(milliseconds: 9650),
        playing: true,
      );
      expect(atThresholdPlaying.isAtTrackEnd, isFalse);

      final atDurationPlaying = _TestPlaybackAdapter(
        duration: const Duration(seconds: 10),
        position: const Duration(seconds: 10),
        playing: true,
      );
      expect(atDurationPlaying.isAtTrackEnd, isTrue);

      final pastDurationPlaying = _TestPlaybackAdapter(
        duration: const Duration(seconds: 10),
        position: const Duration(milliseconds: 10100),
        playing: true,
      );
      expect(pastDurationPlaying.isAtTrackEnd, isTrue);
    });
  });

  group('PlaybackAdapter.isBeforeCompletionResetWindow', () {
    test(
      'requires duration greater than 2s and position before duration - 2s',
      () {
        final exactTwoSeconds = _TestPlaybackAdapter(
          duration: const Duration(seconds: 2),
          position: Duration.zero,
        );
        expect(exactTwoSeconds.isBeforeCompletionResetWindow, isFalse);

        final justOverTwoSeconds = _TestPlaybackAdapter(
          duration: const Duration(milliseconds: 2001),
          position: Duration.zero,
        );
        expect(justOverTwoSeconds.isBeforeCompletionResetWindow, isTrue);

        final beforeWindowBoundary = _TestPlaybackAdapter(
          duration: const Duration(seconds: 10),
          position: const Duration(milliseconds: 7999),
        );
        expect(beforeWindowBoundary.isBeforeCompletionResetWindow, isTrue);

        final atWindowBoundary = _TestPlaybackAdapter(
          duration: const Duration(seconds: 10),
          position: const Duration(seconds: 8),
        );
        expect(atWindowBoundary.isBeforeCompletionResetWindow, isFalse);
      },
    );
  });
}
