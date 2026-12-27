import 'package:bilifox/pages/live_room/controller.dart';
import 'package:bilifox/pages/live_room/widgets/like_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _LiveController implements LiveRoomController {
  final counts = <int>[];

  @override
  bool get isMainLogin => true;

  @override
  Future<void> onLike(int clickTime) async {
    counts.add(clickTime);
  }

  @override
  void toastNotLogin() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_LiveController> _showButton(WidgetTester tester) async {
  final controller = _LiveController();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: LiveLikeButton(liveController: controller)),
      ),
    ),
  );
  return controller;
}

void main() {
  testWidgets('ordinary taps report nonzero counts in one batch', (
    tester,
  ) async {
    final controller = await _showButton(tester);
    final button = find.byType(LiveLikeButton);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 800));
    expect(controller.counts, [2]);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 800));
    expect(controller.counts, [2, 1]);
    await tester.pumpAndSettle();
  });

  testWidgets('held button reports thirty likes once after ring completes', (
    tester,
  ) async {
    final controller = await _showButton(tester);
    final button = find.byType(LiveLikeButton);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(controller.counts, [30]);
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.counts, [30]);
    await tester.pumpAndSettle();
  });

  testWidgets('releasing early cancels the long-press ring', (tester) async {
    final controller = await _showButton(tester);
    final button = find.byType(LiveLikeButton);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    expect(controller.counts, isEmpty);
    await tester.pumpAndSettle();
  });
}
