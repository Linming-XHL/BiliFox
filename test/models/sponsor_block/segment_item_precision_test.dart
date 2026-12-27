import 'package:bilifox/models/common/sponsor_block/segment_time.dart';
import 'package:bilifox/models_new/sponsor_block/segment_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SponsorBlock JSON and normalized cache keep millisecond endpoints', () {
    final segment = SegmentItemModel.fromJson({
      'category': 'sponsor',
      'segment': [461.030, 461.820],
      'UUID': 'fixture',
      'videoDuration': 499.123,
    });
    expect(segment.segment, [461030, 461820]);
    expect(segment.videoDuration, 499123);
    final cached = SegmentItemModel.fromNormalizedJson(segment.toJson());
    expect(cached.segment, segment.segment);
    expect(cached.videoDuration, segment.videoDuration);
    expect(cached.segment.map(SegmentTime.secondsFromMilliseconds), [
      461.03,
      461.82,
    ]);
  });

  test('PGC clip API seconds remain milliseconds locally', () {
    final intro = SegmentItemModel.fromPgcJson({
      'clipType': 'CLIP_TYPE_OP',
      'start': 0.04,
      'end': 90.015,
    }, 240123);
    expect(intro.category, 'intro');
    expect(intro.segment, [40, 90015]);
    expect(intro.videoDuration, 240123);
    final outro = SegmentItemModel.fromPgcJson({
      'clipType': 'CLIP_TYPE_ED',
      'start': 201.111,
      'end': 240.123,
    }, 240123);
    expect(outro.category, 'outro');
    expect(outro.segment, [201111, 240123]);
  });
}
