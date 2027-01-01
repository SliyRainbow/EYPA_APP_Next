import 'package:flutter/widgets.dart';

abstract class PlaybackAdapter extends ChangeNotifier {
  bool get initialized;
  bool get playing;
  bool get buffering;
  Duration get position;
  Duration get duration;
  Duration get bufferedPosition => Duration.zero;
  double get aspectRatio;
  double get playbackSpeed => 1.0;
  double get volume => 1.0;
  bool get looping => false;
  String? get currentSource => null;
  String? get error;

  bool get isAtTrackEnd {
    final dur = duration;
    final pos = position;
    return initialized &&
        error == null &&
        !looping &&
        dur >= const Duration(seconds: 1) &&
        pos >= dur - const Duration(milliseconds: 350) &&
        (!playing || pos >= dur);
  }

  bool get isBeforeCompletionResetWindow {
    final dur = duration;
    return dur > const Duration(seconds: 2) &&
        position < dur - const Duration(seconds: 2);
  }

  Future<void> open(String source);
  Future<void> play() async {
    if (!playing) await toggle();
  }

  Future<void> toggle();
  Future<void> seek(Duration position);
  Future<void> pause();
  Future<void> setPlaybackSpeed(double speed) async {}
  Future<void> setVolume(double volume) async {}
  Future<void> setLooping(bool loop) async {}
  Widget surface();
}
