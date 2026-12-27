import 'package:bilifox/pages/video/reply/widgets/reply_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _layout = ValueKey<String>('layout');
const _header = ValueKey<String>('header');
const _message = ValueKey<String>('message');
const _actions = ValueKey<String>('actions');

Widget _reply(double width, {required bool pad}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: ReplyLayout(
        key: _layout,
        pad: pad,
        header: const SizedBox(key: _header),
        vote: null,
        message: const SizedBox(key: _message, height: 20, width: 1000),
        pictures: null,
        actions: const SizedBox(key: _actions),
        replies: null,
        divider: null,
      ),
    ),
  ),
);

double _left(WidgetTester tester, Key key) =>
    tester.getTopLeft(find.byKey(key)).dx -
    tester.getTopLeft(find.byKey(_layout)).dx;

void main() {
  testWidgets('padded comments stay indented at narrow and wide widths', (
    tester,
  ) async {
    for (final width in [320.0, 360.0, 420.0]) {
      await tester.pumpWidget(_reply(width, pad: true));
      expect(_left(tester, _header), 12);
      expect(_left(tester, _message), 57);
      expect(_left(tester, _actions), 50);
      expect(tester.getSize(find.byKey(_message)).width, width - 71);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('explicitly unpadded replies keep compact layout', (
    tester,
  ) async {
    await tester.pumpWidget(_reply(320, pad: true));
    await tester.pumpWidget(_reply(320, pad: false));
    expect(_left(tester, _message), 12);
    expect(_left(tester, _actions), 4);
    expect(tester.getSize(find.byKey(_message)).width, 294);
    expect(tester.takeException(), isNull);
  });
}
