import 'dart:async';

import 'package:bilifox/models/common/setting_type.dart';
import 'package:bilifox/pages/setting/models/model.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

// Keep widget-clock tests deterministic. Persistent import/export is covered
// with real Hive boxes in storage_import_test.dart.
class _MemoryBox extends Fake implements Box<dynamic> {
  final _values = <dynamic, dynamic>{};
  final _events = StreamController<BoxEvent>.broadcast();

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _values.containsKey(key) ? _values[key] : defaultValue;
  @override
  bool containsKey(dynamic key) => _values.containsKey(key);
  @override
  Future<void> put(dynamic key, dynamic value) async {
    _values[key] = value;
    _events.add(BoxEvent(key, value, false));
  }

  @override
  Stream<BoxEvent> watch({dynamic key}) => key == null
      ? _events.stream
      : _events.stream.where((event) => event.key == key);
  @override
  Future<int> clear() async {
    final keys = _values.keys.toList();
    _values.clear();
    for (final key in keys) {
      _events.add(BoxEvent(key, null, true));
    }
    return keys.length;
  }

  @override
  Future<void> close() => _events.close();
}

const _key = SettingBoxKey.showDanmakuSender;
const _title = '显示弹幕发送者';

SwitchModel _model() => SettingType.dmSetting.settings
    .whereType<SwitchModel>()
    .singleWhere((model) => model.setKey == _key);

Future<void> _show(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: _model().widget)));
  await tester.pumpAndSettle();
}

Finder get _consentButton => find.byWidgetPredicate(
  (widget) =>
      widget is TextButton &&
      widget.child is Text &&
      (widget.child as Text).data!.startsWith('同意并开启'),
);

void main() {
  setUpAll(() => GStorage.setting = _MemoryBox());
  setUp(() async => GStorage.setting.clear());
  tearDownAll(() => GStorage.setting.close());

  test('default off and malformed values fail closed', () async {
    expect(_model().title, _title);
    expect(_model().defaultVal, isFalse);
    expect(GStorage.setting.containsKey(_key), isFalse);
    expect(Pref.showDanmakuSender, isFalse);
    for (final invalid in [null, 'true', 1]) {
      await GStorage.setting.put(_key, invalid);
      expect(Pref.showDanmakuSender, isFalse);
    }
    await GStorage.setting.put(_key, true);
    expect(Pref.showDanmakuSender, isTrue);
  });

  testWidgets('cancel before five seconds never enables; retry resets timer', (
    tester,
  ) async {
    await _show(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('免责声明'), findsOneWidget);
    expect(tester.widget<TextButton>(_consentButton).onPressed, isNull);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.widget<TextButton>(_consentButton).onPressed, isNull);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(Pref.showDanmakuSender, isFalse);
    expect(GStorage.setting.containsKey(_key), isFalse);

    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();
    expect(find.text('同意并开启（5 秒）'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('consent after five seconds enables; disabling is immediate', (
    tester,
  ) async {
    await _show(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    expect(tester.widget<TextButton>(_consentButton).onPressed, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<TextButton>(_consentButton).onPressed, isNotNull);

    await tester.tap(_consentButton);
    await tester.pumpAndSettle();
    expect(Pref.showDanmakuSender, isTrue);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text('免责声明'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(Pref.showDanmakuSender, isFalse);
    expect(find.text('免责声明'), findsNothing);
  });

  testWidgets('back or route disposal before confirmation leaves setting off', (
    tester,
  ) async {
    await _show(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(Pref.showDanmakuSender, isFalse);
    expect(GStorage.setting.containsKey(_key), isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    expect(Pref.showDanmakuSender, isFalse);
    expect(tester.takeException(), isNull);
  });
}
