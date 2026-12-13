import 'dart:async';

import 'package:bilifox/pages/video/models/cc_subtitle_timeline.dart';
import 'package:bilifox/plugin/pl_player/widgets/dual_cc_subtitle_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class _Streams implements PlayerStream {
  final positions = StreamController<Duration>.broadcast();
  final subtitles = StreamController<Subtitle>.broadcast();

  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Subtitle> get subtitle => subtitles.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Player implements Player {
  @override
  final state = PlayerState(subtitle: const Subtitle.raw('Primary'));

  final streams = _Streams();

  @override
  PlayerStream get stream => streams;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'keeps primary style, centers smaller secondary below, updates on seek',
    (tester) async {
      final player = _Player();
      final timeline = CcSubtitleTimeline.parse('''
WEBVTT

00:00.000 --> 00:01.000
Secondary

00:02.000 --> 00:03.000
After seek
''');
      Widget scene([double minimumBottom = 0]) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 200,
            child: DualCcSubtitleView(
              player: player,
              timeline: timeline,
              minimumBottom: minimumBottom,
              configuration: const SubtitleViewConfiguration(
                style: TextStyle(fontSize: 24),
                padding: EdgeInsets.only(left: 12, right: 12, bottom: 45),
              ),
              enableDragSubtitle: false,
              onUpdatePadding: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpWidget(scene());

      final primary = find.text('Primary');
      final secondary = find.text('Secondary');
      expect(tester.widget<Text>(primary).style!.fontSize, 24);
      expect(tester.widget<Text>(secondary).style!.fontSize, 18);
      expect(tester.getCenter(primary).dx, tester.getCenter(secondary).dx);
      expect(
        tester.getBottomLeft(primary).dy,
        lessThan(tester.getTopLeft(secondary).dy),
      );
      final originalPrimaryBottom = tester.getBottomLeft(primary).dy;

      player.streams.positions.add(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(secondary, findsNothing);
      expect(tester.getBottomLeft(primary).dy, originalPrimaryBottom);

      player.streams.positions.add(const Duration(seconds: 2));
      player.streams.subtitles.add(const Subtitle.raw('New primary'));
      await tester.pumpAndSettle();
      expect(find.text('After seek'), findsOneWidget);
      expect(find.text('New primary'), findsOneWidget);

      player.streams.positions.add(Duration.zero);
      await tester.pumpAndSettle();
      expect(secondary, findsOneWidget);
      await tester.pumpWidget(scene(60));
      await tester.pumpAndSettle();
      final overlayBottom = tester
          .getBottomLeft(
            find.byType(DualCcSubtitleView),
          )
          .dy;
      expect(
        tester.getBottomLeft(secondary).dy,
        lessThanOrEqualTo(overlayBottom - 60),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await player.streams.positions.close();
      await player.streams.subtitles.close();
    },
  );
}
