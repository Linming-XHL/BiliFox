/// 大肥鱼消除计划 · 空间鉴定报告弹窗。
///
/// 用 BiliFox 现有的 `AlertDialog` / 主题重做上游 `space.js` 的鉴定报告卡。
/// 不复刻印章、鲸鱼娘动画、粒子特效与音效。
library;

import 'dart:convert' show jsonEncode;

import 'package:bilifox/common/widgets/dialog/dialog.dart';
import 'package:bilifox/services/dafeiyu/deepseek.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/space_inspect.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 直接展示一份已有的空间鉴定报告（点击药丸时调用）。
Future<void> showDafeiyuSpaceReportDialog(
  BuildContext context, {
  required FishSpaceCard card,
  required FishSpaceReport report,
}) async {
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => _SpaceReportDialog(card: card, initial: report),
  );
}

/// 鉴定并展示报告（供手动「重新鉴定」入口调用）。
Future<void> showDafeiyuSpaceReport(
  BuildContext context, {
  required FishSpaceCard card,
}) async {
  SmartDialog.showLoading(msg: '正在鉴定…');
  FishSpaceReport report;
  try {
    report = await inspectSpace(
      card,
      avatarCheck: DafeiyuPrefs.avatarCheckActive,
    );
  } catch (e) {
    SmartDialog.dismiss();
    SmartDialog.showToast('鉴定失败：$e');
    return;
  }
  SmartDialog.dismiss();
  if (!context.mounted) return;
  await showDafeiyuSpaceReportDialog(context, card: card, report: report);
}

/// 空间鉴定结果药丸：极小圆角，显示「等级 + 分数」。
///
/// 内嵌在昵称行的等级徽章右侧（或 IP 属地旁），不单独浮在页面上。
/// 点击后展开完整鉴定报告。
class DafeiyuSpacePill extends StatelessWidget {
  const DafeiyuSpacePill({
    super.key,
    required this.report,
    required this.onTap,
  });

  final FishSpaceReport report;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final level = report.verdict.levelAt(DafeiyuPrefs.threshold);
    final (Color fg, Color bg) = switch (level) {
      FishLevel.fish => (
        colorScheme.onErrorContainer,
        colorScheme.errorContainer,
      ),
      FishLevel.suspect => (
        colorScheme.onTertiaryContainer,
        colorScheme.tertiaryContainer,
      ),
      FishLevel.human => (
        colorScheme.outline,
        colorScheme.surfaceContainerHighest,
      ),
    };
    return GestureDetector(
      behavior: .opaque,
      onTap: onTap,
      child: Container(
        padding: const .symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const .all(.circular(7)),
        ),
        child: Text(
          '${level.label} ${report.verdict.score}%',
          style: TextStyle(fontSize: 9, height: 1.1, color: fg),
        ),
      ),
    );
  }
}

class _SpaceReportDialog extends StatefulWidget {
  const _SpaceReportDialog({required this.card, required this.initial});

  final FishSpaceCard card;
  final FishSpaceReport initial;

  @override
  State<_SpaceReportDialog> createState() => _SpaceReportDialogState();
}

class _SpaceReportDialogState extends State<_SpaceReportDialog> {
  late FishSpaceReport _report;
  bool _aiLoading = false;

  @override
  void initState() {
    super.initState();
    _report = widget.initial;
  }

  String _fmtNum(int n) =>
      n >= 10000 ? '${(n / 10000).toStringAsFixed(1)}万' : '$n';

  FishLevel get _level => _report.verdict.levelAt(DafeiyuPrefs.threshold);

  Future<void> _runDeepSeek() async {
    if (!DafeiyuPrefs.aiEnabled) {
      SmartDialog.showToast('请先在设置里开启 DeepSeek 精判');
      return;
    }
    // 构造实际发送的文本（对应上游 profile），把头像地址按「看头像」开关决定。
    final profile = <String, dynamic>{
      'name': widget.card.name,
      'level': widget.card.level ?? 0,
      'sign': widget.card.sign ?? '',
      'fans': widget.card.fans,
      'archives': widget.card.archiveCount,
      'verify': widget.card.verifyDesc,
      'offlineScore': _report.verdict.score,
      'recentArchives': _report.archiveCount,
    };
    if (DafeiyuPrefs.aiVision && widget.card.avatar != null) {
      profile['avatar'] = widget.card.avatar;
    }
    final payload = jsonEncode(profile);
    final ok = await showConfirmDialog(
      context: context,
      title: const Text('发送以下资料给 DeepSeek？'),
      content: Text(
        '将发送：\n$payload\n\n'
        '${DafeiyuPrefs.aiVision ? '（含头像地址）\n\n' : ''}'
        '不会发送你的登录信息、Cookie 或其他账号资料。',
      ),
    );
    if (!ok || !context.mounted) return;

    setState(() => _aiLoading = true);
    final res = await judgeSpace(payload);
    if (!mounted) return;
    setState(() => _aiLoading = false);
    if (!res.ok || res.result == null) {
      SmartDialog.showToast(res.error ?? '精判失败');
      return;
    }
    final ai = res.result!;
    final blended = (_report.verdict.score * 0.3 + ai.score.clamp(0, 100) * 0.7)
        .round();
    setState(() {
      _report = FishSpaceReport(
        verdict: FishVerdict(
          score: blended.clamp(0, 99),
          rawScore: _report.verdict.rawScore,
          reasons: [
            ..._report.verdict.reasons,
            FishReason(
              weight: 0,
              why: 'DeepSeek：${ai.reason}（AI 概率 ${ai.score}%）',
              tag: 'ai',
            ),
          ],
          offlineScore: _report.verdict.score,
          aiScore: ai.score,
          aiReason: ai.reason,
        ),
        card: _report.card,
        archiveCount: _report.archiveCount,
        avatarBlue: _report.avatarBlue,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final score = _report.verdict.score;
    final verdict = _report.verdict;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.search),
          const SizedBox(width: 8),
          const Expanded(child: Text('大肥鱼鉴定报告')),
          Text(
            _level.label,
            style: TextStyle(
              color: switch (_level) {
                FishLevel.fish => theme.colorScheme.error,
                FishLevel.suspect => Colors.orange,
                FishLevel.human => Colors.green,
              },
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              ListTile(
                contentPadding: .zero,
                title: Text(widget.card.name),
                subtitle: Text(
                  'Lv${widget.card.level ?? 0} · ${_fmtNum(widget.card.fans)} 粉丝 · '
                  '投稿 ${widget.card.archiveCount}',
                ),
              ),
              if (widget.card.sign != null && widget.card.sign!.isNotEmpty)
                Text(
                  widget.card.sign!,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.outline,
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                '肥鱼浓度 $score%',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              LinearProgressIndicator(value: score / 100),
              const SizedBox(height: 12),
              if (_report.avatarBlue != null)
                Text(
                  '头像蓝色占比 ${(_report.avatarBlue! * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.outline,
                  ),
                ),
              const SizedBox(height: 8),
              Text('判定理由：', style: theme.textTheme.titleSmall),
              ...verdict.reasons.map(
                (r) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 32,
                        child: Text(
                          r.weight > 0 ? '+${r.weight}' : '${r.weight}',
                          style: TextStyle(
                            color: r.weight > 0
                                ? theme.colorScheme.error
                                : theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Expanded(child: Text(r.why)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (DafeiyuPrefs.aiEnabled && !_aiLoading)
          TextButton(
            onPressed: _runDeepSeek,
            child: const Text('DeepSeek 精判'),
          ),
        if (_aiLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
