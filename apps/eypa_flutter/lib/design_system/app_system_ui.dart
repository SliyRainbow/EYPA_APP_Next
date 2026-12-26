import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Backgrounds are painted by Flutter beneath transparent system bars.
/// SafeArea still keeps controls clear of gestures, cutouts and the keyboard.
abstract final class AppSystemUi {
  static SystemUiOverlayStyle style(
    Brightness brightness, {
    bool video = false,
  }) {
    final dark = brightness == Brightness.dark;
    return (video || dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarContrastEnforced: false,
        );
  }
}
