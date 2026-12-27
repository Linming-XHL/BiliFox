import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

/// Bounded LRU for decoded video-shot atlases.
///
/// Cache entries own one image handle. Every caller owns a separate clone
/// which remains valid across eviction or clear; the caller must dispose it.
/// Full-resolution source atlases are retained, not resampled.
class SeekPreviewCache {
  SeekPreviewCache({
    this.maximumBytes = 48 * 1024 * 1024,
    this.maximumEntries = 6,
  }) : assert(maximumBytes > 0),
       assert(maximumEntries > 0);

  final int maximumBytes;
  final int maximumEntries;
  final _images = LinkedHashMap<String, ui.Image>();
  final _pending = <String, List<Completer<ui.Image?>>>{};
  int _bytes = 0;
  int _generation = 0;

  int get generation => _generation;

  static int _decodedBytes(ui.Image image) => image.width * image.height * 4;

  /// Estimated decoded RGBA bytes, excluding handles owned by active views.
  int get cachedBytes => _bytes;
  int get cachedEntries => _images.length;

  ui.Image? lookup(String key) {
    final image = _images.remove(key);
    if (image == null) return null;
    _images[key] = image; // Move to the most recently used end.
    return image.clone();
  }

  Future<ui.Image?> load(String key, Future<ui.Image?> Function() loader) {
    final cached = lookup(key);
    if (cached != null) return Future.value(cached);
    final waiter = Completer<ui.Image?>();
    final existing = _pending[key];
    if (existing != null) {
      existing.add(waiter);
    } else {
      final waiters = _pending[key] = [waiter];
      unawaited(_decode(key, loader, waiters));
    }
    return waiter.future;
  }

  Future<void> _decode(
    String key,
    Future<ui.Image?> Function() loader,
    List<Completer<ui.Image?>> waiters,
  ) async {
    ui.Image? image;
    try {
      image = await loader();
    } catch (_) {
      // A missing preview is retried on the next request.
    }
    if (!identical(_pending[key], waiters)) {
      // A different video replaced this one while decoding was in flight.
      image?.dispose();
      return;
    }
    _pending.remove(key);
    // Clone for all consumers before insertion/eviction can release the
    // cache's handle. Even a single oversized atlas can still be displayed.
    for (final waiter in waiters) {
      waiter.complete(image?.clone());
    }
    if (image == null) return;
    final bytes = _decodedBytes(image);
    if (bytes > maximumBytes) {
      image.dispose();
      return;
    }
    _images[key] = image;
    _bytes += bytes;
    while (_images.length > maximumEntries || _bytes > maximumBytes) {
      final victim = _images.remove(_images.keys.first)!;
      _bytes -= _decodedBytes(victim);
      victim.dispose();
    }
  }

  void clear() {
    _generation++;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _bytes = 0;
    for (final waiters in _pending.values) {
      for (final waiter in waiters) {
        waiter.complete(null);
      }
    }
    _pending.clear();
  }
}
