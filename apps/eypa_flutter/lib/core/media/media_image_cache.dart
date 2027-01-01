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
    if (!_entry.updateWatcher(_token, priority)) return;
    _cache._reprioritizeQueued(_entry);
    _cache._drainQueue();
  }

  void release() {
    if (_released) return;
    _released = true;
    _entry.removeWatcher(_token);
    if (_entry.watchers.isEmpty) {
      _cache._cancelQueued(_entry);
      _cache._markIdleIfEligible(_entry);
    } else {
      _cache._reprioritizeQueued(_entry);
    }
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
  final _idleEntries = <_ImageEntry>{};
  final _bytes = <_ImageEntry, Uint8List>{};
  final _queues = List<Set<_ImageEntry>>.generate(
    ImageLoadPriority.values.length,
    (_) => <_ImageEntry>{},
    growable: false,
  );
  late int _generation;
  int _size = 0, _activeLoads = 0, _queuedCount = 0, _epoch = 0;
  bool _disposed = false;
  int get encodedBytes => _size;
  int get queuedLoads => _queuedCount;

  MediaImageReference watch(
    String source, {
    ImageLoadPriority priority = ImageLoadPriority.normal,
  }) {
    if (_disposed) throw const ImageRequestCancelled();
    final key = access.cacheIdentity(source);
    var entry = _entries.remove(key);
    if (entry != null) {
      _idleEntries.remove(entry);
      if (entry.failed ||
          (entry.authorized && !access.hasCurrentImageLease(source))) {
        _removeBytes(entry);
        entry = null;
      }
    }
    if (entry == null) {
      while (_entries.length >= maxEntries) {
        if (_idleEntries.isEmpty) {
          throw const ApiException('图片加载繁忙，请稍后重试');
        }
        final oldest = _idleEntries.first;
        _idleEntries.remove(oldest);
        _entries.remove(oldest.key);
        _removeBytes(oldest);
      }
      entry = _ImageEntry(key, source, session.generation, _epoch);
    }
    _entries[key] = entry;
    final token = Object();
    entry.addWatcher(token, priority);
    _reprioritizeQueued(entry);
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
    if (_queuedCount >= maxQueuedLoads) {
      return Future.error(const ApiException('图片加载繁忙，请稍后重试'));
    }
    final job = _ImageJob();
    entry.job = job;
    _idleEntries.remove(entry);
    final bucket = entry.cachedPriority!.index;
    _queues[bucket].add(entry);
    entry.queuedBucket = bucket;
    _queuedCount++;
    _drainQueue();
    return job.result.future;
  }

  void _drainQueue() {
    while (!_disposed &&
        _activeLoads < maxConcurrentLoads &&
        _queuedCount > 0) {
      final entry = _dequeueHighestPriority();
      if (entry == null) break;
      final job = entry.job!;
      job.active = true;
      _activeLoads++;
      unawaited(_fetch(entry, job));
    }
  }

  _ImageEntry? _dequeueHighestPriority() {
    for (var bucket = _queues.length - 1; bucket >= 0; bucket--) {
      final queue = _queues[bucket];
      if (queue.isEmpty) continue;
      final entry = queue.first;
      queue.remove(entry);
      entry.queuedBucket = null;
      _queuedCount--;
      return entry;
    }
    return null;
  }

  void _reprioritizeQueued(_ImageEntry entry) {
    final currentBucket = entry.queuedBucket;
    final targetPriority = entry.cachedPriority;
    if (currentBucket == null || targetPriority == null) return;
    final targetBucket = targetPriority.index;
    if (currentBucket == targetBucket) return;
    if (_queues[currentBucket].remove(entry)) {
      _queues[targetBucket].add(entry);
      entry.queuedBucket = targetBucket;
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
      if (identical(entry.job, job)) {
        entry.job = null;
        _markIdleIfEligible(entry);
      }
      _activeLoads--;
      _drainQueue();
    }
  }

  void _cancelQueued(_ImageEntry entry) {
    final job = entry.job;
    if (job == null || job.active) return;
    final bucket = entry.queuedBucket;
    if (bucket != null) {
      if (_queues[bucket].remove(entry)) {
        _queuedCount--;
      }
      entry.queuedBucket = null;
    }
    entry.job = null;
    entry.failed = true;
    job.result.completeError(const ImageRequestCancelled());
  }

  void _markIdleIfEligible(_ImageEntry entry) {
    if (!_disposed &&
        entry.watchers.isEmpty &&
        entry.job == null &&
        identical(_entries[entry.key], entry)) {
      _idleEntries.remove(entry);
      _idleEntries.add(entry);
    }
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
    for (final queue in _queues) {
      while (queue.isNotEmpty) {
        _cancelQueued(queue.first);
      }
    }
    _queuedCount = 0;
    _entries.clear();
    _idleEntries.clear();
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
  ImageLoadPriority? cachedPriority;
  int? queuedBucket;
  bool authorized = false, failed = false;

  void addWatcher(Object token, ImageLoadPriority priority) {
    watchers[token] = priority;
    if (cachedPriority == null || priority.index > cachedPriority!.index) {
      cachedPriority = priority;
    }
  }

  bool updateWatcher(Object token, ImageLoadPriority priority) {
    final previous = watchers[token];
    if (previous == priority) return false;
    watchers[token] = priority;
    if (cachedPriority == null || priority.index > cachedPriority!.index) {
      cachedPriority = priority;
    } else if (previous == cachedPriority) {
      _recomputePriority();
    }
    return true;
  }

  void removeWatcher(Object token) {
    final previous = watchers.remove(token);
    if (watchers.isEmpty) {
      cachedPriority = null;
    } else if (previous == cachedPriority) {
      _recomputePriority();
    }
  }

  void _recomputePriority() {
    ImageLoadPriority? highest;
    for (final value in watchers.values) {
      if (highest == null || value.index > highest.index) {
        highest = value;
        if (highest == ImageLoadPriority.foreground) break;
      }
    }
    cachedPriority = highest;
  }
}

class _ImageJob {
  _ImageJob() {
    unawaited(
      result.future.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {},
      ),
    );
  }
  final result = Completer<Uint8List>();
  bool active = false;
}
