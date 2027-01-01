import '../../app/app_settings.dart';
import '../../platform/playback/playback_adapter.dart';

/// Action to perform when a music track reaches completion.
enum MusicTrackCompletionAction { none, next, wrapToFirst, restartCurrent }

/// Resolves the completion action for a finished music track given the active
/// [repeatMode], [autoPlayNext] setting, and queue navigation capabilities.
MusicTrackCompletionAction resolveMusicTrackCompletionAction({
  required MusicRepeatMode repeatMode,
  required bool autoPlayNext,
  required bool hasNext,
  required bool canWrapToFirst,
  bool hasTracks = true,
}) {
  switch (repeatMode) {
    case MusicRepeatMode.one:
      return MusicTrackCompletionAction.none;
    case MusicRepeatMode.all:
      if (!hasTracks) return MusicTrackCompletionAction.none;
      if (hasNext) return MusicTrackCompletionAction.next;
      if (canWrapToFirst) return MusicTrackCompletionAction.wrapToFirst;
      return MusicTrackCompletionAction.restartCurrent;
    case MusicRepeatMode.off:
      if (!autoPlayNext || !hasNext) return MusicTrackCompletionAction.none;
      return MusicTrackCompletionAction.next;
  }
}

/// Returns whether [player] has reached track completion and would need to
/// seek back to [Duration.zero] before restarting playback.
bool shouldRestartTrackFromZero(PlaybackAdapter player) => player.isAtTrackEnd;

/// Seeks [player] back to [Duration.zero] and resumes playback when the caller
/// is still active ([isStillActive]) and the player is ready to play.
///
/// Returns `true` if `player.play()` was invoked, or `false` if the restart
/// was aborted or playback was already active.
Future<bool> restartMusicTrack(
  PlaybackAdapter player, {
  required bool Function() isStillActive,
}) async {
  await player.seek(Duration.zero);
  if (!isStillActive()) return false;
  if (player.initialized && player.error == null && !player.playing) {
    await player.play();
    return true;
  }
  return false;
}

/// Tracks per-revision completion triggers and reset-window clearing so rapid
/// end-of-track listener notifications do not double-advance or double-restart.
class MusicTrackCompletionTracker {
  int _completedRevision = -1;

  int get completedRevision => _completedRevision;

  /// Clears the completed revision guard (for example on track change or stop).
  void reset() {
    _completedRevision = -1;
  }

  /// Evaluates [player] against [revision] and returns the completion action
  /// to perform, or [MusicTrackCompletionAction.none] when no action should
  /// be taken.
  MusicTrackCompletionAction check(
    PlaybackAdapter player, {
    required int revision,
    required MusicRepeatMode repeatMode,
    required bool autoPlayNext,
    required bool hasNext,
    required bool canWrapToFirst,
    bool hasTracks = true,
  }) {
    if (!shouldRestartTrackFromZero(player)) {
      if (player.isBeforeCompletionResetWindow) {
        _completedRevision = -1;
      }
      return MusicTrackCompletionAction.none;
    }

    if (_completedRevision == revision) {
      return MusicTrackCompletionAction.none;
    }

    final action = resolveMusicTrackCompletionAction(
      repeatMode: repeatMode,
      autoPlayNext: autoPlayNext,
      hasNext: hasNext,
      canWrapToFirst: canWrapToFirst,
      hasTracks: hasTracks,
    );
    if (action == MusicTrackCompletionAction.none) {
      return MusicTrackCompletionAction.none;
    }

    _completedRevision = revision;
    return action;
  }
}
