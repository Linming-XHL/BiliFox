/// 大肥鱼消除计划 · 评论区会话状态。
///
/// 移植自上游 dafeiyu-cleaner（MIT License）的 `src/comments.js`，
/// 引用提交 32866038316f81d77557f20a213b8c3723bf9ce0（v1.4.0）。
///
/// 职责与上游 `comments.js` 的对应关系：
/// - 按账号（mid）归并评论并判定 → 上游 `accounts` / `judge`
/// - 楼中楼点名统计 → 上游 `refreshCallouts`
/// - 单条隐藏 / 放回 → 上游 `C.kick` / `restore`
/// - 白名单「是人类」 → 上游 `C.markHuman`
/// - 批量清场与撤销 → 上游 `C.snap` / 战报里的「全部放回」
/// - 「显示全部」→ 上游 `note.undo` / 折叠占位的「偷看一眼」
///
/// 关键约束（按需求）：
/// - 关闭时不检测、不联网、不改动任何评论显示：[DafeiyuSession] 在
///   [DafeiyuPrefs.enabled] 为 false 时直接返回空判定。
/// - 清场只改本地显示，不删除、举报或在 B 站拉黑。
/// - 名单已满或本批将超限时拒绝整批，零改动；撤销只移除本次新增项。
library;

import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/rules.dart';
import 'package:flutter/foundation.dart';

/// 一条已收集的评论。
class FishReply {
  const FishReply({
    required this.id,
    required this.account,
    required this.text,
    this.rootId,
    this.parentId,
    this.mentions = const [],
  });

  /// 评论 rpid。
  final String id;

  final FishAccount account;

  /// 评论正文。
  final String text;

  /// 根评论 id；非空表示楼中楼回复。
  final String? rootId;

  final String? parentId;

  /// 评论里 @ 到的昵称（来自 gRPC 的 `atNameToMid`）。
  final List<String> mentions;

  bool get isReply => rootId != null && rootId!.isNotEmpty;

  FishComment toComment() => FishComment(
    id: id,
    account: account,
    text: text,
    rootId: rootId,
    parentId: parentId,
  );
}

/// 一个账号在本页的判定结果。
class FishAccountState {
  FishAccountState(this.account);

  final FishAccount account;

  /// 本页该账号的评论 id。
  final Set<String> replyIds = {};

  FishVerdict? verdict;

  /// 本页顶层评论条数（上游 `topCount`）。
  int get topCount => replyIds.length;
}

/// 一次清场操作，供撤销使用。
class FishSweepRecord {
  FishSweepRecord({
    required this.replyIds,
    required this.addedIds,
    required this.chars,
  });

  /// 本次被隐藏的评论 id。
  final List<String> replyIds;

  /// 本次新增进名单的账号 id（撤销时只移除这些）。
  final List<String> addedIds;

  /// 本次隐藏的字符数，用于战绩统计。
  final int chars;
}

/// 页面级会话：收集评论、判定、维护本页隐藏状态。
class DafeiyuSession extends ChangeNotifier {
  DafeiyuSession({required this.page, this.upId});

  /// 页面键，形如 `replyType:oid`，用于前科记忆。
  final String page;

  /// UP 主 mid。
  final String? upId;

  final Map<String, FishReply> _replies = {};
  final Map<String, FishAccountState> _accounts = {};
  Map<String, int> _callouts = const {};

  /// 本页被隐藏的评论 id（上游 `gone`）。
  final Set<String> _hiddenReplies = {};

  /// 折叠后被用户「偷看」的评论 id（上游 `peeked`）。
  final Set<String> _peeked = {};

  /// 本页被用户「放回来」的账号，自动清场不再处理（上游 `spared`）。
  final Set<String> _spared = {};

  /// 用户点了「显示全部」，本页不再隐藏（上游 `atPeek` 的同类语义）。
  bool _showAll = false;

  /// 尚未撤销的清场记录。
  final List<FishSweepRecord> _records = [];

  /// DeepSeek 精判结果缓存：mid -> (ai 概率, 判词)。
  final Map<String, (int, String)> _aiResults = {};

  /// 头像蓝色占比缓存：mid -> 占比（0~1）。由评论区异步拉取后回填。
  final Map<String, double> _avatarBlue = {};

  bool _disposed = false;

  /// 插件是否启用。关闭时本会话不产生任何判定。
  bool get enabled => DafeiyuPrefs.enabled;

  /// 当前阈值。
  int get threshold => DafeiyuPrefs.threshold;

  /// 本页收集到的评论数。
  int get replyCount => _replies.length;

  /// 本页账号数。
  int get accountCount => _accounts.length;

  /// 本页被隐藏的评论数。
  int get hiddenCount => _hiddenReplies.length;

  /// 是否已点「显示全部」。
  bool get showAll => _showAll;

  /// 是否有可撤销的清场。
  bool get canUndo => _records.isNotEmpty;

  /// 最近一次清场记录。
  FishSweepRecord? get lastRecord => _records.isEmpty ? null : _records.last;

  /// 收集到的评论（按插入顺序）。
  Iterable<FishReply> get replies => _replies.values;

  /// 本页所有账号的判定状态。
  Iterable<FishAccountState> get accounts => _accounts.values;

  /// 取某条评论的判定等级；关闭或未判定时返回 null（不改动显示）。
  FishLevel? levelOfReply(String replyId) {
    if (!enabled) return null;
    final reply = _replies[replyId];
    if (reply == null) return null;
    return _accounts[reply.account.id]?.verdict?.levelAt(threshold);
  }

  /// 取某条评论的完整判定。
  FishVerdict? verdictOfReply(String replyId) {
    if (!enabled) return null;
    final reply = _replies[replyId];
    if (reply == null) return null;
    return _accounts[reply.account.id]?.verdict;
  }

  /// 取某账号的判定状态。
  FishAccountState? accountState(String id) => _accounts[id];

  /// 取某账号的判定结果（供精判入口构造请求）。
  FishVerdict? verdictOfAccount(String id) => _accounts[id]?.verdict;

  /// 取某条评论（供精判入口构造请求）。
  FishReply? replyById(String id) => _replies[id];

  /// 某条评论当前是否应被隐藏。
  ///
  /// 关闭时恒为 false：不影响现有评论。
  bool isHidden(String replyId) {
    if (!enabled) return false;
    if (_showAll || _peeked.contains(replyId)) return false;
    return _hiddenReplies.contains(replyId);
  }

  /// 某条评论是否应折叠（未被清场但命中名单/折叠模式）。
  bool shouldFold(String replyId) {
    if (!enabled || _showAll || _peeked.contains(replyId)) return false;
    if (_hiddenReplies.contains(replyId)) return false;
    final reply = _replies[replyId];
    if (reply == null) return false;
    final id = reply.account.id;
    if (_spared.contains(id)) return false;
    if (DafeiyuPrefs.isHidden(id)) return true;
    if (DafeiyuPrefs.mode == FishMode.fold) {
      return levelOfReply(replyId) == FishLevel.fish;
    }
    return false;
  }

  /// 某条评论是否因为 @ 了大肥鱼而应隐藏（上游 `atFish`）。
  bool shouldHideMention(String replyId) {
    if (!enabled || !DafeiyuPrefs.hideMentions || _showAll) return false;
    final reply = _replies[replyId];
    if (reply == null) return false;
    if (levelOfReply(replyId) == FishLevel.fish) return false;
    late final blockedNames = {
      for (final e in DafeiyuPrefs.hidden.values) e.name,
    };
    final names = <String>{...reply.mentions};
    for (final m in kAnyMention.allMatches(reply.text)) {
      final name = m.group(1);
      if (name != null && name.isNotEmpty) names.add(name);
    }
    for (final name in names) {
      final mentionId = _nameToId[name];
      if (mentionId != null && DafeiyuPrefs.isAllowed(mentionId)) continue;
      if (mentionId != null && _isFishAccount(mentionId)) return true;
      if (blockedNames.contains(name)) return true;
      if (looksLikeFishName(name)) return true;
    }
    return false;
  }

  final Map<String, String> _nameToId = {};

  bool _isFishAccount(String id) {
    if (DafeiyuPrefs.isHidden(id)) return true;
    if (DafeiyuPrefs.priorPages(id, page) > 0) return true;
    final state = _accounts[id];
    return state?.verdict?.levelAt(threshold) == FishLevel.fish;
  }

  /// 喂入一批评论。关闭时直接丢弃，不做任何计算。
  void ingest(Iterable<FishReply> items) {
    if (!enabled) return;
    var changed = false;
    final fresh = <String>{};
    for (final item in items) {
      if (item.id.isEmpty || item.account.id.isEmpty) continue;
      if (!_replies.containsKey(item.id)) fresh.add(item.account.id);
      _replies[item.id] = item;
      if (item.account.name.isNotEmpty) {
        _nameToId[item.account.name] = item.account.id;
      }
      final state = _accounts.putIfAbsent(
        item.account.id,
        () => FishAccountState(item.account),
      );
      state.replyIds.add(item.id);
      changed = true;
    }
    if (!changed) return;
    final calloutChanged = _refreshCallouts();
    for (final id in {...fresh, ...calloutChanged}) {
      _judge(_accounts[id]);
    }
    _notify();
  }

  /// 清空本页收集（刷新时调用）。
  void reset() {
    _replies.clear();
    _accounts.clear();
    _callouts = const {};
    _hiddenReplies.clear();
    _peeked.clear();
    _spared.clear();
    _showAll = false;
    _records.clear();
    _nameToId.clear();
    _avatarBlue.clear();
    _notify();
  }

  /// 重新判定所有账号（设置或名单变化后调用）。
  void rejudgeAll() {
    if (!enabled) return;
    _refreshCallouts();
    for (final state in _accounts.values) {
      _judge(state);
    }
    _notify();
  }

  Set<String> _refreshCallouts() {
    final next = fishCallouts(
      _replies.values.map((r) => r.toComment()).toList(),
    );
    final changed = <String>{
      for (final entry in next.entries)
        if (_callouts[entry.key] != entry.value) entry.key,
    };
    _callouts = next;
    return changed;
  }

  void _judge(FishAccountState? state) {
    if (state == null) return;
    final id = state.account.id;
    if (DafeiyuPrefs.isAllowed(id)) {
      state.verdict = const FishVerdict(
        score: 0,
        rawScore: 0,
        reasons: [
          FishReason(weight: -99, why: '你说过这位是人类', tag: 'list'),
        ],
      );
      return;
    }
    final comments = [
      for (final replyId in state.replyIds)
        if (_replies[replyId] case final reply?) reply.toComment(),
    ];
    // 头像蓝色占比是异步拉取后回填的，用带该字段的副本参与打分。
    final account = _avatarBlue.containsKey(id)
        ? FishAccount(
            id: state.account.id,
            name: state.account.name,
            sign: state.account.sign,
            level: state.account.level,
            official: state.account.official,
            vip: state.account.vip,
            avatar: state.account.avatar,
            avatarBlue: _avatarBlue[id],
          )
        : state.account;
    final ai = _aiResults[id];
    final verdict = judgeFish(
      account,
      comments,
      upId: upId,
      topCount: comments.where((c) => !c.isReply).length,
      priorPages: DafeiyuPrefs.priorPages(id, page),
      calledOut: _callouts[id] ?? 0,
      aiScore: ai?.$1,
      aiReason: ai?.$2,
    );
    state.verdict = verdict;

    // 只凭本页证据就够得上大肥鱼时才记前科（名单、精判、前科本身不算）。
    if (verdict.rawScore >= threshold && (ai == null || ai.$1 >= 50)) {
      DafeiyuPrefs.markSeen(id, state.account.name, page);
    }
  }

  /// 本页可清场的目标（上游 `C.snap` 的 `targets`）。
  ///
  /// 只包含判定为大肥鱼、且未被「放回来」的评论。
  List<FishReply> get sweepTargets {
    if (!enabled) return const [];
    final out = <FishReply>[];
    for (final reply in _replies.values) {
      if (_hiddenReplies.contains(reply.id)) continue;
      if (_spared.contains(reply.account.id)) continue;
      if (DafeiyuPrefs.isAllowed(reply.account.id)) continue;
      final level = levelOfReply(reply.id);
      if (level != FishLevel.fish) continue;
      out.add(reply);
    }
    return out;
  }

  /// 本页待加入名单的账号（清场前预检用）。
  List<FishListEntry> get pendingEntries {
    final seen = <String>{};
    final out = <FishListEntry>[];
    for (final reply in sweepTargets) {
      final id = reply.account.id;
      if (!seen.add(id)) continue;
      final state = _accounts[id];
      out.add(
        FishListEntry(
          id: id,
          name: reply.account.name,
          avatar: reply.account.avatar,
          addedAt: DateTime.now(),
          score: state?.verdict?.score,
        ),
      );
    }
    return out;
  }

  /// 预检：本次清场能否整批写入名单。
  ///
  /// 不改动任何状态，用于在确认弹窗里提前告知用户。
  Future<FishBatchResult> preflightSweep() =>
      DafeiyuPrefs.applyBatch(pendingEntries, allow: false, dryRun: true);

  /// 确认后批量清场。
  ///
  /// - 先做容量检查：名单已满或本批将超限时**拒绝整批**，返回失败原因，
  ///   本页隐藏状态与名单都保持零改动。
  /// - 成功后只改本地显示：把目标评论标记为隐藏，并写入本地名单。
  /// - 不删除、举报或在 B 站拉黑任何内容。
  Future<FishBatchResult> sweep() async {
    if (!enabled) {
      return const FishBatchResult(
        accepted: false,
        addedIds: [],
        reason: '插件未启用',
      );
    }
    final targets = sweepTargets;
    if (targets.isEmpty) {
      return const FishBatchResult(
        accepted: false,
        addedIds: [],
        reason: '本页没有可清场的大肥鱼',
      );
    }
    final entries = pendingEntries;
    final result = await DafeiyuPrefs.applyBatch(entries, allow: false);
    if (!result.accepted) {
      // 零改动：不隐藏任何评论，不写名单。
      return result;
    }

    final chars = targets.fold<int>(0, (sum, r) => sum + r.text.length);
    for (final reply in targets) {
      _hiddenReplies.add(reply.id);
    }
    _records.add(
      FishSweepRecord(
        replyIds: [for (final r in targets) r.id],
        addedIds: result.addedIds,
        chars: chars,
      ),
    );
    await DafeiyuPrefs.recordSweep(targets.length, chars);
    _notify();
    return result;
  }

  /// 撤销最近一次清场。
  ///
  /// 只移除该次新增的名单条目；该次之前就已在名单里的账号保持不变。
  /// 被隐藏的评论恢复显示，且这些账号本页不再被自动处理。
  Future<bool> undoLastSweep() async {
    final record = _records.isEmpty ? null : _records.removeLast();
    if (record == null) return false;
    for (final id in record.replyIds) {
      _hiddenReplies.remove(id);
      _peeked.add(id);
      final reply = _replies[id];
      if (reply != null) _spared.add(reply.account.id);
    }
    if (record.addedIds.isNotEmpty) {
      await DafeiyuPrefs.removeEntries(record.addedIds, allow: false);
    }
    await DafeiyuPrefs.recordSweep(-record.replyIds.length, -record.chars);
    rejudgeAll();
    return true;
  }

  /// 隐藏单个账号在本页的所有评论（上游 `C.kick`）。
  Future<FishBatchResult> hideAccount(String accountId) async {
    if (!enabled) {
      return const FishBatchResult(
        accepted: false,
        addedIds: [],
        reason: '插件未启用',
      );
    }
    final state = _accounts[accountId];
    if (state == null) {
      return const FishBatchResult(
        accepted: false,
        addedIds: [],
        reason: '本页没有这个账号的评论',
      );
    }
    final targets = [
      for (final id in state.replyIds)
        if (_replies[id] case final reply?)
          if (!_hiddenReplies.contains(id)) reply,
    ];
    if (targets.isEmpty) {
      return const FishBatchResult(accepted: true, addedIds: []);
    }
    final entry = FishListEntry(
      id: accountId,
      name: state.account.name,
      avatar: state.account.avatar,
      addedAt: DateTime.now(),
      score: state.verdict?.score,
    );
    final result = await DafeiyuPrefs.applyBatch([entry], allow: false);
    if (!result.accepted) return result;

    final chars = targets.fold<int>(0, (sum, r) => sum + r.text.length);
    for (final reply in targets) {
      _hiddenReplies.add(reply.id);
    }
    _records.add(
      FishSweepRecord(
        replyIds: [for (final r in targets) r.id],
        addedIds: result.addedIds,
        chars: chars,
      ),
    );
    await DafeiyuPrefs.recordSweep(targets.length, chars);
    _notify();
    return result;
  }

  /// 把账号标记为人类（上游 `C.markHuman`）：加入白名单并移出隐藏名单。
  Future<void> markHuman(String accountId) async {
    final state = _accounts[accountId];
    if (state == null) return;
    final entry = FishListEntry(
      id: accountId,
      name: state.account.name,
      avatar: state.account.avatar,
      addedAt: DateTime.now(),
    );
    await DafeiyuPrefs.applyBatch([entry], allow: true);
    // 本页放回显示。
    for (final id in state.replyIds) {
      _hiddenReplies.remove(id);
      _peeked.add(id);
    }
    _spared.add(accountId);
    rejudgeAll();
  }

  /// 取消白名单。
  Future<void> unmarkHuman(String accountId) async {
    await DafeiyuPrefs.removeEntries([accountId], allow: true);
    rejudgeAll();
  }

  /// 「偷看一眼」：放回单条评论（上游 `fold` 的 reveal）。
  void peek(String replyId) {
    _peeked.add(replyId);
    _hiddenReplies.remove(replyId);
    _notify();
  }

  /// 「显示全部」：本页恢复显示所有被隐藏的评论（上游 `note.undo`）。
  void showAllReplies() {
    _showAll = true;
    for (final id in _hiddenReplies) {
      _peeked.add(id);
      final reply = _replies[id];
      if (reply != null) _spared.add(reply.account.id);
    }
    _hiddenReplies.clear();
    _notify();
  }

  /// 写入 DeepSeek 精判结果并重新判定（上游 `C.llmJudge` 的回填）。
  void applyAiResult(String accountId, int aiScore, String reason) {
    if (!enabled) return;
    _aiResults[accountId] = (aiScore.clamp(0, 100), reason);
    _judge(_accounts[accountId]);
    _notify();
  }

  /// 回填头像蓝色占比并重新判定。
  ///
  /// [ratio] 为 null 表示没取到头像，不写入缓存、不改动判定。
  /// 调用方应仅在 [DafeiyuPrefs.avatarCheckActive] 为 true 时拉取并回填。
  void applyAvatarBlue(String accountId, double? ratio) {
    if (!enabled) return;
    if (ratio == null) return;
    _avatarBlue[accountId] = ratio.clamp(0.0, 1.0);
    _judge(_accounts[accountId]);
    _notify();
  }

  /// 需要拉取头像的账号（mid -> 头像 URL）。
  ///
  /// 仅在头像检测开启且插件启用时返回；已在缓存里的账号不重复拉取。
  Iterable<MapEntry<String, String>> get avatarFetchTargets {
    if (!enabled || !DafeiyuPrefs.avatarCheckActive) return const [];
    final out = <MapEntry<String, String>>[];
    for (final state in _accounts.values) {
      final id = state.account.id;
      final face = state.account.avatar;
      if (face == null || face.isEmpty) continue;
      if (_avatarBlue.containsKey(id)) continue;
      out.add(MapEntry(id, face));
    }
    return out;
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
