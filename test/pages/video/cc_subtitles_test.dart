import 'package:bilifox/pages/video/models/cc_subtitle_selection.dart';
import 'package:bilifox/pages/video/models/cc_subtitle_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const off = (primary: 0, secondary: null);

  test(
    'selects in order, rejects a third, and promotes after removing primary',
    () {
      final primary = toggleCcSubtitle(off, 2);
      final dual = toggleCcSubtitle(primary, 1);
      expect(primary, (primary: 2, secondary: null));
      expect(dual, (primary: 2, secondary: 1));
      expect(toggleCcSubtitle(dual, 3), dual);
      expect(toggleCcSubtitle(dual, 1), primary);
      expect(toggleCcSubtitle(dual, 2), (primary: 1, secondary: null));
      expect(toggleCcSubtitle(dual, 0), off);
      expect(toggleCcSubtitle(primary, 2), off);
    },
  );

  test('first manual choice takes precedence over automatic CC', () {
    const auto = (primary: 1, secondary: null);
    final manual = toggleCcSubtitle(auto, 3, replaceAutomatic: true);
    expect(manual, (primary: 3, secondary: null));
    expect(toggleCcSubtitle(manual, 1), (primary: 3, secondary: 1));
    expect(toggleCcSubtitle(auto, 1, replaceAutomatic: true), auto);
  });

  test(
    'secondary cues survive seeks, overlaps, markup and exclusive end times',
    () {
      final timeline = CcSubtitleTimeline.parse('''
WEBVTT

NOTE comment
00:00.000 --> 00:09.000
ignored

id
00:00.500 --> 00:02.000 align:start
<i>line 1</i> &amp; line 2

00:01.500 --> 00:03.000
另一行

00:03.000 --> 00:04.000
next
''');
      String at(int ms) => timeline.textAt(Duration(milliseconds: ms));
      expect(at(499), isEmpty);
      expect(at(500), 'line 1 & line 2');
      expect(at(1500), 'line 1 & line 2\n另一行');
      expect(at(2000), '另一行');
      expect(at(3000), 'next');
      expect(at(4000), isEmpty);
      expect(at(700), 'line 1 & line 2');
    },
  );

  test('supports SRT timestamps and skips invalid intervals', () {
    final timeline = CcSubtitleTimeline.parse(
      '\ufeff1\r\n00:00:01,125 --> 00:00:02,250\r\n第一行\r\n第二行\r\n\r\n'
      '2\r\n00:00:05,000 --> 00:00:04,000\r\ninvalid',
    );
    expect(timeline.textAt(const Duration(milliseconds: 1125)), '第一行\n第二行');
    expect(timeline.textAt(const Duration(milliseconds: 2250)), isEmpty);
    expect(CcSubtitleTimeline.parse('invalid input').isEmpty, isTrue);
  });
}
