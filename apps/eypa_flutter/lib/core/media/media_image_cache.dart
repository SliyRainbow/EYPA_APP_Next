import 'dart:async';
import 'package:flutter/foundation.dart';
import '../auth/session.dart';
import '../network/api_client.dart';
import 'media_access_coordinator.dart';

enum ImageLoadPriority { background, normal, foreground }

/// Opaque painting-cache identity. Contains no URL, credential or media grant.
class MediaImageKey {
  MediaImageKey._();
  @override
  String toString() => 'MediaImageKey';
}

class ImageRequestCancelled implements Exception {
  const ImageRequestCancelled();
}

class MediaImageReference {
  MediaImageReference._(this._cache, this._entry, this._token);
  final MediaImageCache _cache;
  final _ImageEntry _entry;
  final Object _token;
  bool _released = false;
  MediaImageKey get identity => _entry.identity;
  Future<Uint8List> loadBytes() => _cache._request(_entry);
  void invalidate() {
    _entry.failed = true;
    _cache._removeBytes(_entry);
  }

  void setPriority(ImageLoadPriority priority) {
    if (_released) return;
    _entry.watchers[_token] = priority;
    _cache._drainQueue();
  }

  void release() {
    if (_released) return;
    _released = true;
    _entry.watchers.remove(_token);
    if (_entry.watchers.isEmpty) _cache._cancelQueued(_entry);
  }
}

/// Bounded compressed LRU plus stable, authorization-scoped decoded identities.
/// Watches do not fetch: a warm Flutter image stream can be reused directly.
class MediaImageCache {
  MediaImageCache(
    this.access,
    this.session, {
    this.maxBytes = 48 * 1024 * 1024,
    this.maxConcurrentLoads = 12,
    this.maxQueuedLoads = 128,
    this.maxEntries = 512,
  }) : assert(maxConcurrentLoads > 0),
       assert(maxQueuedLoads > 0),
       assert(maxEntries > 0) {
    _generation = session.generation;
    session.addListener(_onSession);
  }
  final MediaAccessCoordinator access;
  final Session session;
  final int maxBytes, maxConcurrentLoads, maxQueuedLoads, maxEntries;
  final _entries = <String, _ImageEntry>{};
  final _bytes = <_ImageEntry, Uint8List>{};
  final _queue = <_ImageEntry>[];
  late int _generation;
  int _size = 0, _activeLoads = 0, _sequence = 0, _epoch = 0;
  bool _disposed = false;
  int get encodedBytes => _size;
  int get activeLoads => _activeLoads;
  int get queuedLoads => _queue.length;

  MediaImageReference watch(
    String source, {
    ImageLoadPriority priority = ImageLoadPriority.normal,
  }) {
    if (_disposed) throw const ImageRequestCancelled();
    final key = access.cacheIdentity(source);
    var entry = _entries.remove(key);
    if (entry != null &&
        (entry.failed ||
            (entry.authorized && !access.hasCurrentImageLease(source)))) {
      _removeBytes(entry);
      entry = null;
    }
    if (entry == null) {
      while (_entries.length >= maxEntries) {
        final oldest = _entries.values
            .where((item) => item.watchers.isEmpty && item.job == null)
            .firstOrNull;
        if (oldest == null) throw const ApiException('图片加载繁忙，请稍后重试');
        _entries.remove(oldest.key);
        _removeBytes(oldest);
      }
      entry = _ImageEntry(key, source, session.generation, _epoch);
    }
    _entries[key] = entry;
    final token = Object();
    entry.watchers[token] = priority;
    return MediaImageReference._(this, entry, token);
  }

  Future<Uint8List> load(String source) async {
    final reference = watch(source);
    try {
      return await reference.loadBytes();
    } finally {
      reference.release();
    }
  }

  Future<Uint8List> _request(_ImageEntry entry) {
    if (_disposed ||
        entry.owner != session.generation ||
        entry.epoch != _epoch ||
        entry.watchers.isEmpty) {
      return Future.error(const ImageRequestCancelled());
    }
    final bytes = _bytes.remove(entry);
    if (bytes != null) {
      _bytes[entry] = bytes;
      return SynchronousFuture(bytes);
    }
    if (entry.job != null) return entry.job!.result.future;
    if (_queue.length >= maxQueuedLoads) {
      return Future.error(const ApiException('图片加载繁忙，请稍后重试'));
    }
    final job = _ImageJob(_sequence++);
    entry.job = job;
    _queue.add(entry);
    _drainQueue();
    return job.result.future;
  }

  void _drainQueue() {
    while (!_disposed &&
        _activeLoads < maxConcurrentLoads &&
        _queue.isNotEmpty) {
      var best = 0;
      for (var i = 1; i < _queue.length; i++) {
        final candidate = _queue[i], previous = _queue[best];
        if (candidate.priority > previous.priority ||
            (candidate.priority == previous.priority &&
                candidate.job!.sequence < previous.job!.sequence)) {
          best = i;
        }
      }
      final entry = _queue.removeAt(best), job = entry.job!;
      job.active = true;
      _activeLoads++;
      unawaited(_fetch(entry, job));
    }
  }

  Future<void> _fetch(_ImageEntry entry, _ImageJob job) async {
    try {
      if (_disposed ||
          entry.owner != session.generation ||
          entry.epoch != _epoch) {
        throw const ApiException('登录状态已改变，请重试');
      }
      final bytes = await access.imageBytes(entry.source);
      if (_disposed ||
          entry.owner != session.generation ||
          entry.epoch != _epoch) {
        throw const ApiException('登录状态已改变，请重试');
      }
      entry.authorized = true;
      entry.failed = false;
      if (bytes.length <= maxBytes) {
        _removeBytes(entry);
        _bytes[entry] = bytes;
        _size += bytes.length;
        while (_size > maxBytes && _bytes.isNotEmpty) {
          _removeBytes(_bytes.keys.first);
        }
      }
      job.result.complete(bytes);
    } catch (error, stack) {
      entry.failed = true;
      job.result.completeError(error, stack);
    } finally {
      if (identical(entry.job, job)) entry.job = null;
      _activeLoads--;
      _drainQueue();
    }
  }

  void _cancelQueued(_ImageEntry entry) {
    final job = entry.job;
    if (job == null || job.active) return;
    _queue.remove(entry);
    entry.job = null;
    entry.failed = true;
    job.result.completeError(const ImageRequestCancelled());
  }

  void _removeBytes(_ImageEntry entry) {
    final old = _bytes.remove(entry);
    if (old != null) _size -= old.length;
  }

  void _onSession() {
    if (_generation == session.generation) return;
    _generation = session.generation;
    clear();
  }

  void clear() {
    _epoch++;
    for (final entry in _queue.toList()) {
      _cancelQueued(entry);
    }
    _entries.clear();
    _bytes.clear();
    _size = 0;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    session.removeListener(_onSession);
    clear();
  }
}

class _ImageEntry {
  _ImageEntry(this.key, this.source, this.owner, this.epoch);
  final String key, source;
  final int owner, epoch;
  final identity = MediaImageKey._();
  final watchers = <Object, ImageLoadPriority>{};
  _ImageJob? job;
  bool authorized = false, failed = false;
  int get priority => watchers.values.fold(
    -1,
    (highest, value) => value.index > highest ? value.index : highest,
  );
}

class _ImageJob {
  _ImageJob(this.sequence) {
    unawaited(
      result.future.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {},
      ),
    );
  }
  final int sequence;
  final result = Completer<Uint8List>();
  bool active = false;
}
