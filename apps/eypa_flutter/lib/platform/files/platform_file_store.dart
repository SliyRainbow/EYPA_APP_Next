import 'package:flutter/services.dart';
import 'file_store.dart';

class PlatformFileStore implements FileStore {
  static const _channel = MethodChannel('cn.eqmemory.eypa/files');
  @override
  Future<WritableDocument?> create(String suggestedName) async {
    final id = await _channel.invokeMethod<String>('create', {
      'name': suggestedName,
    });
    return id == null ? null : _PlatformDocument(id);
  }
}

class _PlatformDocument implements WritableDocument {
  _PlatformDocument(this.id);
  final String id;
  bool _closed = false;
  @override
  Future<void> write(Uint8List bytes) async {
    if (_closed || bytes.length > 64 * 1024) {
      throw StateError('Invalid document write');
    }
    await PlatformFileStore._channel.invokeMethod<void>('write', {
      'id': id,
      'bytes': bytes,
    });
  }

  @override
  Future<void> finish() async {
    if (_closed) return;
    await PlatformFileStore._channel.invokeMethod<void>('finish', {'id': id});
    _closed = true;
  }

  @override
  Future<void> abort() async {
    if (_closed) return;
    _closed = true;
    await PlatformFileStore._channel.invokeMethod<void>('abort', {'id': id});
  }
}
