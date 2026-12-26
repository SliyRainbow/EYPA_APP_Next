import 'package:flutter/services.dart';
import 'preferences_store.dart';

/// Persists non-sensitive display preferences via native platform preferences
/// (`SharedPreferences` on Android, `@kit.ArkData` `preferences` on HarmonyOS,
/// and `UserDefaults` on iOS), degrading gracefully in headless/web runners.
class PlatformPreferencesStore implements PreferencesStore {
  const PlatformPreferencesStore();

  static const _channel = MethodChannel('cn.eqmemory.eypa/preferences');

  @override
  Future<String?> read() async {
    try {
      return await _channel.invokeMethod<String>('read');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> write(String json) async {
    if (json.length > 16384) return;
    try {
      await _channel.invokeMethod<void>('write', {'json': json});
    } on MissingPluginException {
      // Non-native test/web preview hosts keep session-only preferences.
    } on PlatformException {
      // Non-critical preference write failures never block UI interaction.
    }
  }
}
