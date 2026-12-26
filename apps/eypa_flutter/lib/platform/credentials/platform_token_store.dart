import 'package:eypa/platform/credentials/token_store.dart';
import 'package:flutter/services.dart';

/// All hosts implement this secure-storage channel without plaintext fallback.
class PlatformTokenStore implements TokenStore {
  static const _channel = MethodChannel('cn.eqmemory.eypa/credentials');
  @override
  Future<String?> read() => _channel.invokeMethod<String>('read');
  @override
  Future<void> write(String token) =>
      _channel.invokeMethod<void>('write', {'token': token});
  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}
