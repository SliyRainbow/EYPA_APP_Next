import 'dart:async';

import 'package:eypa/app/app_settings.dart';
import 'package:eypa/features/playback/music_track_completion.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCompletionPlayer extends PlaybackAdapter {
  _FakeCompletionPlayer({
    this.initialized = true,
    this.playing = false,
    this.looping = false,
    this.position = Duration.zero,
    this.duration = const Duration(seconds: 10),
    this.error,
    this.onSeek,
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
  double get aspectRatio => 1;

  @override
  bool looping;

  @override
  String? error;

  final Future<void> Function(Duration target)? onSeek;
  final List<Duration> seeks = [];
  int playCalls = 0;

  @override
  Future<void> open(String source) async {}

  @override
  Future<void> play() async {
    playCalls++;
    playing = true;
  }

  @override
  Future<void> toggle() async {
    playing = !playing;
  }

  @override
  Future<void> seek(Duration target) async {
    seeks.add(target);
    position = target;
    if (onSeek != null) {
      await onSeek!(target);
    }
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Widget surface() => const SizedBox.shrink();
}

void main() {
  group('shouldRestartTrackFromZero', () {
    test('returns false for zero duration or durations under 1 second', () {
      final zeroDuration = _FakeCompletionPlayer(
        duration: Duration.zero,
        position: Duration.zero,
      );
      expect(shouldRestartTrackFromZero(zeroDuration), isFalse);

      final subSecond = _FakeCompletionPlayer(
        duration: const Duration(milliseconds: 999),
        position: const Duration(milliseconds: 999),
      );
      expect(shouldRestartTrackFromZero(subSecond), isFalse);
    });

    test('returns false when uninitialized, errored, or looping', () {
      final uninitialized = _FakeCompletionPlayer(
        initialized: false,
        position: const Duration(seconds: 10),
      );
      expect(shouldRestartTrackFromZero(uninitialized), isFalse);

      final errored = _FakeCompletionPlayer(
        error: 'codec error',
        position: const Duration(seconds: 10),
      );
      expect(shouldRestartTrackFromZero(errored), isFalse);

      final looping = _FakeCompletionPlayer(
        looping: true,
        position: const Duration(seconds: 10),
      );
      expect(shouldRestartTrackFromZero(looping), isFalse);
    });

    test(
      'handles near-end position edge cases for paused and playing states',
      () {
        final beforeThreshold = _FakeCompletionPlayer(
          duration: const Duration(seconds: 10),
          position: const Duration(milliseconds: 9649),
          playing: false,
        );
        expect(shouldRestartTrackFromZero(beforeThreshold), isFalse);

        final atThresholdPaused = _FakeCompletionPlayer(
          duration: const Duration(seconds: 10),
          position: const Duration(milliseconds: 9650),
          playing: false,
        );
        expect(shouldRestartTrackFromZero(atThresholdPaused), isTrue);

        final atThresholdPlaying = _FakeCompletionPlayer(
          duration: const Duration(seconds: 10),
          position: const Duration(milliseconds: 9650),
          playing: true,
        );
        expect(shouldRestartTrackFromZero(atThresholdPlaying), isFalse);

        final completedPlaying = _FakeCompletionPlayer(
          duration: const Duration(seconds: 10),
          position: const Duration(seconds: 10),
          playing: true,
        );
        expect(shouldRestartTrackFromZero(completedPlaying), isTrue);
      },
    );
  });

  group('resolveMusicTrackCompletionAction', () {
    test('repeatMode.one always returns none', () {
      expect(
        resolveMusicTrackCompletionAction(
          repeatMode: MusicRepeatMode.one,
          autoPlayNext: true,
          hasNext: true,
          canWrapToFirst: true,
        ),
        MusicTrackCompletionAction.none,
      );
    });

    test(
      'repeatMode.all prefers next, then wrapToFirst, then restartCurrent',
      () {
        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: false,
            hasNext: true,
            canWrapToFirst: true,
          ),
          MusicTrackCompletionAction.next,
        );

        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: false,
            hasNext: false,
            canWrapToFirst: true,
          ),
          MusicTrackCompletionAction.wrapToFirst,
        );

        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: false,
            hasNext: false,
            canWrapToFirst: false,
          ),
          MusicTrackCompletionAction.restartCurrent,
        );

        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.all,
            autoPlayNext: true,
            hasNext: false,
            canWrapToFirst: false,
            hasTracks: false,
          ),
          MusicTrackCompletionAction.none,
        );
      },
    );

    test(
      'repeatMode.off advances only when autoPlayNext and hasNext are true',
      () {
        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.off,
            autoPlayNext: false,
            hasNext: true,
            canWrapToFirst: true,
          ),
          MusicTrackCompletionAction.none,
        );

        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.off,
            autoPlayNext: true,
            hasNext: false,
            canWrapToFirst: true,
          ),
          MusicTrackCompletionAction.none,
        );

        expect(
          resolveMusicTrackCompletionAction(
            repeatMode: MusicRepeatMode.off,
            autoPlayNext: true,
            hasNext: true,
            canWrapToFirst: false,
          ),
          MusicTrackCompletionAction.next,
        );
      },
    );
  });

  group('MusicTrackCompletionTracker', () {
    test('deduplicates repeated end-of-track checks within same revision', () {
      final tracker = MusicTrackCompletionTracker();
      final player = _FakeCompletionPlayer(
        duration: const Duration(seconds: 30),
        position: const Duration(seconds: 30),
        playing: false,
      );

      expect(
        tracker.check(
          player,
          revision: 1,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: true,
          canWrapToFirst: true,
        ),
        MusicTrackCompletionAction.next,
      );
      expect(tracker.completedRevision, 1);

      // Duplicate notification on same revision is suppressed.
      expect(
        tracker.check(
          player,
          revision: 1,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: true,
          canWrapToFirst: true,
        ),
        MusicTrackCompletionAction.none,
      );

      // A new revision triggers cleanly.
      expect(
        tracker.check(
          player,
          revision: 2,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: false,
          canWrapToFirst: false,
        ),
        MusicTrackCompletionAction.restartCurrent,
      );
      expect(tracker.completedRevision, 2);
    });

    test('re-arms when position moves before the completion reset window', () {
      final tracker = MusicTrackCompletionTracker();
      final player = _FakeCompletionPlayer(
        duration: const Duration(seconds: 30),
        position: const Duration(seconds: 30),
        playing: false,
      );

      expect(
        tracker.check(
          player,
          revision: 1,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: false,
          canWrapToFirst: false,
        ),
        MusicTrackCompletionAction.restartCurrent,
      );
      expect(tracker.completedRevision, 1);

      // Inside reset window (within last 2s) does not clear completedRevision.
      player
        ..position = const Duration(seconds: 28)
        ..playing = true;
      expect(
        tracker.check(
          player,
          revision: 1,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: false,
          canWrapToFirst: false,
        ),
        MusicTrackCompletionAction.none,
      );
      expect(tracker.completedRevision, 1);

      // Before reset window (< duration - 2s) clears completedRevision.
      player.position = const Duration(seconds: 5);
      expect(
        tracker.check(
          player,
          revision: 1,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: false,
          canWrapToFirst: false,
        ),
        MusicTrackCompletionAction.none,
      );
      expect(tracker.completedRevision, -1);

      // Reaching end again on the same revision now triggers again.
      player
        ..position = const Duration(seconds: 30)
        ..playing = false;
      expect(
        tracker.check(
          player,
          revision: 1,
          repeatMode: MusicRepeatMode.all,
          autoPlayNext: false,
          hasNext: false,
          canWrapToFirst: false,
        ),
        MusicTrackCompletionAction.restartCurrent,
      );
    });

    test('does not lock revision when completion resolves to none', () {
      final tracker = MusicTrackCompletionTracker();
      final player = _FakeCompletionPlayer(
        duration: const Duration(seconds: 30),
        position: const Duration(seconds: 30),
        playing: false,
      );

      expect(
        tracker.check(
          player,
          revision: 3,
          repeatMode: MusicRepeatMode.off,
          autoPlayNext: false,
          hasNext: true,
          canWrapToFirst: true,
        ),
        MusicTrackCompletionAction.none,
      );
      expect(tracker.completedRevision, -1);

      // Enabling autoPlayNext while still at end can now trigger.
      expect(
        tracker.check(
          player,
          revision: 3,
          repeatMode: MusicRepeatMode.off,
          autoPlayNext: true,
          hasNext: true,
          canWrapToFirst: true,
        ),
        MusicTrackCompletionAction.next,
      );
      expect(tracker.completedRevision, 3);
    });
  });

  group('restartMusicTrack', () {
    test('seeks to Duration.zero and resumes when paused and active', () async {
      final player = _FakeCompletionPlayer(
        position: const Duration(seconds: 30),
        playing: false,
      );

      final restarted = await restartMusicTrack(
        player,
        isStillActive: () => true,
      );

      expect(restarted, isTrue);
      expect(player.seeks, [Duration.zero]);
      expect(player.position, Duration.zero);
      expect(player.playCalls, 1);
      expect(player.playing, isTrue);
    });

    test(
      'aborts play when caller becomes inactive during async seek',
      () async {
        final seekCompleter = Completer<void>();
        var active = true;
        final player = _FakeCompletionPlayer(
          position: const Duration(seconds: 30),
          playing: false,
          onSeek: (_) => seekCompleter.future,
        );

        final future = restartMusicTrack(player, isStillActive: () => active);
        active = false;
        seekCompleter.complete();

        final restarted = await future;
        expect(restarted, isFalse);
        expect(player.seeks, [Duration.zero]);
        expect(player.playCalls, 0);
        expect(player.playing, isFalse);
      },
    );

    test(
      'skips play when player is errored, uninitialized, or already playing',
      () async {
        final errored = _FakeCompletionPlayer(error: 'network', playing: false);
        expect(
          await restartMusicTrack(errored, isStillActive: () => true),
          isFalse,
        );
        expect(errored.seeks, [Duration.zero]);
        expect(errored.playCalls, 0);

        final uninitialized = _FakeCompletionPlayer(
          initialized: false,
          playing: false,
        );
        expect(
          await restartMusicTrack(uninitialized, isStillActive: () => true),
          isFalse,
        );
        expect(uninitialized.seeks, [Duration.zero]);
        expect(uninitialized.playCalls, 0);

        final alreadyPlaying = _FakeCompletionPlayer(playing: true);
        expect(
          await restartMusicTrack(alreadyPlaying, isStillActive: () => true),
          isFalse,
        );
        expect(alreadyPlaying.seeks, [Duration.zero]);
        expect(alreadyPlaying.playCalls, 0);
      },
    );
  });
}
