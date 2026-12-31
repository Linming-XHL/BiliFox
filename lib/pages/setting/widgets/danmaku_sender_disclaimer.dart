import 'dart:async';

import 'package:material_ui/material_ui.dart';

Future<bool> showDanmakuSenderDisclaimer(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => const _DanmakuSenderDisclaimer(),
    ) ??
    false;

class _DanmakuSenderDisclaimer extends StatefulWidget {
  const _DanmakuSenderDisclaimer();

  @override
  State<_DanmakuSenderDisclaimer> createState() =>
      _DanmakuSenderDisclaimerState();
}

class _DanmakuSenderDisclaimerState extends State<_DanmakuSenderDisclaimer> {
  int _remaining = 5;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _remaining--);
      if (_remaining == 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('免责声明'),
    scrollable: true,
    content: const Text(
      '显示弹幕发送者的功能存在争议，请尊重他人隐私，切勿用于骚扰或其他不当行为。'
      '使用本功能造成的不良影响由用户自行承担，开发者不承担相关责任。\n\n'
      '仅在有可靠且公开的发送者身份时显示；普通视频弹幕可能不提供身份，直播中已公开的发送者名称可以显示。'
      '显示的信息可能不完整、过期或存在误差，匿名哈希存在碰撞，不能作为确认身份或举报他人的唯一依据。\n\n'
      '本功能未来可能被弃用，不对可用性提供保证。',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(
          '取消',
          style: TextStyle(color: ColorScheme.of(context).outline),
        ),
      ),
      TextButton(
        onPressed: _remaining == 0 ? () => Navigator.pop(context, true) : null,
        child: Text(_remaining > 0 ? '同意并开启（$_remaining 秒）' : '同意并开启'),
      ),
    ],
  );
}
