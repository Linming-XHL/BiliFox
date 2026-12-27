import 'dart:math';

import 'package:bilifox/models_new/video/video_shot/seek_preview_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

int oldFrame(List<int> timestamps, int position) =>
    max(0, timestamps.where((item) => item <= position).length - 2);

void main() {
  test('seek preview preserves sentinel and duplicate boundary semantics', () {
    for (final timestamps in <List<int>>[
      [],
      [0],
      [0, 0, 5, 10, 10, 17, 30],
      [17, 0, 30, 10, 0, 5, 10],
    ]) {
      final timeline = SeekPreviewTimeline(timestamps);
      for (var second = -1; second <= 40; second++) {
        expect(timeline.frameAt(second), oldFrame(timestamps, second));
      }
    }
  });

  test('matches linear selection for large timelines and arbitrary seeks', () {
    final timestamps = List<int>.generate(10000, (i) => i ~/ 2);
    final rng = Random(53);
    timestamps.shuffle(rng);
    final timeline = SeekPreviewTimeline(timestamps);
    for (var i = 0; i < 4096; i++) {
      final second = rng.nextInt(5200) - 100;
      expect(timeline.frameAt(second), oldFrame(timestamps, second));
    }
  });

  test('constructor snapshots caller-owned list', () {
    final timestamps = [0, 0, 10, 20];
    final timeline = SeekPreviewTimeline(timestamps);
    timestamps.clear();
    expect(timeline.frameAt(25), 2);
  });
}
