import 'dart:async';

import 'package:bilifox/utils/native_web_destination.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'preview shows stable destination immediately, then real metadata',
    (tester) async {
      final destination = (await NativeWebDestination.resolve(
        Uri.parse('https://www.bilibili.com/video/BV1xx411c7mD'),
      ))!;
      final metadata = Completer<NativeWebPreview>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NativeWebPreviewCard(
                destination: destination,
                future: metadata.future,
              ),
            ),
          ),
        ),
      );

      expect(find.textContaining('BV1xx411c7mD'), findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      metadata.complete(
        const NativeWebPreview(title: '视频实际标题', subtitle: '视频作者'),
      );
      await tester.pumpAndSettle();
      expect(find.text('视频实际标题'), findsOneWidget);
      expect(find.text('视频作者'), findsOneWidget);
      expect(find.textContaining('BV1xx411c7mD'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancel keeps browser page; confirm invokes existing home route',
    (tester) async {
      final destination = (await NativeWebDestination.resolve(
        Uri.parse('https://www.bilibili.com/'),
      ))!;
      Get.testMode = true;
      addTearDown(Get.reset);

      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (browserContext) => Scaffold(
                      body: FilledButton(
                        onPressed: () => unawaited(
                          destination.confirmAndOpen(browserContext),
                        ),
                        child: const Text('请求跳转首页'),
                      ),
                    ),
                  ),
                ),
                child: const Text('进入内置浏览器'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('进入内置浏览器'));
      await tester.pumpAndSettle();

      Future<void> showConfirmation() async {
        await tester.tap(find.text('请求跳转首页'));
        await tester.pumpAndSettle();
        expect(find.text('即将在 BiliFox 中打开'), findsOneWidget);
        expect(find.text('B站首页'), findsWidgets);
      }

      await showConfirmation();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('请求跳转首页'), findsOneWidget);
      expect(find.text('即将在 BiliFox 中打开'), findsNothing);

      await showConfirmation();
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('进入内置浏览器'), findsOneWidget);
      expect(find.text('请求跳转首页'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
