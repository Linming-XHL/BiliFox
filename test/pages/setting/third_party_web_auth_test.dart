import 'dart:io';

import 'package:bilifox/models/common/setting_type.dart';
import 'package:bilifox/pages/setting/models/model.dart';
import 'package:bilifox/pages/setting/widgets/switch_item.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _key = SettingBoxKey.allowThirdPartyWebAuth;
const _title = '允许第三方网页登录联动';

SwitchModel _model() => SettingType.privacySetting.settings
    .whereType<SwitchModel>()
    .singleWhere((model) => model.setKey == _key);

Future<void> _show(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: _model().widget)));
  await tester.pumpAndSettle();
}

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('bilifox-web-auth-test-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  setUp(() async {
    await GStorage.setting.clear();
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'privacy setting is off by default and only explicit true enables it',
    () async {
      final model = _model();
      expect(model.title, _title);
      expect(model.defaultVal, isFalse);
      expect(model.subtitle, contains('确认授权'));
      expect(model.subtitle, contains('不直接共享'));
      expect(Pref.allowThirdPartyWebAuth, isFalse);
      expect(GStorage.setting.containsKey(_key), isFalse);

      for (final invalid in [null, 'true', 1]) {
        await GStorage.setting.put(_key, invalid);
        expect(Pref.allowThirdPartyWebAuth, isFalse);
      }
      await GStorage.setting.put(_key, true);
      expect(Pref.allowThirdPartyWebAuth, isTrue);
      await GStorage.setting.put(_key, false);
      expect(Pref.allowThirdPartyWebAuth, isFalse);
    },
  );

  testWidgets('privacy switch persists opt-in and opt-out', (tester) async {
    await _show(tester);
    final row = find.byWidgetPredicate(
      (widget) => widget is SetSwitchItem && widget.setKey == _key,
    );
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    expect(find.text(_title), findsOneWidget);
    expect(tester.widget<Switch>(toggle).value, isFalse);

    Future<void> tapToggle() async {
      await tester.runAsync(() async {
        await tester.tap(toggle);
        await GStorage.setting.flush();
      });
      await tester.pumpAndSettle();
    }

    await tapToggle();
    expect(GStorage.setting.get(_key), isTrue);
    expect(Pref.allowThirdPartyWebAuth, isTrue);
    expect(tester.widget<Switch>(toggle).value, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await _show(tester);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    await tapToggle();
    expect(GStorage.setting.get(_key), isFalse);
    expect(Pref.allowThirdPartyWebAuth, isFalse);
    expect(tester.widget<Switch>(toggle).value, isFalse);
  });

  testWidgets('malformed imported value never turns authorization on', (
    tester,
  ) async {
    await tester.runAsync(() => GStorage.setting.put(_key, 'true'));
    await _show(tester);
    expect(Pref.allowThirdPartyWebAuth, isFalse);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(tester.takeException(), isNull);
  });
}
