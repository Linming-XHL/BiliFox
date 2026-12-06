import 'dart:io';

import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:bilifox/pages/dafeiyu/comments.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory temp;
  final reply = ReplyInfo(
    id: Int64(10),
    mid: Int64(20),
    member: Member(name: 'DeepSeek小肥鱼', level: Int64(1)),
    content: Content(message: '本鲸住在 DSH，替主人刷视频（摇了摇尾巴）'),
  );
  Widget page() => MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [
          DafeiyuSection(
            replies: [reply],
            page: '1:1000',
            child: SliverToBoxAdapter(
              child: DafeiyuCommentGuard(
                reply: reply,
                child: const Text('测试评论原文'),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('bilifox-fish-test-');
    Hive.init(temp.path);
    await Accounts.init();
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.localCache.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  testWidgets('默认关闭，不给评论加标签或清场入口', (tester) async {
    expect(DafeiyuPrefs.enabled, isFalse);
    await tester.pumpWidget(page());
    expect(find.text('测试评论原文'), findsOneWidget);
    expect(find.text('清场'), findsNothing);
    expect(find.textContaining('规则高分'), findsNothing);
  });

  testWidgets('静默模式可显示全部，白名单恢复原文', (tester) async {
    await tester.runAsync(() async {
      await GStorage.setting.put(SettingBoxKey.enableDafeiyu, true);
      await DafeiyuPrefs.setMode(FishMode.quiet);
    });
    await tester.pumpWidget(page());
    expect(find.text('测试评论原文'), findsNothing);
    await tester.tap(find.text('显示全部'));
    await tester.pumpAndSettle();
    expect(find.text('测试评论原文'), findsOneWidget);
    await tester.tap(find.text('恢复过滤'));
    await tester.pumpAndSettle();
    expect(find.text('测试评论原文'), findsNothing);

    await tester.runAsync(
      () => DafeiyuPrefs.setList({'20': 'DeepSeek小肥鱼'}, allow: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('测试评论原文'), findsOneWidget);
    expect(find.text('清场'), findsNothing);
  });
}
