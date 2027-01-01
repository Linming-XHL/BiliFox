import 'dart:io';

import 'package:bilifox/models/video/play/url.dart';
import 'package:bilifox/pages/setting/models/model.dart';
import 'package:bilifox/pages/setting/models/plugin_settings.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('bilifox-plugin-defaults-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'plugin and preference defaults agree without overriding explicit values',
    () async {
      final plugins = pluginSettings.whereType<SplitModel>();
      final sponsor = plugins.singleWhere(
        (m) => m.switchModel.setKey == SettingBoxKey.enableSponsorBlock,
      );
      final ripper = plugins.singleWhere(
        (m) => m.switchModel.setKey == SettingBoxKey.threadRipperEnabled,
      );
      expect(sponsor.switchModel.defaultVal, true);
      expect(ripper.switchModel.defaultVal, false);
      expect(ripper.switchModel.canConfigureWhenOff, true);
      expect(Pref.enableSponsorBlock, true);
      expect(Pref.threadRipperEnabled, false);
      expect(Pref.threadRipperAutoConcurrency, true);
      expect(Pref.threadRipperConcurrency, 8);
      await GStorage.setting.put(SettingBoxKey.enableSponsorBlock, false);
      await GStorage.setting.put(SettingBoxKey.threadRipperEnabled, true);
      expect(Pref.enableSponsorBlock, false);
      expect(Pref.threadRipperEnabled, true);
      await GStorage.setting.put(SettingBoxKey.threadRipperConcurrency, 999);
      expect(Pref.threadRipperConcurrency, 8);
      await GStorage.setting.delete(SettingBoxKey.enableSponsorBlock);
      expect(Pref.enableSponsorBlock, true);
    },
  );

  test('DRM and preview restrictions survive nested response metadata', () {
    final data = PlayUrlModel.fromJson({
      'accept_description': ['专属视频试看'],
    });
    expect(data.isPreview, true);
    expect(data.isDrm, false);
    data.applyPlaybackRestrictions({'is_drm': 1, 'is_preview': false});
    expect(data.isDrm, true);
    expect(data.isPreview, true);
    final ordinary = PlayUrlModel.fromJson({'is_drm': false, 'is_preview': 0});
    expect(ordinary.isDrm, false);
    expect(ordinary.isPreview, false);
  });
}
