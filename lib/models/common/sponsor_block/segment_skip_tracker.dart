import 'package:bilifox/models/common/sponsor_block/skip_type.dart';

/// A media timeline window, with an inclusive start and exclusive end in ms.
abstract interface class SkipInterval {
  (int, int) get segment;
  SkipType get skipType;
  bool get hasSkipped;
  set hasSkipped(bool value);
}

/// Event-driven skip decisions. A segment can trigger only once per entry,
/// and at most one automatic seek can be in flight at any time.
class SegmentSkipTracker<T extends SkipInterval> {
  final _triggered = <T>{};
  T? _pendingSeek;

  T? next(int milliseconds, Iterable<T> intervals) {
    bool contains(T item) =>
        item.segment.$1 <= milliseconds && milliseconds < item.segment.$2;

    if (_pendingSeek != null) return null;
    _triggered.removeWhere((item) => !contains(item));

    for (final item in intervals) {
      if (!contains(item) || _triggered.contains(item)) continue;
      switch (item.skipType) {
        case SkipType.skipOnce:
          if (item.hasSkipped) continue;
          item.hasSkipped = true;
          _pendingSeek = item;
        case SkipType.alwaysSkip:
          _pendingSeek = item;
        case SkipType.skipManually:
          break;
        case SkipType.showOnly:
        case SkipType.disable:
          continue;
      }
      _triggered.add(item);
      return item;
    }
    return null;
  }

  void finishSeek(T item) {
    if (identical(_pendingSeek, item)) _pendingSeek = null;
  }

  void cancelSeek() => _pendingSeek = null;

  void reset() {
    _triggered.clear();
    cancelSeek();
  }

  /// Same inclusive/exclusive interval rule for initial opening at a known
  /// playback position. Never skip a segment starting in the future.
  static T? initialSkip<T extends SkipInterval>(
    int milliseconds,
    Iterable<T> intervals,
  ) {
    for (final item in intervals) {
      if (milliseconds < item.segment.$1 || milliseconds >= item.segment.$2) {
        continue;
      }
      if (item.skipType == SkipType.alwaysSkip ||
          (item.skipType == SkipType.skipOnce && !item.hasSkipped)) {
        if (item.skipType == SkipType.skipOnce) item.hasSkipped = true;
        return item;
      }
    }
    return null;
  }
}
