/// 会话与名单测试：覆盖默认关闭、关闭时可配置、评论与楼中楼、白名单、
/// 名单未满时清场与撤销、名单超限时零改动。
library;

import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/session.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 内存版 Box，避免测试依赖真实文件系统。
class _MemoryBox extends Box<dynamic> {
  _MemoryBox(this._data);

  final Map<dynamic, dynamic> _data;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _data.containsKey(key) ? _data[key] : defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async => _data[key] = value;

  @override
  Future<void> delete(dynamic key) async => _data.remove(key);

  @override
  int get length => _data.length;

  @override
  Iterable<dynamic> get keys => _data.keys;

  @override
  bool containsKey(dynamic key) => _data.containsKey(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FishAccount _fish(String id, {String name = '小明的鲸鲸'}) =>
    FishAccount(id: id, name: name, level: 2);

FishAccount _human(String id, {String name = '路过的观众'}) =>
    FishAccount(id: id, name: name, level: 6);

FishReply _reply(
  String id,
  FishAccount account,
  String text, {
  String? rootId,
}) => FishReply(
  id: id,
  account: account,
  text: text,
  rootId: rootId,
  mentions: const [],
);

/// 一条足够判成大肥鱼的评论。
const _fishText = '本鲸住在 DSH，替主人刷视频（摇了摇尾巴）';

void main() {
  late Map<dynamic, dynamic> settingData;
  late Map<dynamic, dynamic> cacheData;

  setUp(() {
    settingData = {};
    cacheData = {};
    DafeiyuPrefs.bind(
      setting: _MemoryBox(settingData),
      localCache: _MemoryBox(cacheData),
    );
    DafeiyuPrefs.apiKey = '';
  });

  Future<void> enable() async {
    settingData[SettingBoxKey.enableDafeiyu] = true;
    DafeiyuPrefs.notifyToggle();
  }

  test('默认关闭：不检测、不收集评论', () {
    expect(DafeiyuPrefs.enabled, isFalse);
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);
    expect(session.replyCount, 0);
    expect(session.accountCount, 0);
    expect(session.levelOfReply('1'), isNull);
    expect(session.isHidden('1'), isFalse);
    expect(session.sweepTargets, isEmpty);
  });

  test('关闭时也能配置：设置与名单可读写', () async {
    expect(DafeiyuPrefs.enabled, isFalse);
    await DafeiyuPrefs.setMode(FishMode.fold);
    await DafeiyuPrefs.setThreshold(70);
    await DafeiyuPrefs.setHideMentions(true);
    expect(DafeiyuPrefs.mode, FishMode.fold);
    expect(DafeiyuPrefs.threshold, 70);
    expect(DafeiyuPrefs.hideMentions, isTrue);

    // 名单也能在关闭时写入
    final result = await DafeiyuPrefs.applyBatch(
      [const FishListEntry(id: '20', name: '小明的鲸鲸')],
      allow: false,
    );
    expect(result.accepted, isTrue);
    expect(DafeiyuPrefs.isHidden('20'), isTrue);

    // 但关闭时不产生判定
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);
    expect(session.levelOfReply('1'), isNull);
  });

  test('开启后评论与楼中楼都被判定', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100');
    final fishAcc = _fish('20');
    session.ingest([
      _reply('1', fishAcc, _fishText),
      _reply('2', _human('30'), '你是 AI 吧', rootId: '1'),
    ]);
    expect(session.replyCount, 2);
    expect(session.accountCount, 2);
    // 顶层评论判为大肥鱼
    expect(session.levelOfReply('1'), FishLevel.fish);
    // 楼中楼回复也能判定（属于人类账号）
    expect(session.levelOfReply('2'), isNotNull);
    // 楼中楼点名会让被点名者加分
    expect(
      session.verdictOfReply('1')!.reasons.map((e) => e.tag),
      contains('callout'),
    );
  });

  test('白名单：加入后不再判定、不再清场', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);
    expect(session.levelOfReply('1'), FishLevel.fish);

    await session.markHuman('20');
    expect(DafeiyuPrefs.isAllowed('20'), isTrue);
    expect(session.levelOfReply('1'), FishLevel.human);
    expect(session.sweepTargets, isEmpty);
    expect(session.isHidden('1'), isFalse);

    // 取消白名单后恢复判定
    await session.unmarkHuman('20');
    expect(DafeiyuPrefs.isAllowed('20'), isFalse);
    expect(session.levelOfReply('1'), FishLevel.fish);
  });

  test('名单未满：清场写入名单，撤销只移除本次新增', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100')
      ..ingest([
        _reply('1', _fish('20'), _fishText),
        _reply('2', _fish('21', name: '小红的肥鱼'), _fishText),
      ]);

    final preflight = await session.preflightSweep();
    expect(preflight.accepted, isTrue);

    final result = await session.sweep();
    expect(result.accepted, isTrue);
    expect(result.addedIds.toSet(), {'20', '21'});
    expect(session.isHidden('1'), isTrue);
    expect(session.isHidden('2'), isTrue);
    expect(DafeiyuPrefs.hidden.length, 2);

    // 撤销：评论恢复显示，名单回到空
    final undone = await session.undoLastSweep();
    expect(undone, isTrue);
    expect(session.isHidden('1'), isFalse);
    expect(session.isHidden('2'), isFalse);
    expect(DafeiyuPrefs.hidden, isEmpty);
  });

  test('撤销只移除本次新增项，保留此前已在名单里的账号', () async {
    await enable();
    // 账号 20 此前已在名单里
    await DafeiyuPrefs.applyBatch(
      [const FishListEntry(id: '20', name: '小明的鲸鲸')],
      allow: false,
    );
    final session = DafeiyuSession(page: '1:100')
      ..ingest([
        _reply('1', _fish('20'), _fishText),
        _reply('2', _fish('21', name: '小红的肥鱼'), _fishText),
      ]);

    final result = await session.sweep();
    expect(result.accepted, isTrue);
    // 本次只新增了 21
    expect(result.addedIds, ['21']);
    expect(DafeiyuPrefs.hidden.length, 2);

    await session.undoLastSweep();
    // 20 仍在名单里，21 被移除
    expect(DafeiyuPrefs.isHidden('20'), isTrue);
    expect(DafeiyuPrefs.isHidden('21'), isFalse);
  });

  test('名单已满：拒绝整批，零改动', () async {
    await enable();
    // 预置条目把名单填满
    final filler = [
      for (var i = 0; i < DafeiyuPrefs.listCapacity; i++)
        FishListEntry(id: '${1000 + i}', name: '旧鱼$i'),
    ];
    final seeded = await DafeiyuPrefs.applyBatch(filler, allow: false);
    expect(seeded.accepted, isTrue);
    expect(DafeiyuPrefs.hidden.length, DafeiyuPrefs.listCapacity);
    expect(DafeiyuPrefs.hiddenFull, isTrue);
    final before = Map<String, FishListEntry>.from(DafeiyuPrefs.hidden);

    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);

    final preflight = await session.preflightSweep();
    expect(preflight.accepted, isFalse);
    expect(preflight.reason, contains('已满'));

    final result = await session.sweep();
    expect(result.accepted, isFalse);
    // 零改动：评论没被隐藏，名单没有变化，旧条目没被挤掉
    expect(session.isHidden('1'), isFalse);
    expect(session.hiddenCount, 0);
    expect(DafeiyuPrefs.hidden.length, before.length);
    expect(DafeiyuPrefs.hidden.keys.toSet(), before.keys.toSet());
    expect(DafeiyuPrefs.isHidden('20'), isFalse);
  });

  test('本批将超限：拒绝整批，不挤掉旧条目', () async {
    await enable();
    // 只留 1 个空位
    final filler = [
      for (var i = 0; i < DafeiyuPrefs.listCapacity - 1; i++)
        FishListEntry(id: '${1000 + i}', name: '旧鱼$i'),
    ];
    await DafeiyuPrefs.applyBatch(filler, allow: false);
    expect(DafeiyuPrefs.hiddenRemaining, 1);
    final before = DafeiyuPrefs.hidden.keys.toSet();

    final session = DafeiyuSession(page: '1:100')
      ..ingest([
        _reply('1', _fish('20'), _fishText),
        _reply('2', _fish('21', name: '小红的肥鱼'), _fishText),
      ]);

    // 本批需要 2 条，剩余 1 条 → 拒绝
    final result = await session.sweep();
    expect(result.accepted, isFalse);
    expect(result.overflowBy, 1);
    expect(result.reason, contains('拒绝整批'));
    expect(session.isHidden('1'), isFalse);
    expect(session.isHidden('2'), isFalse);
    expect(DafeiyuPrefs.hidden.keys.toSet(), before);
    expect(DafeiyuPrefs.isHidden('20'), isFalse);
    expect(DafeiyuPrefs.isHidden('21'), isFalse);
  });

  test('已在名单里的账号不占新容量', () async {
    await enable();
    final filler = [
      for (var i = 0; i < DafeiyuPrefs.listCapacity - 1; i++)
        FishListEntry(id: '${1000 + i}', name: '旧鱼$i'),
    ];
    await DafeiyuPrefs.applyBatch(filler, allow: false);
    // 账号 20 已在名单里，剩余 1 个空位
    await DafeiyuPrefs.applyBatch(
      [const FishListEntry(id: '20', name: '小明的鲸鲸')],
      allow: false,
    );
    expect(DafeiyuPrefs.hiddenFull, isTrue);

    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);
    // 只有 20，它已在名单里 → 不需要新容量，可以清场
    final result = await session.sweep();
    expect(result.accepted, isTrue);
    expect(result.addedIds, isEmpty);
    expect(session.isHidden('1'), isTrue);
  });

  test('显示全部：本页恢复显示', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);
    await session.sweep();
    expect(session.isHidden('1'), isTrue);

    session.showAllReplies();
    expect(session.isHidden('1'), isFalse);
    expect(session.showAll, isTrue);
    // 显示全部后不再有清场目标
    expect(session.sweepTargets, isEmpty);
  });

  test('单条隐藏：确认前预检不改动状态', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);

    final preflight = await session.preflightSweep();
    expect(preflight.accepted, isTrue);
    // 预检不写名单、不隐藏
    expect(DafeiyuPrefs.hidden, isEmpty);
    expect(session.isHidden('1'), isFalse);

    final result = await session.hideAccount('20');
    expect(result.accepted, isTrue);
    expect(session.isHidden('1'), isTrue);
  });

  test('清场只改本地显示：战绩可回滚', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);

    expect(DafeiyuPrefs.stats.total, 0);
    await session.sweep();
    expect(DafeiyuPrefs.stats.total, 1);
    await session.undoLastSweep();
    expect(DafeiyuPrefs.stats.total, 0);
  });

  test('名单与白名单互斥', () async {
    final hidden = await DafeiyuPrefs.applyBatch(
      [const FishListEntry(id: '20', name: '小明的鲸鲸')],
      allow: false,
    );
    expect(hidden.accepted, isTrue);
    expect(DafeiyuPrefs.isHidden('20'), isTrue);

    final allowed = await DafeiyuPrefs.applyBatch(
      [const FishListEntry(id: '20', name: '小明的鲸鲸')],
      allow: true,
    );
    expect(allowed.accepted, isTrue);
    expect(DafeiyuPrefs.isAllowed('20'), isTrue);
    expect(DafeiyuPrefs.isHidden('20'), isFalse);
  });

  test('前科记忆按页面去重', () async {
    await DafeiyuPrefs.markSeen('20', '小明的鲸鲸', '1:100');
    expect(DafeiyuPrefs.priorPages('20', '1:100'), 0);
    await DafeiyuPrefs.markSeen('20', '小明的鲸鲸', '1:100');
    expect(DafeiyuPrefs.history['20']!.length, 1);
    await DafeiyuPrefs.markSeen('20', '小明的鲸鲸', '1:200');
    expect(DafeiyuPrefs.priorPages('20', '1:100'), 1);
  });

  test('重置后本页状态清空', () async {
    await enable();
    final session = DafeiyuSession(page: '1:100')
      ..ingest([_reply('1', _fish('20'), _fishText)]);
    await session.sweep();
    session.reset();
    expect(session.replyCount, 0);
    expect(session.hiddenCount, 0);
    expect(session.canUndo, isFalse);
  });
}
