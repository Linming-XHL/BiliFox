import 'dart:async';

import 'package:bilifox/common/widgets/image_viewer/blind_watermark_inspector.dart';
import 'package:bilifox/services/comment_watermark/blind_watermark.dart';
import 'package:bilifox/utils/native_web_destination.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> open(
    WidgetTester tester,
    Future<BlindWatermarkContent?> Function(CancelToken) inspect, {
    ValueChanged<NativeWebDestination?>? onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showDialog<NativeWebDestination>(
                  context: context,
                  builder: (_) => BlindWatermarkInspectionDialog(
                    inspect: inspect,
                    preview: (_) async =>
                        const NativeWebPreview(title: '公开主页名称'),
                  ),
                );
                onResult?.call(result);
              },
              child: const Text('查看图片'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('查看图片'));
    await tester.pump();
  }

  testWidgets('dialog displays no recognized watermark', (tester) async {
    await open(tester, (_) async => null);
    await tester.pumpAndSettle();
    expect(find.text('没有已知的盲水印'), findsOneWidget);
    expect(find.text('打开主页'), findsNothing);
  });

  testWidgets('legacy numeric raw text does not link a user', (tester) async {
    await open(tester, (_) async => const BlindWatermarkContent(raw: '123456'));
    await tester.pumpAndSettle();
    expect(find.text('原始内容'), findsOneWidget);
    expect(find.text('123456'), findsOneWidget);
    expect(find.text('打开主页'), findsNothing);
  });

  testWidgets('typed UID previews and requires separate confirm', (
    tester,
  ) async {
    NativeWebDestination? confirmed;
    await open(
      tester,
      (_) async => const BlindWatermarkContent(raw: 'test payload', uid: 42),
      onResult: (result) => confirmed = result,
    );
    await tester.pumpAndSettle();
    expect(find.text('水印中的 UID：42'), findsOneWidget);
    expect(find.text('公开主页名称'), findsOneWidget);
    expect(find.textContaining('可以被伪造'), findsOneWidget);
    expect(find.text('test payload'), findsNothing);
    expect(confirmed, isNull);
    await tester.tap(find.text('查看原始内容'));
    await tester.pumpAndSettle();
    expect(find.text('test payload'), findsOneWidget);
    expect(confirmed, isNull);
    await tester.tap(find.text('打开主页'));
    await tester.pumpAndSettle();
    expect(confirmed?.route.id, '42');
  });

  testWidgets('read error is distinct from absent watermark', (tester) async {
    await open(tester, (_) async => throw const FormatException('原图过大'));
    await tester.pumpAndSettle();
    expect(find.text('检查失败：原图过大'), findsOneWidget);
    expect(find.text('没有已知的盲水印'), findsNothing);
    expect(find.text('打开主页'), findsNothing);
  });

  testWidgets(
    'cancel while loading cancels the request and ignores late result',
    (tester) async {
      final pending = Completer<BlindWatermarkContent?>();
      late CancelToken token;
      await open(tester, (cancel) {
        token = cancel;
        return pending.future;
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('正在读取原图并检查盲水印…'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(token.isCancelled, isTrue);
      pending.complete(const BlindWatermarkContent(raw: 'late', uid: 42));
      await tester.pumpAndSettle();
      expect(find.text('late'), findsNothing);
      expect(find.text('打开主页'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
