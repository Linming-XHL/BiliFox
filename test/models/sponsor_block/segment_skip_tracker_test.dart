import 'package:bilifox/models/common/sponsor_block/segment_skip_tracker.dart';
import 'package:bilifox/models/common/sponsor_block/segment_time.dart';
import 'package:bilifox/models/common/sponsor_block/skip_type.dart';
import 'package:flutter_test/flutter_test.dart';

class _Interval implements SkipInterval {
  _Interval(this.segment, this.skipType);

  @override
  final (int, int) segment;
  @override
  final SkipType skipType;
  @override
  bool hasSkipped = false;
}

void main() {
  test('millisecond boundary triggers inside the same second as 461.030', () {
    final tracker = SegmentSkipTracker<_Interval>();
    final item = _Interval((461030, 461820), SkipType.alwaysSkip);
    expect(tracker.next(461000, [item]), isNull);
    expect(tracker.next(461029, [item]), isNull);
    expect(tracker.next(461030, [item]), same(item));
    expect(tracker.next(461031, [item]), isNull);
    tracker.finishSeek(item);
    expect(tracker.next(461100, [item]), isNull);
    expect(tracker.next(461820, [item]), isNull);
  });

  test(
    'first sample inside a short interval triggers, no backward seek over gap',
    () {
      final tracker = SegmentSkipTracker<_Interval>();
      final short = _Interval((530, 620), SkipType.alwaysSkip);
      expect(tracker.next(510, [short]), isNull);
      expect(tracker.next(590, [short]), same(short));
      tracker.finishSeek(short);
      expect(tracker.next(620, [short]), isNull);
      tracker.reset();
      expect(tracker.next(510, [short]), isNull);
      expect(tracker.next(700, [short]), isNull);
    },
  );

  test(
    'always-skip can re-enter after seek back; once only once per media',
    () {
      final tracker = SegmentSkipTracker<_Interval>();
      final always = _Interval((1000, 1500), SkipType.alwaysSkip);
      final once = _Interval((2000, 2500), SkipType.skipOnce);
      final items = [always, once];
      expect(tracker.next(1200, items), same(always));
      tracker.finishSeek(always);
      expect(tracker.next(1500, items), isNull);
      expect(tracker.next(1000, items), same(always));
      tracker.finishSeek(always);
      expect(tracker.next(2000, items), same(once));
      tracker.finishSeek(once);
      expect(tracker.next(2500, items), isNull);
      expect(tracker.next(2000, items), isNull);
      tracker.reset();
      final newMedia = _Interval((2000, 2500), SkipType.skipOnce);
      expect(tracker.next(2000, [newMedia]), same(newMedia));
    },
  );

  test(
    'manual prompting occurs once per entry, passive windows never seek',
    () {
      final tracker = SegmentSkipTracker<_Interval>();
      final display = _Interval((0, 5000), SkipType.showOnly);
      final disabled = _Interval((0, 5000), SkipType.disable);
      final manual = _Interval((100, 500), SkipType.skipManually);
      final items = [display, disabled, manual];
      expect(tracker.next(100, items), same(manual));
      expect(tracker.next(200, items), isNull);
      expect(tracker.next(500, items), isNull);
      expect(tracker.next(150, items), same(manual));
    },
  );

  test('pending overlapping seeks cannot repeat or race one another', () {
    final tracker = SegmentSkipTracker<_Interval>();
    final first = _Interval((100, 1000), SkipType.alwaysSkip);
    final second = _Interval((900, 1500), SkipType.alwaysSkip);
    final items = [first, second];
    expect(tracker.next(100, items), same(first));
    expect(tracker.next(1000, items), isNull);
    expect(tracker.next(100, items), isNull);
    tracker.finishSeek(second); // stale unrelated completion
    expect(tracker.next(1000, items), isNull);
    tracker.finishSeek(first);
    expect(tracker.next(100, items), isNull);
    expect(tracker.next(1000, items), same(second));
    tracker.finishSeek(second);
    expect(tracker.next(1500, items), isNull);
  });

  test('after a cancellation and media reset, old completion is harmless', () {
    final tracker = SegmentSkipTracker<_Interval>();
    final old = _Interval((100, 500), SkipType.alwaysSkip);
    expect(tracker.next(200, [old]), same(old));
    tracker.reset();
    final current = _Interval((100, 500), SkipType.alwaysSkip);
    expect(tracker.next(200, [current]), same(current));
    tracker.finishSeek(old);
    expect(tracker.next(300, [current]), isNull);
    tracker.finishSeek(current);
    expect(tracker.next(500, [current]), isNull);
    expect(tracker.next(100, [current]), same(current));
  });

  test(
    'opening position handles PGC-style zero start and exact adjacent ends',
    () {
      final intro = _Interval((0, 1000), SkipType.skipOnce);
      final outro = _Interval((1000, 1550), SkipType.alwaysSkip);
      final future = _Interval((1551, 1700), SkipType.alwaysSkip);
      final items = [intro, outro, future];
      expect(SegmentSkipTracker.initialSkip(0, items), same(intro));
      expect(intro.hasSkipped, isTrue);
      expect(SegmentSkipTracker.initialSkip(0, items), isNull);
      expect(SegmentSkipTracker.initialSkip(1000, items), same(outro));
      expect(SegmentSkipTracker.initialSkip(1550, items), isNull);
      expect(SegmentSkipTracker.initialSkip(1551, items), same(future));
    },
  );

  test('timestamp conversion preserves milliseconds for API round-trip', () {
    expect(SegmentTime.millisecondsFromSeconds(461.030), 461030);
    expect(SegmentTime.secondsFromMilliseconds(461030), 461.030);
    expect(SegmentTime.normalizeSeconds(461.030), 461.030);
    for (final ms in [0, 1, 999, 1000, 461030, 3600999, 123456789]) {
      expect(
        SegmentTime.millisecondsFromSeconds(
          SegmentTime.secondsFromMilliseconds(ms),
        ),
        ms,
      );
    }
  });
}
