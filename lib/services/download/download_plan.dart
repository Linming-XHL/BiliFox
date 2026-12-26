import 'package:bilifox/models_new/video/video_detail/page.dart';

/// Keep the order from the UGC collection while skipping cached/queued,
/// unavailable, and repeated parts.
Iterable<Part> pendingDownloadParts(
  Iterable<Part> parts,
  Set<int> existingCids,
) sync* {
  final seen = {...existingCids};
  for (final part in parts) {
    if (part.cid case final cid? when seen.add(cid)) {
      yield part;
    }
  }
}
