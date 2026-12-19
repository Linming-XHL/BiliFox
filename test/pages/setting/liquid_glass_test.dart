import 'dart:io';
import 'dart:ui' as ui;

import 'package:bilifox/common/widgets/floating_navigation_bar.dart';
import 'package:bilifox/common/widgets/flutter/list_tile.dart' as tiles;
import 'package:bilifox/common/widgets/glass_surface.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/simple_app_bar.dart';
import 'package:bilifox/pages/setting/models/style_settings.dart';
import 'package:bilifox/pages/setting/view.dart';
import 'package:bilifox/pages/setting/widgets/switch_item.dart';
import 'package:bilifox/pages/settings_search/view.dart';
import 'package:bilifox/utils/path_utils.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

const _floating = SettingBoxKey.floatingNavBar;
const _glass = SettingBoxKey.liquidGlass;

Finder _row(String key) => find.byWidgetPredicate(
  (widget) => widget is SetSwitchItem && widget.setKey == key,
);

Finder _switch(String key) =>
    find.descendant(of: _row(key), matching: find.byType(Switch));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.runAsync(() async {
    await tester.tap(target);
    await GStorage.setting.flush();
  });
  await tester.pumpAndSettle();
}

Future<void> _openSettings(WidgetTester tester, {bool wide = false}) async {
  await tester.binding.setSurfaceSize(Size(wide ? 1200 : 500, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    GetMaterialApp(
      builder: (_, child) => GlassScope(child: child!),
      home: const SettingPage(),
      getPages: [
        GetPage(name: '/settingsSearch', page: SettingsSearchPage.new),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('bilifox-glass-');
    appSupportDirPath = dir.path;
    downloadPath = dir.path;
    await GStorage.init();
  });
  setUp(() async {
    Get.testMode = true;
    await GStorage.setting.clear();
    // Seed preferences whose getters otherwise start unrelated disk writes
    // while the search index is being built under the fake test clock.
    await GStorage.setting.putAll({
      SettingBoxKey.horizontalScreen: false,
      SettingBoxKey.fullScreenMode: 0,
    });
  });
  tearDown(Get.reset);
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  testWidgets(
    'appearance keeps the disabled option directly below floating navigation',
    (tester) async {
      expect(Pref.floatingNavBar, isFalse);
      expect(Pref.liquidGlass, isFalse);
      await _openSettings(tester);
      await _tap(tester, find.text('外观设置'));
      await Scrollable.ensureVisible(
        tester.element(_row(_glass)),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      final titles = styleSettings.map((s) => s.title).toList();
      expect(titles.indexOf('液态玻璃'), titles.indexOf('悬浮底栏') + 1);
      expect(
        tester.getTopLeft(_row(_glass)).dy,
        tester.getBottomLeft(_row(_floating)).dy,
      );
      final tile = tester.widget<tiles.ListTile>(
        find.descendant(
          of: _row(_glass),
          matching: find.byType(tiles.ListTile),
        ),
      );
      expect(tile.enabled, isFalse);
      expect(tile.onTap, isNull);
      final title = tester.widget<Text>(find.text('液态玻璃'));
      expect(
        title.style!.color,
        Theme.of(tester.element(_row(_glass))).disabledColor,
      );
      final disabled = tester.widget<Switch>(_switch(_glass));
      expect(disabled.value, isFalse);
      expect(disabled.onChanged, isNull);
      await _tap(tester, find.text('液态玻璃'));
      await _tap(tester, _switch(_glass));
      expect(GStorage.setting.containsKey(_glass), isFalse);
      expect(find.byType(LiquidGlassLens), findsNothing);

      await _tap(tester, find.text('悬浮底栏'));
      expect(tester.widget<Switch>(_switch(_glass)).onChanged, isNotNull);
      await _tap(tester, _switch(_glass));
      expect(Pref.liquidGlass, isTrue);
      for (var i = 0; i < 2; i++) {
        await _tap(tester, _switch(_floating));
        expect(Pref.floatingNavBar, isFalse);
        expect(tester.widget<Switch>(_switch(_glass)).onChanged, isNull);
        expect(tester.widget<Switch>(_switch(_glass)).value, isFalse);
        expect(find.byType(LiquidGlassLens), findsNothing);
        await _tap(tester, find.text('液态玻璃'));
        expect(Pref.liquidGlass, isFalse);
        expect(GStorage.setting.get(_glass), isTrue);
        await _tap(tester, _switch(_floating));
        expect(tester.widget<Switch>(_switch(_glass)).value, isTrue);
      }

      final disk = await tester.runAsync(() async {
        final box = GStorage.setting;
        await box.flush();
        final bytes = await File(box.path!).readAsBytes();
        final copy = await Hive.openBox('reloaded', bytes: bytes);
        final values = (copy.get(_floating), copy.get(_glass));
        await copy.close();
        return values;
      });
      expect(disk, (true, true));
      await _tap(tester, find.text('液态玻璃'));
      expect(Pref.liquidGlass, isFalse);
      expect(find.byType(LiquidGlassLens), findsNothing);
    },
  );

  testWidgets('settings search honors upgrades and live dependency changes', (
    tester,
  ) async {
    await tester.runAsync(() => GStorage.setting.put(_floating, true));
    expect(Pref.liquidGlass, isFalse);
    await _openSettings(tester);
    await _tap(tester, find.text(' 搜索'));
    await tester.enterText(find.byType(TextField), '玻璃');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(_switch(_glass)).value, isFalse);
    await _tap(tester, find.text('液态玻璃'));
    expect(Pref.liquidGlass, isTrue);
    await tester.runAsync(() => GStorage.setting.put(_floating, false));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(_switch(_glass)).onChanged, isNull);
    await _tap(tester, _switch(_glass));
    expect(Pref.liquidGlass, isFalse);
    expect(GStorage.setting.get(_glass), isTrue);
    expect(find.byType(LiquidGlassLens), findsNothing);
  });

  testWidgets('returning from search updates the open appearance pane', (
    tester,
  ) async {
    await _openSettings(tester, wide: true);
    await _tap(tester, find.text('外观设置'));
    expect(tester.widget<Switch>(_switch(_floating)).value, isFalse);
    await _tap(tester, find.text(' 搜索'));
    await tester.enterText(find.byType(TextField), '悬浮底栏');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await _tap(tester, _switch(_floating));
    await _tap(tester, _switch(_glass));
    Get.back();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(_switch(_floating)).value, isTrue);
    expect(tester.widget<Switch>(_switch(_glass)).value, isTrue);
    await _tap(tester, _switch(_floating));
    expect(tester.widget<Switch>(_switch(_glass)).onChanged, isNull);
    expect(Pref.liquidGlass, isFalse);
    expect(GStorage.setting.get(_glass), isTrue);
  });

  testWidgets(
    'shared surfaces preserve content and navigation on both themes',
    (tester) async {
      await tester.runAsync(
        () => GStorage.setting.putAll({_floating: true, _glass: true}),
      );
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        var selected = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (_, child) => GlassScope(child: child!),
            home: SimpleScaffold(
              appBar: AppBar(title: const Text('header')),
              body: Column(
                children: [
                  const GlassSurface.material(
                    color: Colors.grey,
                    radius: 20,
                    child: Text('search'),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: 1000,
                      itemBuilder: (_, i) => Text('row $i'),
                    ),
                  ),
                  FloatingNavigationBar(
                    onDestinationSelected: (index) => selected = index,
                    destinations: const [
                      FloatingNavigationDestination(
                        icon: Icon(Icons.home),
                        label: 'home',
                      ),
                      FloatingNavigationDestination(
                        icon: Icon(Icons.person),
                        label: 'mine',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final supportsGlass = ui.ImageFilter.isShaderFilterSupported;
        expect(find.byType(GlassSurface), findsNWidgets(supportsGlass ? 2 : 3));
        expect(
          find.byType(LiquidGlassTabBar),
          supportsGlass ? findsOneWidget : findsNothing,
        );
        final effectiveTheme = Theme.of(tester.element(find.text('search')));
        expect(
          effectiveTheme.cardTheme.color,
          supportsGlass
              ? theme.colorScheme.surfaceContainerHigh.withValues(alpha: .96)
              : theme.cardTheme.color,
        );
        expect(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(GlassSurface),
          ),
          findsNothing,
        );
        expect(
          find.byType(LiquidGlassLens),
          supportsGlass ? findsWidgets : findsNothing,
        );
        final overlay = tester
            .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              ),
            )
            .value;
        expect(overlay.statusBarBrightness, theme.brightness);
        expect(
          overlay.statusBarIconBrightness,
          theme.brightness == Brightness.light
              ? Brightness.dark
              : Brightness.light,
        );
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        for (final lens in tester.widgetList<LiquidGlassLens>(
          find.descendant(
            of: find.byType(GlassSurface),
            matching: find.byType(LiquidGlassLens),
          ),
        )) {
          expect(lens.style.refractionIndex, greaterThan(1));
          expect(lens.style.liteGlass, isFalse);
          expect(
            lens.style.color,
            theme.colorScheme.surfaceContainer.withValues(alpha: .76),
          );
        }
        final bar = find.byType(FloatingNavigationBar);
        final bounds = tester.getRect(bar);
        await tester.tapAt(
          Offset(bounds.left + bounds.width * .75, bounds.top + 32),
        );
        expect(selected, 1);
        expect(find.text('header'), findsOneWidget);
        expect(find.text('search'), findsOneWidget);
      }
      await tester.runAsync(() => GStorage.setting.put(_floating, false));
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlassLens), findsNothing);
      expect(find.byType(LiquidGlassTabBar), findsNothing);
      expect(
        Theme.of(tester.element(find.text('search'))).cardTheme.color,
        ThemeData.dark().cardTheme.color,
      );
    },
  );

  testWidgets('player chrome and high contrast keep the original material', (
    tester,
  ) async {
    await tester.runAsync(
      () => GStorage.setting.putAll({_floating: true, _glass: true}),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => GlassScope(child: child!),
        home: const SimpleScaffold(
          appBar: SimpleAppBar(height: 32, brightness: Brightness.dark),
          body: Text('video'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GlassSurface), findsNothing);
    expect(find.byType(LiquidGlassLens), findsNothing);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => GlassScope(child: child!),
        home: SimpleScaffold(
          appBar: AppBar(title: const Text('header')),
          body: const Text('contents'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GlassSurface), findsOneWidget);
    expect(find.byType(LiquidGlassLens), findsNothing);
  });

  testWidgets('slow raster fallback is temporary and can be retried', (
    tester,
  ) async {
    await tester.runAsync(
      () => GStorage.setting.putAll({_floating: true, _glass: true}),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => GlassScope(child: child!),
        home: SimpleScaffold(
          appBar: AppBar(title: const Text('header')),
          body: const Text('contents'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassLens), findsOneWidget);
    final slow = ui.FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: 500,
      rasterStart: 500,
      rasterFinish: 50500,
      rasterFinishWallTime: 50500,
    );
    final report = tester.platformDispatcher.onReportTimings!;
    report([slow]);
    await tester.pump();
    expect(find.byType(LiquidGlassLens), findsOneWidget);
    report(List.filled(24, slow));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassLens), findsNothing);
    expect(Pref.liquidGlass, isTrue);
    for (final value in [false, true]) {
      await tester.runAsync(() => GStorage.setting.put(_glass, value));
      await tester.pumpAndSettle();
    }
    expect(find.byType(LiquidGlassLens), findsOneWidget);
  }, skip: !ui.ImageFilter.isShaderFilterSupported);
}
