import 'package:bilifox/common/widgets/dialog/dialog.dart';
import 'package:bilifox/common/widgets/flutter/list_tile.dart';
import 'package:bilifox/pages/setting/widgets/danmaku_sender_disclaimer.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class SetSwitchItem extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String setKey;
  final String? dependsOn;
  final bool defaultVal;
  final ValueChanged<bool>? onChanged;
  final bool needReboot;
  final Widget? leading;
  final void Function(BuildContext context)? onTap;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;
  final bool isSplit;

  /// 关闭时是否仍可点击进入详情页（默认 false，保持现有行为）。
  final bool canConfigureWhenOff;

  const SetSwitchItem({
    super.key,
    required this.title,
    this.subtitle,
    required this.setKey,
    this.dependsOn,
    this.defaultVal = false,
    this.onChanged,
    this.needReboot = false,
    this.leading,
    this.onTap,
    this.contentPadding,
    this.titleStyle,
    this.isSplit = false,
    this.canConfigureWhenOff = false,
  });

  @override
  State<SetSwitchItem> createState() => _SetSwitchItemState();
}

class _SetSwitchItemState extends State<SetSwitchItem> {
  // 外观页和设置搜索可以同时挂载。只在当前开关或其依赖改变时刷新。
  late final _changes = GStorage.setting.watch().where(
    (event) => event.key == widget.setKey || event.key == widget.dependsOn,
  );

  bool get _value {
    final value = GStorage.setting.get(widget.setKey);
    return value is bool ? value : widget.defaultVal;
  }

  bool get _enabled =>
      widget.dependsOn == null ||
      GStorage.setting.get(widget.dependsOn) == true;

  bool _confirmingDanmakuSender = false;

  Future<void> switchChange([bool? value]) async {
    if (!_enabled || _confirmingDanmakuSender) return;
    final item = widget;
    final val = value ?? !_value;

    if (val && item.setKey == SettingBoxKey.badCertificateCallback) {
      final confirmed = await showConfirmDialog(
        context: context,
        title: const Text('确定禁用 SSL 证书验证？'),
        content: const Text('禁用容易受到中间人攻击'),
      );
      if (!confirmed) return;
    }

    if (val && item.setKey == SettingBoxKey.showDanmakuSender && !_value) {
      _confirmingDanmakuSender = true;
      bool confirmed;
      try {
        confirmed = await showDanmakuSenderDisclaimer(context);
      } finally {
        _confirmingDanmakuSender = false;
      }
      if (!confirmed || !mounted || widget.setKey != item.setKey || !_enabled) {
        return;
      }
    }

    await GStorage.setting.put(item.setKey, val);

    item.onChanged?.call(val);
    if (item.needReboot) SmartDialog.showToast('重启生效');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: _changes,
      builder: (context, _) => _buildItem(context),
    );
  }

  Widget _buildItem(BuildContext context) {
    final val = _value;
    final enabled = _enabled;
    final theme = Theme.of(context);
    final titleStyle =
        widget.titleStyle ??
        theme.textTheme.titleMedium!.copyWith(
          color: widget.onTap != null && !val && !widget.canConfigureWhenOff
              ? theme.colorScheme.outline
              : null,
        );
    final subTitleStyle = theme.textTheme.labelMedium!.copyWith(
      color: enabled ? theme.colorScheme.outline : theme.disabledColor,
    );

    final switchBtn = Transform.scale(
      scale: 0.8,
      alignment: .centerRight,
      child: Switch(
        value: enabled && val,
        onChanged: enabled ? switchChange : null,
      ),
    );

    Widget child(Widget? trailing) => ListTile(
      contentPadding: widget.contentPadding,
      enabled:
          enabled &&
          (widget.onTap == null || val || widget.canConfigureWhenOff),
      onTap: !enabled
          ? null
          : widget.onTap == null
          ? switchChange
          : () => widget.onTap!(context),
      title: Text(
        widget.title,
        style: enabled
            ? titleStyle
            : titleStyle.copyWith(color: theme.disabledColor),
      ),
      subtitle: widget.subtitle != null
          ? Text(widget.subtitle!, style: subTitleStyle)
          : null,
      leading: widget.leading,
      trailing: trailing,
    );

    if (widget.isSplit) {
      return Row(
        children: [
          Expanded(child: child(null)),
          SizedBox(
            height: 25,
            child: VerticalDivider(
              width: 1,
              color: theme.colorScheme.outline.withValues(alpha: .3),
            ),
          ),
          Padding(
            padding: const .only(left: 4, right: 24),
            child: switchBtn,
          ),
        ],
      );
    }

    return child(switchBtn);
  }
}
