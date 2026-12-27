import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _harness({
  required DoubleTapGestureRecognizer doubleTap,
  LongPressGestureRecognizer? longPress,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        doubleTap.addPointer(event);
        longPress?.addPointer(event);
      },
      child: const SizedBox.expand(),
    ),
  );
}

void main() {
  testWidgets('desktop double tap fires only after the second mouse release', (
    tester,
  ) async {
    final details = <TapDownDetails>[];
    var longPressCount = 0;
    final doubleTap = DoubleTapGestureRecognizer()..onDoubleTapUp = details.add;
    final longPress = LongPressGestureRecognizer(
      duration: const Duration(milliseconds: 300),
    )..onLongPressStart = (_) => longPressCount++;
    addTearDown(doubleTap.dispose);
    addTearDown(longPress.dispose);

    await tester.pumpWidget(
      _harness(doubleTap: doubleTap, longPress: longPress),
    );
    const firstPosition = Offset(200, 200);
    const secondPosition = Offset(203, 205);
    final first = await tester.startGesture(
      firstPosition,
      kind: PointerDeviceKind.mouse,
    );
    await first.up();
    await tester.pump(const Duration(milliseconds: 100));
    final second = await tester.startGesture(
      secondPosition,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(details, isEmpty);
    expect(longPressCount, 0);
    await second.up();
    expect(details, hasLength(1));
    expect(details.single.kind, PointerDeviceKind.mouse);
    expect(details.single.globalPosition, secondPosition);
    await tester.pump(const Duration(milliseconds: 500));
    expect(longPressCount, 0);
    expect(details, hasLength(1));
  });

  testWidgets('a canceled second mouse press does not trigger full screen', (
    tester,
  ) async {
    var count = 0;
    final doubleTap = DoubleTapGestureRecognizer()
      ..onDoubleTapUp = (_) => count++;
    addTearDown(doubleTap.dispose);
    await tester.pumpWidget(_harness(doubleTap: doubleTap));
    const point = Offset(200, 200);
    final first = await tester.startGesture(
      point,
      kind: PointerDeviceKind.mouse,
    );
    await first.up();
    await tester.pump(const Duration(milliseconds: 100));
    final second = await tester.startGesture(
      point,
      kind: PointerDeviceKind.mouse,
    );
    await second.cancel();
    await tester.pump(const Duration(milliseconds: 500));
    expect(count, 0);
  });

  testWidgets('mobile double tap still fires on the second touch down', (
    tester,
  ) async {
    var count = 0;
    final doubleTap = DoubleTapGestureRecognizer()
      ..onDoubleTapDown = (_) => count++;
    addTearDown(doubleTap.dispose);
    await tester.pumpWidget(_harness(doubleTap: doubleTap));

    const point = Offset(200, 200);
    final first = await tester.startGesture(point);
    await first.up();
    await tester.pump(const Duration(milliseconds: 100));
    final second = await tester.startGesture(point);
    expect(count, 1);
    await second.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(count, 1);
  });
}
