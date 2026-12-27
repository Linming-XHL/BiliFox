import 'package:bilifox/models/common/sponsor_block/segment_type.dart';
import 'package:bilifox/models/common/sponsor_block/segment_skip_tracker.dart';
import 'package:bilifox/models/common/sponsor_block/skip_type.dart';
import 'package:bilifox/models_new/sponsor_block/segment_item.dart';
import 'package:bilifox/pages/sponsor_block/block_mixin.dart';
import 'package:bilifox/utils/storage_pref.dart';

class SegmentModel implements Comparable<SegmentModel>, SkipInterval {
  SegmentModel({
    required this.uuid,
    required this.segmentType,
    required this.segment,
    required this.skipType,
  });
  final String uuid;
  final SegmentType segmentType;
  @override
  final (int, int) segment;
  @override
  final SkipType skipType;
  @override
  bool hasSkipped = false;

  factory SegmentModel.fromItemModel(
    SegmentItemModel model,
    BlockConfigMixin? config,
  ) {
    final segmentType = SegmentType.values.byName(model.category);
    final segment = (model.segment[0], model.segment[1]);
    SkipType skipType;
    if (config != null) {
      skipType = config.blockSettings[segmentType.index].second;
      if (skipType != SkipType.showOnly) {
        if (segment.isEq || segment.length < config.blockLimit) {
          skipType = SkipType.showOnly;
        }
      }
    } else {
      skipType = Pref.pgcSkipType;
    }

    return SegmentModel(
      uuid: model.uuid,
      segmentType: segmentType,
      segment: segment,
      skipType: skipType,
    );
  }

  @override
  int compareTo(SegmentModel other) => segment.$1.compareTo(other.segment.$1);
}

extension IntRecordExt on (int, int) {
  bool get isEq => $1 == $2;
  int get length => $2 - $1;
  bool contains(num other) => $1 <= other && other < $2;
}
