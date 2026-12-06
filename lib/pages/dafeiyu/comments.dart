import 'dart:async';

import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:bilifox/pages/dafeiyu/report.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/reply_index.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:flutter/material.dart';

/// Keeps comment data and row indices intact, including existing reply jumps.
class DafeiyuSection extends StatefulWidget {
  const DafeiyuSection({
    super.key,
    required this.replies,
    required this.page,
    required this.child,
    this.upId,
    this.toolbar = true,
  });

  final List<ReplyInfo> replies;
  final String page;
  final String? upId;
  final Widget child;
  final bool toolbar;

  @override
  State<DafeiyuSection> createState() => _DafeiyuSectionState();
}

class _DafeiyuSectionState extends State<DafeiyuSection> {
  bool _showAll = false;
  Map<String, String> _lastClear = {};

  @override
  void didUpdateWidget(covariant DafeiyuSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _showAll = false;
      _lastClear = {};
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: DafeiyuPrefs.revision,
    builder: (context, _) {
      if (!DafeiyuPrefs.enabled || widget.replies.isEmpty) return widget.child;
      final index = DafeiyuReplyIndex(
        widget.replies,
        page: widget.page,
        upId: widget.upId,
        selfId: Accounts.main.mid.toString(),
      );
      final toRecord = index.recordable.toList();
      if (toRecord.isNotEmpty && widget.toolbar) {
        final page = widget.page;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && DafeiyuPrefs.enabled && widget.page == page) {
            unawaited(
              DafeiyuPrefs.recordPage(page, toRecord).catchError((Object _) {}),
            );
          }
        });
      }
      return _FishScope(
        index: index,
        showAll: _showAll,
        canRestoreAll: widget.toolbar,
        child: !widget.toolbar
            ? widget.child
            : SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(child: _toolbar(context, index)),
                  widget.child,
                ],
              ),
      );
    },
  );

  Widget _toolbar(BuildContext context, DafeiyuReplyIndex index) {
    final candidates = index.clearable;
    if (candidates.isEmpty && index.hiddenCount == 0 && _lastClear.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text('规则标记 ${candidates.length} 个账号 · 隐藏 ${index.hiddenCount} 条'),
          if (index.hiddenCount > 0)
            ActionChip(
              label: Text(_showAll ? '恢复过滤' : '显示全部'),
              onPressed: () => setState(() => _showAll = !_showAll),
            ),
          if (candidates.isNotEmpty)
            ActionChip(
              avatar: const Icon(Icons.cleaning_services_outlined, size: 17),
              label: const Text('清场'),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('清场：加入本地隐藏名单？'),
                    content: Text(
                      '将本页已加载评论中规则高分的 ${candidates.length} 个账号加入名单。以后也会折叠这些账号的评论，不会影响其他人。',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('本地隐藏'),
                      ),
                    ],
                  ),
                );
                if (ok != true || !mounted || !DafeiyuPrefs.enabled) return;
                await DafeiyuPrefs.setList(candidates, allow: false);
                if (mounted) {
                  setState(() {
                    _lastClear = candidates;
                    _showAll = false;
                  });
                }
              },
            ),
          if (_lastClear.isNotEmpty)
            ActionChip(
              label: const Text('撤销清场'),
              onPressed: () async {
                await DafeiyuPrefs.removeEntries(_lastClear.keys, allow: false);
                if (mounted) setState(() => _lastClear = {});
              },
            ),
        ],
      ),
    );
  }
}

class _FishScope extends InheritedWidget {
  const _FishScope({
    required this.index,
    required this.showAll,
    required this.canRestoreAll,
    required super.child,
  });

  final DafeiyuReplyIndex index;
  final bool showAll;
  final bool canRestoreAll;

  static _FishScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FishScope>();

  @override
  bool updateShouldNotify(_FishScope oldWidget) =>
      index != oldWidget.index ||
      showAll != oldWidget.showAll ||
      canRestoreAll != oldWidget.canRestoreAll;
}

class DafeiyuCommentGuard extends StatefulWidget {
  const DafeiyuCommentGuard({
    super.key,
    required this.reply,
    required this.child,
    this.allowQuiet = true,
  });

  final ReplyInfo reply;
  final Widget child;
  final bool allowQuiet;

  @override
  State<DafeiyuCommentGuard> createState() => _DafeiyuCommentGuardState();
}

class _DafeiyuCommentGuardState extends State<DafeiyuCommentGuard> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final scope = _FishScope.of(context);
    if (scope == null) return widget.child;
    final index = scope.index;
    final comment = fishCommentFromReply(widget.reply);
    final id = comment.account.id;
    if (index.isProtected(id)) return widget.child;
    final masked = index.isFolded(comment);
    final offline = index.result(id) ?? const FishResult(0, []);
    if (!masked && offline.levelAt(index.threshold) == FishLevel.ordinary) {
      return widget.child;
    }
    if (masked && !_shown && !scope.showAll) {
      if (index.mode == FishMode.quiet &&
          scope.canRestoreAll &&
          widget.allowQuiet) {
        return const SizedBox.shrink();
      }
      return ListTile(
        dense: true,
        leading: const Icon(Icons.visibility_off_outlined),
        title: Text(
          index.isMention(comment)
              ? '已折叠：@ 疑似大肥鱼'
              : '已折叠：${comment.account.name}',
        ),
        trailing: TextButton(
          onPressed: () => setState(() => _shown = true),
          child: const Text('查看'),
        ),
      );
    }
    if (index.mode == FishMode.quiet && !masked) return widget.child;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, top: 3),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              avatar: const Icon(Icons.filter_alt_outlined, size: 16),
              label: Text(
                index.isManuallyHidden(id)
                    ? '本地隐藏名单'
                    : index.isMention(comment)
                    ? '@ 疑似大肥鱼'
                    : '${offline.levelAt(index.threshold) == FishLevel.likely ? '规则高分' : '疑似'} · ${offline.score}',
              ),
              onPressed: () => showFishReport(
                context,
                account: comment.account,
                result: offline,
                text: comment.text,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}
