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
