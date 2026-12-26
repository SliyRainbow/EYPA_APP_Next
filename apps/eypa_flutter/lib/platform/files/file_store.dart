import 'dart:typed_data';

abstract interface class FileStore {
  Future<WritableDocument?> create(String suggestedName);
}

abstract interface class WritableDocument {
  Future<void> write(Uint8List bytes);
  Future<void> finish();
  Future<void> abort();
}
