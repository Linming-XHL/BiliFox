/// 大肥鱼消除计划 · 评论区 DeepSeek 精判入口。
///
/// 无论手动还是自动，发送前都先把**实际发送的 JSON 原文**展示给用户确认。
/// 自动精判只是免去「逐条点按钮」，不改「必须确认实际发送文本」这一约束。
library;

import 'package:bilifox/common/widgets/dialog/dialog.dart';
import 'package:bilifox/services/dafeiyu/deepseek.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/session.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 需要精判的账号（分数落在自动区间内、未白名单、非大肥鱼已确定）。
///
/// [auto] 为 true 时按自动区间 [aiAutoMin, aiAutoMax] 过滤；false 时
/// 取本页所有已判定账号。
List<FishAccountState> aiCandidates(
  DafeiyuSession session, {
  required bool auto,
}) {
  final out = <FishAccountState>[];
  for (final state in session.accounts) {
    final id = state.account.id;
    if (DafeiyuPrefs.isAllowed(id)) continue;
    if (session.verdictOfAccount(id) == null) continue;
    final score = state.verdict?.score ?? 0;
    if (auto &&
        (score < DafeiyuPrefs.aiAutoMin || score >= DafeiyuPrefs.aiAutoMax)) {
      continue;
    }
    out.add(state);
  }
  return out;
}

/// 构造待发送项（昵称、等级、签名、离线分、理由、最多 3 条评论）。
List<FishAiItem> buildAiItems(
  DafeiyuSession session,
  List<FishAccountState> states,
) {
  return [
    for (final state in states)
      buildItem(
        state.account,
        [
          for (final replyId in state.replyIds)
            if (session.replyById(replyId) case final reply?) reply.toComment(),
        ],
        state.verdict ?? const FishVerdict(score: 0, rawScore: 0, reasons: []),
      ),
  ];
}

/// 展示实际发送文本并取得确认后执行精判，回填结果。
///
/// 返回是否实际发起并成功回填了精判。
Future<bool> runCommentAiJudge(
  BuildContext context,
  DafeiyuSession session, {
  required bool auto,
}) async {
  if (!DafeiyuPrefs.aiEnabled || !session.enabled) return false;
  final candidates = aiCandidates(session, auto: auto);
  if (candidates.isEmpty) return false;

  final items = buildAiItems(session, candidates);
  final request = buildRequest(items);
  if (!context.mounted) return false;

  final ok = await showConfirmDialog(
    context: context,
    title: Text(
      auto
          ? '自动精判：确认发送 ${items.length} 个账号的资料？'
          : 'DeepSeek 精判 ${items.length} 个账号？',
    ),
    content: Text(
      '${auto ? '这些账号的离线分数落在 20~85 之间。\n\n' : ''}'
      '将发送以下 JSON 原文到 api.deepseek.com：\n\n'
      '${request.body}\n\n'
      '不会发送你的登录信息、Cookie 或其他账号资料。',
    ),
  );
  if (!ok || !context.mounted) return false;

  SmartDialog.showLoading(msg: 'DeepSeek 精判中…');
  final result = await evaluate(request);
  SmartDialog.dismiss();
  if (!context.mounted) return false;
  if (!result.ok) {
    SmartDialog.showToast(result.error ?? '精判失败');
    return false;
  }
  for (final r in result.results) {
    session.applyAiResult(r.id, r.score, r.reason);
  }
  SmartDialog.showToast('精判完成：${result.results.length} 个账号');
  return true;
}
