/// 大肥鱼消除计划 · 评论区 UI 集成。
///
/// 用 BiliFox 现有的 Flutter 组件与主题重做上游 dafeiyu-cleaner
/// （MIT License，提交 32866038316f81d77557f20a213b8c3723bf9ce0）
/// 在 `src/comments.js` 里的评论区标记、折叠与清场交互。
/// 不嵌入任何扩展网页，也不复刻上游的鲸鱼娘形象、武器动画与音效。
///
/// 关闭时的行为：[DafeiyuSection] / [DafeiyuCommentGuard] 在插件未启用时
/// 直接返回 child，不做任何判定、不联网、不改动现有评论显示。
library;

import 'package:bilifox/common/widgets/badge.dart';
import 'package:bilifox/common/widgets/dialog/dialog.dart';
import 'package:bilifox/models/common/badge_type.dart';
import 'package:bilifox/pages/dafeiyu/ai_judge.dart';
import 'package:bilifox/services/dafeiyu/avatar.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/session.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 把一批评论喂给会话，并提供会话给子树。
///
/// 关闭时 [session] 不收集任何评论，`child` 原样渲染。
class DafeiyuSection extends StatefulWidget {
  const DafeiyuSection({
    super.key,
    required this.replies,
    required this.page,
    required this.child,
    this.upId,
  });

  /// 当前页面的评论（gRPC `ReplyInfo` 或已转换的 [FishReply]）。
  final List<FishReply> replies;

  /// 页面键，形如 `replyType:oid`。
  final String page;

  /// UP 主 mid。
  final String? upId;

  final Widget child;

  @override
  State<DafeiyuSection> createState() => _DafeiyuSectionState();
}

class _DafeiyuSectionState extends State<DafeiyuSection> {
  late DafeiyuSession _session;

  /// 本页是否已触发过自动精判（避免刷新/重建时重复弹窗）。
  bool _autoAiTriggered = false;

  @override
  void initState() {
    super.initState();
    _session = DafeiyuSession(page: widget.page, upId: widget.upId);
    _ingest();
    DafeiyuPrefs.revision.addListener(_onPrefsChanged);
    // 自动精判只在进出页面时安排一次（等首帧后再弹，避免 build 期间弹窗）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoAi());
  }

  @override
  void didUpdateWidget(DafeiyuSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _session
        ..reset()
        ..dispose();
      _session = DafeiyuSession(page: widget.page, upId: widget.upId);
    }
    _ingest();
  }

  @override
  void dispose() {
    DafeiyuPrefs.revision.removeListener(_onPrefsChanged);
    _session.dispose();
    super.dispose();
  }

  void _ingest() {
    if (!DafeiyuPrefs.enabled) return;
    _session.ingest(widget.replies);
    _fetchAvatars();
  }

  /// 头像蓝色占比：仅当总开关与头像检测都开时为未缓存的账号拉头像。
  /// 关闭任一开关时这里直接返回，不联网。
  Future<void> _fetchAvatars() async {
    if (!DafeiyuPrefs.avatarCheckActive) return;
    final targets = _session.avatarFetchTargets.toList();
    if (targets.isEmpty) return;
    await Future.wait(
      targets.map((entry) async {
        final ratio = await fetchAvatarBlue(entry.value);
        if (!mounted) return;
        _session.applyAvatarBlue(entry.key, ratio);
      }),
    );
  }

  /// 自动精判：开启后每个页面弹一次确认，列出实际发送文本，确认后发送。
  Future<void> _maybeAutoAi() async {
    if (!mounted || _autoAiTriggered) return;
    if (!DafeiyuPrefs.aiEnabled ||
        !DafeiyuPrefs.aiAuto ||
        !DafeiyuPrefs.enabled) {
      return;
    }
    _autoAiTriggered = true;
    await runCommentAiJudge(context, _session, auto: true);
  }

  void _onPrefsChanged() {
    if (!mounted) return;
    _ingest();
    _session.rejudgeAll();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!DafeiyuPrefs.enabled) return widget.child;
    return DafeiyuSessionScope(
      session: _session,
      child: widget.child,
    );
  }
}

/// 向子树暴露当前会话。
class DafeiyuSessionScope extends InheritedNotifier<DafeiyuSession> {
  const DafeiyuSessionScope({
    super.key,
    required DafeiyuSession session,
    required super.child,
  }) : super(notifier: session);

  /// 取当前会话；不在大肥鱼评论区里时返回 null。
  static DafeiyuSession? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DafeiyuSessionScope>()
      ?.notifier;

  @override
  bool updateShouldNotify(DafeiyuSessionScope oldWidget) =>
      oldWidget.notifier != notifier;
}

/// 单条评论的包装：加标签、折叠占位、隐藏。
///
/// 关闭或不在大肥鱼评论区时原样返回 [child]。
class DafeiyuCommentGuard extends StatelessWidget {
  const DafeiyuCommentGuard({
    super.key,
    required this.replyId,
    required this.accountId,
    required this.accountName,
    required this.child,
  });

  final String replyId;
  final String accountId;
  final String accountName;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final session = DafeiyuSessionScope.maybeOf(context);
    if (session == null || !DafeiyuPrefs.enabled) return child;

    if (session.isHidden(replyId)) {
      return _HiddenPlaceholder(
        replyId: replyId,
        accountName: accountName,
      );
    }
    if (session.shouldFold(replyId) || session.shouldHideMention(replyId)) {
      return _FoldedPlaceholder(
        replyId: replyId,
        accountName: accountName,
        mentionOnly: !session.shouldFold(replyId),
        child: child,
      );
    }

    return Column(
      crossAxisAlignment: .start,
      children: [
        _FishBadgeRow(
          replyId: replyId,
          accountId: accountId,
          accountName: accountName,
        ),
        child,
      ],
    );
  }
}

/// 标签行：等级徽标 + 分数，点开看判定理由。
class _FishBadgeRow extends StatelessWidget {
  const _FishBadgeRow({
    required this.replyId,
    required this.accountId,
    required this.accountName,
  });

  final String replyId;
  final String accountId;
  final String accountName;

  @override
  Widget build(BuildContext context) {
    final session = DafeiyuSessionScope.maybeOf(context);
    final verdict = session?.verdictOfReply(replyId);
    if (session == null || verdict == null) return const SizedBox.shrink();

    final level = verdict.levelAt(session.threshold);
    final colorScheme = ColorScheme.of(context);
    final allowed = DafeiyuPrefs.isAllowed(accountId);
    final inList = DafeiyuPrefs.isHidden(accountId);

    final (PBadgeType type, String label) = switch (level) {
      FishLevel.fish => (PBadgeType.error, '大肥鱼'),
      FishLevel.suspect => (PBadgeType.line_primary, '疑似肥鱼'),
      FishLevel.human => (PBadgeType.secondary, '人类'),
    };

    return Padding(
      padding: const .fromLTRB(12, 6, 12, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: .center,
        children: [
          InkWell(
            borderRadius: const .all(.circular(4)),
            onTap: () => _showReasons(context, session, verdict, level),
            child: Row(
              mainAxisSize: .min,
              children: [
                PBadge(
                  text: label,
                  type: type,
                  size: .small,
                  isStack: false,
                  fontSize: 10,
                ),
                const SizedBox(width: 4),
                Text(
                  '${verdict.score}%',
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.outline,
                  ),
                ),
                if (verdict.aiScore != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    'AI ${verdict.aiScore}%',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (inList)
            const PBadge(
              text: '已在隐藏名单',
              type: .line_secondary,
              size: .small,
              isStack: false,
              fontSize: 10,
            ),
          if (allowed)
            const PBadge(
              text: '白名单',
              type: .secondary,
              size: .small,
              isStack: false,
              fontSize: 10,
            ),
          if (level != FishLevel.human && !allowed)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 28),
                padding: const .symmetric(horizontal: 8),
                visualDensity: .compact,
              ),
              onPressed: () => _confirmHide(context, session),
              child: const Text('隐藏', style: TextStyle(fontSize: 12)),
            ),
          if (level != FishLevel.human && !allowed)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 28),
                padding: const .symmetric(horizontal: 8),
                visualDensity: .compact,
              ),
              onPressed: () => _markHuman(context, session),
              child: const Text('是人类', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmHide(
    BuildContext context,
    DafeiyuSession session,
  ) async {
    final ok = await showConfirmDialog(
      context: context,
      title: const Text('在本页隐藏这个账号？'),
      content: const Text(
        '只改变你本地看到的显示：不会删除、举报或在 B 站拉黑。'
        '该账号在本页的评论会被隐藏，并加入本地隐藏名单。',
      ),
    );
    if (!ok) return;
    final result = await session.hideAccount(accountId);
    if (!result.accepted) {
      SmartDialog.showToast(result.reason ?? '无法隐藏');
    }
  }

  Future<void> _markHuman(
    BuildContext context,
    DafeiyuSession session,
  ) async {
    final ok = await showConfirmDialog(
      context: context,
      title: const Text('把这位标记为人类？'),
      content: const Text('加入白名单后，这位在本页的评论不再被判定或隐藏。'),
    );
    if (!ok) return;
    await session.markHuman(accountId);
    SmartDialog.showToast('已加入白名单');
  }

  void _showReasons(
    BuildContext context,
    DafeiyuSession session,
    FishVerdict verdict,
    FishLevel level,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) {
        final colorScheme = ColorScheme.of(context);
        final reasons = verdict.reasons.take(12).toList();
        return AlertDialog(
          title: Text('${level.label}鉴定 · ${verdict.score}%'),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: .start,
                mainAxisSize: .min,
                children: [
                  Text(
                    accountName,
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.outline,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (verdict.offlineScore != null)
                    Padding(
                      padding: const .only(bottom: 6),
                      child: Text(
                        '离线规则 ${verdict.offlineScore}% · '
                        'DeepSeek ${verdict.aiScore}%',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  if (verdict.aiReason case final reason?)
                    Padding(
                      padding: const .only(bottom: 8),
                      child: Text(
                        'DeepSeek：$reason',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  if (reasons.isEmpty)
                    const Text('没有明显的 AI 特征')
                  else
                    for (final reason in reasons)
                      Padding(
                        padding: const .symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: .start,
                          children: [
                            SizedBox(
                              width: 40,
                              child: Text(
                                '${reason.weight > 0 ? '+' : ''}${reason.weight}',
                                textAlign: .end,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: .bold,
                                  color: reason.weight < 0
                                      ? colorScheme.tertiary
                                      : colorScheme.error,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  Text(
                                    reason.why,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  if (reason.hit case final hit?
                                      when hit.isNotEmpty)
                                    Text(
                                      '「$hit」',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colorScheme.outline,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }
}

/// 折叠占位：一行小字 + 「显示」。
class _FoldedPlaceholder extends StatelessWidget {
  const _FoldedPlaceholder({
    required this.replyId,
    required this.accountName,
    required this.mentionOnly,
    required this.child,
  });

  final String replyId;
  final String accountName;
  final bool mentionOnly;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final session = DafeiyuSessionScope.maybeOf(context);
    final colorScheme = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Padding(
          padding: const .fromLTRB(12, 6, 12, 6),
          child: Row(
            children: [
              Icon(
                Icons.visibility_off_outlined,
                size: 14,
                color: colorScheme.outline,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  mentionOnly ? '已折叠一条 @ 大肥鱼的评论' : '已折叠 @$accountName 的大肥鱼评论',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.outline,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const .symmetric(horizontal: 8),
                  visualDensity: .compact,
                ),
                onPressed: () => session?.peek(replyId),
                child: const Text('显示', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

/// 已隐藏占位：清场后的评论。
class _HiddenPlaceholder extends StatelessWidget {
  const _HiddenPlaceholder({
    required this.replyId,
    required this.accountName,
  });

  final String replyId;
  final String accountName;

  @override
  Widget build(BuildContext context) {
    final session = DafeiyuSessionScope.maybeOf(context);
    final colorScheme = ColorScheme.of(context);
    return Padding(
      padding: const .fromLTRB(12, 4, 12, 4),
      child: Row(
        children: [
          Icon(
            Icons.do_not_disturb_on_outlined,
            size: 14,
            color: colorScheme.outline,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '已隐藏 @$accountName 的评论',
              style: TextStyle(fontSize: 12, color: colorScheme.outline),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 28),
              padding: const .symmetric(horizontal: 8),
              visualDensity: .compact,
            ),
            onPressed: () => session?.peek(replyId),
            child: const Text('显示', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

/// 评论区顶部的操作条：批量清场、撤销、显示全部。
///
/// 关闭时不渲染（返回空组件），不影响现有评论区。
class DafeiyuToolbar extends StatelessWidget {
  const DafeiyuToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final session = DafeiyuSessionScope.maybeOf(context);
    if (session == null || !DafeiyuPrefs.enabled) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final colorScheme = ColorScheme.of(context);
        final targets = session.sweepTargets.length;
        final hidden = session.hiddenCount;
        final canAi =
            DafeiyuPrefs.aiEnabled &&
            aiCandidates(session, auto: false).isNotEmpty;
        if (targets == 0 && hidden == 0 && !canAi) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const .fromLTRB(12, 6, 12, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: .center,
            children: [
              Icon(
                Icons.filter_alt_outlined,
                size: 15,
                color: colorScheme.outline,
              ),
              Text(
                targets > 0 ? '本页 $targets 条大肥鱼' : '已隐藏 $hidden 条',
                style: TextStyle(fontSize: 12, color: colorScheme.outline),
              ),
              if (targets > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const .symmetric(horizontal: 8),
                    visualDensity: .compact,
                  ),
                  onPressed: () => _confirmSweep(context, session),
                  child: const Text('批量清场', style: TextStyle(fontSize: 12)),
                ),
              if (canAi)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const .symmetric(horizontal: 8),
                    visualDensity: .compact,
                  ),
                  onPressed: () =>
                      runCommentAiJudge(context, session, auto: false),
                  child: const Text(
                    'DeepSeek 精判',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              if (session.canUndo)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const .symmetric(horizontal: 8),
                    visualDensity: .compact,
                  ),
                  onPressed: () async {
                    final ok = await session.undoLastSweep();
                    if (ok) SmartDialog.showToast('已撤销上一次清场');
                  },
                  child: const Text('撤销', style: TextStyle(fontSize: 12)),
                ),
              if (hidden > 0 && !session.showAll)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const .symmetric(horizontal: 8),
                    visualDensity: .compact,
                  ),
                  onPressed: session.showAllReplies,
                  child: const Text('显示全部', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmSweep(
    BuildContext context,
    DafeiyuSession session,
  ) async {
    final targets = session.sweepTargets.length;
    final pending = session.pendingEntries.length;
    final preflight = await session.preflightSweep();
    if (!context.mounted) return;

    if (!preflight.accepted) {
      // 名单已满或本批将超限：拒绝整批，零改动。
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('无法清场'),
          content: Text(preflight.reason ?? '本地名单容量不足'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }

    final ok = await showConfirmDialog(
      context: context,
      title: Text('清场 $targets 条大肥鱼评论？'),
      content: Text(
        '将隐藏本页 $targets 条评论，并把 $pending 个账号加入本地隐藏名单。\n\n'
        '只改变你本地看到的显示：不会删除、举报或在 B 站拉黑任何内容。'
        '清场后可以撤销。',
      ),
    );
    if (!ok) return;
    final result = await session.sweep();
    if (!result.accepted) {
      SmartDialog.showToast(result.reason ?? '无法清场');
      return;
    }
    SmartDialog.showToast('已清场 $targets 条');
  }
}
