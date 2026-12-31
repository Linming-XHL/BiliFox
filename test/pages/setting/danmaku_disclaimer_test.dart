import 'package:bilifox/pages/setting/widgets/danmaku_sender_disclaimer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Finder getConfirm() => find.byWidgetPredicate(
    (w) =>
        w is TextButton &&
        w.child is Text &&
        (w.child as Text).data!.startsWith('同意并开启'),
  );
  Future<void> show(WidgetTester tester, void Function(bool) onResult) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  onResult(await showDanmakuSenderDisclaimer(context)),
              child: const Text('开启'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
  }

  testWidgets('wait 5 seconds before consent is possible', (tester) async {
    bool? confirmed;
    await show(tester, (value) => confirmed = value);
    expect(find.textContaining('存在误差'), findsOneWidget);
    expect(find.textContaining('匿名哈希存在碰撞'), findsOneWidget);
    expect(tester.widget<TextButton>(getConfirm()).onPressed, isNull);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.widget<TextButton>(getConfirm()).onPressed, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<TextButton>(getConfirm()).onPressed, isNotNull);
    await tester.tap(getConfirm());
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
  });
  testWidgets('cancel and reopen restarts timer', (tester) async {
    bool? confirmed;
    await show(tester, (value) => confirmed = value);
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
    expect(find.text('同意并开启（5 秒）'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
  });
  testWidgets('disposed route cancels timer', (tester) async {
    await show(tester, (_) {});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });
}
