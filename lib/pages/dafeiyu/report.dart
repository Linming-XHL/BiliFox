import 'package:bilifox/services/dafeiyu/deepseek.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:flutter/material.dart';

Future<void> showFishReport(
  BuildContext context, {
  required FishAccount account,
  required FishResult result,
  String text = '',
  String? detail,
  bool protected = false,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 620),
  builder: (_) => _FishReport(
    account: account,
    result: result,
    text: text,
    detail: detail,
    protected: protected,
  ),
);

class _FishReport extends StatefulWidget {
  const _FishReport({
    required this.account,
    required this.result,
    required this.text,
    required this.detail,
    required this.protected,
  });

  final FishAccount account;
  final FishResult result;
  final String text;
  final String? detail;
  final bool protected;

  @override
  State<_FishReport> createState() => _FishReportState();
}

class _FishReportState extends State<_FishReport> {
  bool _checking = false;
  String? _error;
  FishAiResult? _ai;

  Future<void> _check() async {
    final key = DafeiyuPrefs.apiKey;
    if (key.isEmpty) {
      setState(() => _error = '请先在「插件 → 大肥鱼消除计划」填写本次运行的 API Key。');
      return;
    }
    final payload = DafeiyuDeepSeek.excerpt(widget.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('发送给 DeepSeek 精判？'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('仅发送下方文本，不附带昵称、UID、Cookie 或头像。请求可能产生费用。'),
              const SizedBox(height: 12),
              SelectableText(payload),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('发送'),
          ),
        ],
      ),
    );
    if (ok != true ||
        !mounted ||
        !DafeiyuPrefs.enabled ||
        key != DafeiyuPrefs.apiKey) {
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      _ai = await DafeiyuDeepSeek.inspect(key, payload);
    } catch (_) {
      _error = '精判失败。请检查网络、密钥和额度；本地判定未改变。';
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _setLocal({required bool allow}) async {
    await DafeiyuPrefs.setList({
      widget.account.id: widget.account.name,
    }, allow: allow);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final score = widget.result.score;
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .78,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text('大肥鱼消除计划', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('${widget.account.name} · 离线规则 $score / 99'),
            if (widget.detail case final detail?) Text(detail),
            const SizedBox(height: 8),
            const Text('分数反映规则命中，不证明评论由 AI 发布。'),
            const Divider(),
            if (widget.result.reasons.isEmpty) const Text('没有命中可显示的离线规则。'),
            for (final reason in widget.result.reasons)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(reason.label),
                trailing: Text(
                  reason.weight > 0 ? '+${reason.weight}' : '${reason.weight}',
                  style: TextStyle(
                    color: reason.weight > 0 ? colors.tertiary : colors.primary,
                  ),
                ),
              ),
            if (widget.text.trim().isNotEmpty) ...[
              OutlinedButton.icon(
                onPressed: _checking ? null : _check,
                icon: const Icon(Icons.auto_awesome_outlined),
                label: Text(_checking ? 'DeepSeek 精判中…' : '用 DeepSeek 精判这段文本'),
              ),
              if (_ai case final result?)
                Text('DeepSeek 参考分：${result.score}/100\n${result.reason}'),
              if (_error case final error?)
                Text(error, style: TextStyle(color: colors.error)),
            ],
            if (!widget.protected)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => _setLocal(allow: true),
                    child: const Text('加入白名单'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _setLocal(allow: false),
                    child: const Text('本地隐藏该账号'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
