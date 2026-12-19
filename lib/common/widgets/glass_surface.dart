import 'dart:async';
import 'dart:ui' as ui;

import 'package:bilifox/utils/extension/theme_ext.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';

/// 导航和共享材质共用一份状态。仅在支持实时背景折射的 Impeller 上加载，
/// 避免在 Skia 上逐帧截取页面。
class GlassScope extends StatefulWidget {
  const GlassScope({super.key, required this.child});

  final Widget child;

  static bool floatingNavBarOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_GlassSettings>()
          ?.floatingNavBar ??
      false;

  static bool activeOf(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<_GlassSettings>()?.active ??
          false) &&
      !MediaQuery.highContrastOf(context) &&
      TickerMode.valuesOf(context).enabled;

  @override
  State<GlassScope> createState() => _GlassScopeState();
}

class _GlassScopeState extends State<GlassScope> {
  late final StreamSubscription<void> _subscription;
  late bool _floatingNavBar;
  bool _requested = false;
  bool _active = false;

  @override
  void initState() {
    super.initState();
    _readPreferences();
    _subscription = GStorage.setting
        .watch()
        .where(
          (event) =>
              event.key == SettingBoxKey.floatingNavBar ||
              event.key == SettingBoxKey.liquidGlass,
        )
        .listen((_) {
          setState(_readPreferences);
        });
  }

  void _readPreferences() {
    _floatingNavBar = Pref.floatingNavBar;
    final requested =
        Pref.liquidGlass && ui.ImageFilter.isShaderFilterSupported;
    if (requested == _requested) return;
    _requested = requested;
    _active = false;
    if (requested) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      // 将模糊合并到库的折射着色器中，避免每个表面额外读取一次背景。
      LiquidGlassConfiguration.blurMethod = .shader;
      await LiquidGlassShaders.ensureLoaded();
    } catch (error) {
      debugPrint('Liquid glass unavailable: $error');
      return;
    }
    if (mounted && _requested && Pref.liquidGlass) {
      setState(() => _active = true);
    }
  }

  // 回退只影响本次运行，用户重新打开开关后可以重试。
  void _fallback() {
    if (_active) setState(() => _active = false);
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _GlassSettings(
    floatingNavBar: _floatingNavBar,
    active: _active,
    onSlowFrames: _fallback,
    child: _GlassComponentTheme(child: widget.child),
  );
}

class _GlassSettings extends InheritedWidget {
  const _GlassSettings({
    required this.floatingNavBar,
    required this.active,
    required this.onSlowFrames,
    required super.child,
  });

  final bool floatingNavBar;
  final bool active;
  final VoidCallback onSlowFrames;

  @override
  bool updateShouldNotify(_GlassSettings oldWidget) =>
      floatingNavBar != oldWidget.floatingNavBar || active != oldWidget.active;
}

/// Dense controls share a tinted surface treatment rather than opening a
/// separate backdrop pass for every item in a list.
class _GlassComponentTheme extends StatelessWidget {
  const _GlassComponentTheme({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!GlassScope.activeOf(context)) return child;

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rim = BorderSide(color: colors.outlineVariant.withValues(alpha: .64));
    final panel = colors.surfaceContainerHigh.withValues(alpha: .96);
    final control = colors.surfaceContainerHighest.withValues(alpha: .82);

    RoundedRectangleBorder shape(double radius) => RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: rim,
    );

    ButtonStyle button(ButtonStyle? base) =>
        (base ?? const ButtonStyle()).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.disabled) ? BorderSide.none : rim,
          ),
        );

    return Theme(
      data: theme.copyWith(
        cardTheme: theme.cardTheme.copyWith(
          color: panel,
          surfaceTintColor: Colors.transparent,
          shape: shape(16),
        ),
        dialogTheme: theme.dialogTheme.copyWith(
          backgroundColor: panel,
          surfaceTintColor: Colors.transparent,
          shape: shape(24),
        ),
        bottomSheetTheme: theme.bottomSheetTheme.copyWith(
          backgroundColor: panel,
          modalBackgroundColor: panel,
          surfaceTintColor: Colors.transparent,
        ),
        popupMenuTheme: theme.popupMenuTheme.copyWith(
          color: panel,
          surfaceTintColor: Colors.transparent,
          shape: shape(14),
        ),
        menuTheme: MenuThemeData(
          style: (theme.menuTheme.style ?? const MenuStyle()).copyWith(
            backgroundColor: WidgetStatePropertyAll(panel),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            shape: WidgetStatePropertyAll(shape(14)),
          ),
        ),
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: control,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: button(theme.filledButtonTheme.style),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: button(theme.elevatedButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: button(theme.outlinedButtonTheme.style),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: button(theme.segmentedButtonTheme.style),
        ),
        floatingActionButtonTheme: theme.floatingActionButtonTheme.copyWith(
          shape: shape(18),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: control,
          side: rim,
        ),
        listTileTheme: theme.listTileTheme.copyWith(
          selectedTileColor: colors.secondaryContainer.withValues(alpha: .72),
        ),
        sliderTheme: theme.sliderTheme.copyWith(
          inactiveTrackColor: colors.outlineVariant.withValues(alpha: .72),
        ),
        switchTheme: theme.switchTheme.copyWith(
          trackOutlineColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.disabled) ? null : rim.color,
          ),
        ),
      ),
      child: child,
    );
  }
}

/// 只替换组件边界内的背景，保留前景控件的焦点和原有手势。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required Decoration this.decoration,
    required this.radius,
    required this.child,
  }) : color = null;

  const GlassSurface.material({
    super.key,
    required Color this.color,
    required this.radius,
    required this.child,
  }) : decoration = null;

  const GlassSurface.appBar({super.key, required AppBar this.child})
    : decoration = null,
      color = null,
      radius = 16;

  final Decoration? decoration;
  final Color? color;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_GlassSettings>();
    final active = scope != null && GlassScope.activeOf(context);
    Widget content = child;
    if (color != null) {
      content = Material(
        color: active ? Colors.transparent : color,
        borderRadius: BorderRadius.circular(radius),
        child: child,
      );
    } else if (decoration == null) {
      final theme = AppBarTheme.of(context);
      final brightness = ColorScheme.of(context).brightness;
      content = AppBarTheme(
        data: active
            ? theme.copyWith(
                backgroundColor: Colors.transparent,
                // AppBar 会把透明色当作黑色。状态栏图标应与玻璃下的主题匹配。
                systemOverlayStyle:
                    theme.systemOverlayStyle ??
                    SystemUiOverlayStyle(
                      statusBarColor: Colors.transparent,
                      statusBarBrightness: brightness,
                      statusBarIconBrightness: brightness.reverse,
                    ),
              )
            : theme,
        child: child,
      );
    }

    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        if (active)
          Positioned.fill(
            child: IgnorePointer(
              child: _GlassLens(
                radius: radius,
                onSlowFrames: scope.onSlowFrames,
              ),
            ),
          )
        else if (decoration != null)
          Positioned.fill(child: DecoratedBox(decoration: decoration!)),
        content,
      ],
    );
  }
}

class _GlassLens extends StatefulWidget {
  const _GlassLens({required this.radius, required this.onSlowFrames});

  final double radius;
  final VoidCallback onSlowFrames;

  @override
  State<_GlassLens> createState() => _GlassLensState();
}

class _GlassLensState extends State<_GlassLens> {
  int _slowFrames = 0;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  // 只在当前页面有玻璃时观察栅格耗时。连续 24 帧低于 30 fps 才回退，
  // 避免首次加载着色器或偶发慢帧触发。
  void _onTimings(List<ui.FrameTiming> frames) {
    for (final frame in frames) {
      if (frame.rasterDuration.inMicroseconds >
          Duration.microsecondsPerSecond ~/ 30) {
        if (++_slowFrames == 24) {
          widget.onSlowFrames();
          return;
        }
      } else {
        _slowFrames = 0;
      }
    }
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final style = colors.isDark
        ? LiquidGlassTabBar.defaultDarkStyle
        : LiquidGlassTabBar.defaultStyle;
    return LiquidGlassLens(
      style: style.copyWith(
        shape: LiquidGlassShape(cornerRadius: widget.radius),
        color: colors.surfaceContainer.withValues(alpha: .76),
        shadow: const LiquidGlassShadow(
          blur: 6,
          opacity: .08,
          offset: Offset(0, 2),
        ),
      ),
    );
  }
}
