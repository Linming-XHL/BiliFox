import 'dart:convert';
import 'dart:io';

import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('bilifox-settings-test-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
  });

  setUp(() async {
    await Future.wait([GStorage.setting.clear(), GStorage.video.clear()]);
    await GStorage.setting.put('old-setting', true);
    await GStorage.video.put('old-video', 1);
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('settings import replaces both boxes from valid data', () async {
    await GStorage.importAllJsonSettings({
      'setting': {'new-setting': false},
      'video': {'new-video': 2},
    });
    expect(GStorage.setting.toMap(), {'new-setting': false});
    expect(GStorage.video.toMap(), {'new-video': 2});
  });

  test('sender disclosure consent is not backed up or restored', () async {
    const key = SettingBoxKey.showDanmakuSender;
    await GStorage.setting.put(key, true);
    final exported = jsonDecode(GStorage.exportAllSettings()) as Map;
    expect((exported['setting'] as Map).containsKey(key), isFalse);
    await GStorage.importAllJsonSettings({
      'setting': {key: true, 'new-setting': false},
      'video': {'new-video': 2},
    });
    expect(GStorage.setting.containsKey(key), isFalse);
    expect(GStorage.setting.get('new-setting'), false);
    expect(GStorage.video.get('new-video'), 2);
  });

  test('malformed settings import leaves both boxes untouched', () async {
    expect(
      () => GStorage.importAllJsonSettings({
        'setting': {'new-setting': false},
        'video': 'invalid',
      }),
      throwsArgumentError,
    );
    expect(GStorage.setting.toMap(), {'old-setting': true});
    expect(GStorage.video.toMap(), {'old-video': 1});
  });
}
