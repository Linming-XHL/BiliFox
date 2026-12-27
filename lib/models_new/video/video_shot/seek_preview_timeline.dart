/// Indexes the preview timestamps once so dragging does not scan the complete
/// video's timestamp array on every pointer update.
class SeekPreviewTimeline {
  SeekPreviewTimeline(List<int> timestamps)
    : _timestamps = List<int>.of(timestamps)..sort();

  final List<int> _timestamps;

  /// The previous linear implementation counted timestamps <= [seconds],
  /// then subtracted two (Bilibili's leading/sentinel entries).
  int frameAt(int seconds) {
    var lo = 0;
    var hi = _timestamps.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_timestamps[mid] <= seconds) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < 2 ? 0 : lo - 2;
  }
}
