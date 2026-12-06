/// 名单导入导出测试：内置通道的数据格式、容量拒绝、双向互斥。
library;

import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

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

void main() {
  late _MemoryBox setting;
  late _MemoryBox cache;

  setUp(() {
    setting = _MemoryBox({});
    cache = _MemoryBox({});
    DafeiyuPrefs.bind(setting: setting, localCache: cache);
  });

  test('导出结构包含 hidden 与 allowed', () {
    final data = DafeiyuPrefs.exportLists();
    expect(data.containsKey('hidden'), isTrue);
    expect(data.containsKey('allowed'), isTrue);
  });

  test('导入本项目格式：写入名单并能再次导出', () async {
    final payload = {
      'hidden': {
        '100': {'n': '小明的鲸鲸', 's': 88},
      },
      'allowed': {
        '200': {'n': '路人'},
      },
    };
    final result = await DafeiyuPrefs.importLists(payload);
    expect(result.accepted, isTrue);
    expect(DafeiyuPrefs.isHidden('100'), isTrue);
    expect(DafeiyuPrefs.isAllowed('200'), isTrue);
    expect(DafeiyuPrefs.exportLists()['hidden'], isA<Map>());
  });

  test('兼容上游 blocklist / whitelist 键名与字符串简写', () async {
    final result = await DafeiyuPrefs.importLists({
      'blocklist': {'101': '大肥鱼'},
      'whitelist': {'102': '真人'},
    });
    expect(result.accepted, isTrue);
    expect(DafeiyuPrefs.hidden['101']?.name, '大肥鱼');
    expect(DafeiyuPrefs.allowed['102']?.name, '真人');
  });

  test('合并模式保留旧条目，覆盖模式丢弃旧条目', () async {
    await DafeiyuPrefs.applyBatch(
      [const FishListEntry(id: '1', name: '旧条目')],
      allow: false,
    );
    await DafeiyuPrefs.importLists({
      'hidden': {
        '2': {'n': '新条目'},
      },
    }, merge: true);
    expect(DafeiyuPrefs.isHidden('1'), isTrue);
    expect(DafeiyuPrefs.isHidden('2'), isTrue);

    await DafeiyuPrefs.importLists({
      'hidden': {
        '3': {'n': '另一个'},
      },
    }, merge: false);
    expect(DafeiyuPrefs.isHidden('1'), isFalse);
    expect(DafeiyuPrefs.isHidden('3'), isTrue);
  });

  test('导入两侧同一 mid 时 hidden 优先且互斥', () async {
    await DafeiyuPrefs.importLists({
      'hidden': {
        '5': {'n': '同一账号'},
      },
      'allowed': {
        '5': {'n': '同一账号'},
      },
    });
    expect(DafeiyuPrefs.isHidden('5'), isTrue);
    expect(DafeiyuPrefs.isAllowed('5'), isFalse);
  });

  test('导入格式错误时拒绝', () async {
    final result = await DafeiyuPrefs.importLists('not a map');
    expect(result.accepted, isFalse);
  });
}
