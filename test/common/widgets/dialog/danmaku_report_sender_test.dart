import 'package:bilifox/common/widgets/dialog/danmaku_report_sender.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('disabled never shows sender', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DanmakuReportSender(
            enabled: false,
            mid: 10,
            name: '测试用户',
            onOpen: (_) => fail('must not open'),
          ),
        ),
      ),
    );
    expect(find.text('发送者：测试用户'), findsNothing);
    expect(find.text('发送者身份未公开或暂不可用'), findsNothing);
  });
  testWidgets('missing or invalid sender cannot navigate', (tester) async {
    for (final (mid, name) in <(int?, String?)>[
      (null, null),
      (0, '测试用户'),
      (10, '  '),
      (10, null),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DanmakuReportSender(
              enabled: true,
              mid: mid,
              name: name,
              onOpen: (_) => fail('must not open'),
            ),
          ),
        ),
      );
      expect(find.text('发送者身份未公开或暂不可用'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    }
  });
  testWidgets('provided sender shows exact name and taps matching profile', (
    tester,
  ) async {
    int? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DanmakuReportSender(
            enabled: true,
            mid: 9000000001,
            name: '测试用户 🦊',
            onOpen: (mid) => opened = mid,
          ),
        ),
      ),
    );
    expect(find.text('发送者：测试用户 🦊'), findsOneWidget);
    await tester.tap(find.byType(ListTile));
    expect(opened, 9000000001);
  });
}
