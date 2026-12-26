/// Platform-independent key-value store for non-sensitive UI preferences
/// (theme mode and literature reader typography).
///
/// Account credentials MUST never be stored here; they remain exclusively in
/// [TokenStore].
abstract interface class PreferencesStore {
  Future<String?> read();
  Future<void> write(String json);
}

class MemoryPreferencesStore implements PreferencesStore {
  MemoryPreferencesStore([this._value]);

  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String json) async {
    _value = json;
  }
}
