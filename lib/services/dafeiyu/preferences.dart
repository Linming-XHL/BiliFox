/// 大肥鱼消除计划 · 设置与本地名单。
///
/// 移植自上游 dafeiyu-cleaner（MIT License）的 `src/storage.js`，
/// 引用提交 32866038316f81d77557f20a213b8c3723bf9ce0（v1.4.0）。
///
/// 与上游的差异：
/// - 上游用 `chrome.storage.local`，这里用 BiliFox 现有的 Hive box
///   （设置进 `setting`，名单与前科进 `localCache`），不引入新存储。
/// - 上游的「前科」按浏览器页面（BV 号）记录，这里按 `replyType:oid`
///   记录页面键，语义一致。
/// - 名单容量：上游只在超限时静默裁掉最旧条目（`prune`）。这里按需求
///   改为「已满或本批将超限时拒绝整批并提示」，绝不挤掉旧条目；撤销只
///   移除本次新增项。见 [DafeiyuStore.applyBatch]。
/// - DeepSeek 密钥只存内存（[apiKey]），不落 Hive、不进设置导出与
///   WebDAV 备份，避免凭据随备份外泄。
library;

import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart' show Box;

/// 处理方式（上游 `settings.mode`）。
enum FishMode {
  /// 只挂标签，不改显示。
  mark('只标记'),

  /// 折叠成一行，可「偷看一眼」。
  fold('折叠'),

  /// 确认后批量清场。
  sweep('批量清场');

  const FishMode(this.label);

  final String label;
}

/// 名单里的一条记录。
class FishListEntry {
  const FishListEntry({
    required this.id,
    required this.name,
    this.avatar,
    this.addedAt,
    this.score,
  });

  final String id;
  final String name;
  final String? avatar;
  final DateTime? addedAt;

  /// 加入时的判定分数，仅用于展示。
  final int? score;

  Map<String, dynamic> toJson() => {
    'n': name,
    if (avatar != null && avatar!.isNotEmpty) 'a': avatar,
    if (addedAt != null) 't': addedAt!.millisecondsSinceEpoch,
    if (score != null) 's': score,
  };

  static FishListEntry? fromJson(String id, Object? value) {
    if (value is String) {
      return FishListEntry(id: id, name: value);
    }
    if (value is! Map) return null;
    final name = value['n'] ?? value['name'] ?? value['uname'];
    final avatar = value['a'] ?? value['avatar'];
    final t = value['t'];
    final s = value['s'];
    return FishListEntry(
      id: id,
      name: name is String ? name : id,
      avatar: avatar is String && avatar.isNotEmpty ? avatar : null,
      addedAt: t is int ? DateTime.fromMillisecondsSinceEpoch(t) : null,
      score: s is int ? s : null,
    );
  }
}

/// 一次批量清场的结果。
class FishBatchResult {
  const FishBatchResult({
    required this.accepted,
    required this.addedIds,
    this.reason,
    this.overflowBy = 0,
  });

  /// 是否被接受。
  final bool accepted;

  /// 本次真正新增到名单的 id（撤销时只移除这些）。
  final List<String> addedIds;

  /// 拒绝原因（面向用户）。
  final String? reason;

  /// 超出容量的条数。
  final int overflowBy;
}

/// 设置与名单的读写入口。
abstract final class DafeiyuPrefs {
  static const _modeKey = 'dafeiyu.mode';
  static const _thresholdKey = 'dafeiyu.threshold';
  static const _hideMentionsKey = 'dafeiyu.hideMentions';
  static const _avatarCheckKey = 'dafeiyu.avatarCheck';
  static const _aiEnabledKey = 'dafeiyu.aiEnabled';
  static const _aiAutoKey = 'dafeiyu.aiAuto';
  static const _aiVisionKey = 'dafeiyu.aiVision';
  static const _listsKey = 'dafeiyu.lists';
  static const _historyKey = 'dafeiyu.history';
  static const _statsKey = 'dafeiyu.stats';

  /// 名单容量上限。
  ///
  /// 上游没有硬上限（靠 prune 裁剪）。这里按需求引入上限，并保证超限时
  /// 拒绝整批而不是挤掉旧条目。
  static const int listCapacity = 2000;

  /// 变更版本号，供 UI 监听刷新。
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static Box<dynamic>? _setting;
  static Box<dynamic>? _cache;

  /// DeepSeek 密钥：仅存内存，不落盘、不进导出。
  static String apiKey = '';

  /// 绑定 BiliFox 现有的 Hive box。
  static void bind({
    required Box<dynamic> setting,
    required Box<dynamic> localCache,
  }) {
    _setting = setting;
    _cache = localCache;
  }

  static void _touch() => revision.value++;

  // ---------------------------------------------------------------- 设置

  /// 插件总开关，默认关闭。
  static bool get enabled =>
      _setting?.get(SettingBoxKey.enableDafeiyu, defaultValue: false) == true;

  static FishMode get mode {
    final stored = _setting?.get(_modeKey);
    return FishMode.values.firstWhere(
      (m) => m.name == stored,
      orElse: () => FishMode.mark,
    );
  }

  /// 判定阈值（上游默认 60）。
  static int get threshold {
    final stored = _setting?.get(_thresholdKey);
    return stored is int ? stored.clamp(35, 95) : 60;
  }

  /// 是否连「@ 大肥鱼」的评论一起隐藏（上游 `hideAtFish`）。
  static bool get hideMentions =>
      _setting?.get(_hideMentionsKey, defaultValue: false) == true;

  /// 头像蓝色占比检测，默认关闭（需要为每个账号额外联网拉一次头像）。
  ///
  /// 只有插件总开关 [enabled] 也为 true 时才真正生效；关闭总开关后
  /// 不拉头像、不联网。
  static bool get avatarCheck =>
      _setting?.get(_avatarCheckKey, defaultValue: false) == true;

  /// 头像蓝色检测是否应实际执行（总开关 + 子开关都开）。
  static bool get avatarCheckActive => enabled && avatarCheck;

  /// DeepSeek 精判开关，默认关闭。
  static bool get aiEnabled =>
      _setting?.get(_aiEnabledKey, defaultValue: false) == true;

  /// DeepSeek 自动精判（上游 `llmAuto`），默认关闭。
  ///
  /// 仅对离线分数落在 [autoMin, autoMax] 区间的账号自动请求。仍受
  /// [aiEnabled] 约束：总精判开关关闭时绝不自动外发。
  static bool get aiAuto =>
      _setting?.get(_aiAutoKey, defaultValue: false) == true;

  /// 自动精判的分数下限（上游 `r.score >= 20`）。
  static const int aiAutoMin = 20;

  /// 自动精判的分数上限（上游 `r.score < 85`）。
  static const int aiAutoMax = 85;

  /// DeepSeek 看头像（上游 `llmVision`），默认关闭。
  ///
  /// 开启后会把头像 URL 一起发给 DeepSeek（仅 deepseek-flash 模型）。
  /// 这是额外外发账号资料，必须显式开启。
  static bool get aiVision =>
      _setting?.get(_aiVisionKey, defaultValue: false) == true;

  static Future<void> setMode(FishMode value) => _put(_modeKey, value.name);
  static Future<void> setThreshold(int value) =>
      _put(_thresholdKey, value.clamp(35, 95));
  static Future<void> setHideMentions(bool value) =>
      _put(_hideMentionsKey, value);
  static Future<void> setAvatarCheck(bool value) =>
      _put(_avatarCheckKey, value);
  static Future<void> setAiEnabled(bool value) => _put(_aiEnabledKey, value);
  static Future<void> setAiAuto(bool value) => _put(_aiAutoKey, value);
  static Future<void> setAiVision(bool value) => _put(_aiVisionKey, value);

  static Future<void> _put(String key, Object value) async {
    await _setting?.put(key, value);
    _touch();
  }

  /// 总开关变化时调用，触发 UI 刷新。
  static void notifyToggle() => _touch();

  // ---------------------------------------------------------------- 名单

  static Map<String, dynamic> get _rawLists {
    final raw = _cache?.get(_listsKey);
    return raw is Map ? Map<String, dynamic>.from(raw) : {};
  }

  static Map<String, FishListEntry> _listOf(String key) {
    final raw = _rawLists[key];
    if (raw is! Map) return {};
    final out = <String, FishListEntry>{};
    for (final entry in raw.entries) {
      final id = entry.key;
      if (id is! String || id.isEmpty || id == '0') continue;
      final parsed = FishListEntry.fromJson(id, entry.value);
      if (parsed != null) out[id] = parsed;
    }
    return out;
  }

  /// 本地隐藏名单（上游 `blocklist`）。
  static Map<String, FishListEntry> get hidden => _listOf('hidden');

  /// 人类白名单（上游 `whitelist`）。
  static Map<String, FishListEntry> get allowed => _listOf('allowed');

  // Membership is queried for each displayed comment. Read the same entry
  // format as _listOf, without decoding unrelated accounts or caching state.
  static bool _hasEntry(String side, String id) {
    if (id.isEmpty || id == '0') return false;
    final lists = _cache?.get(_listsKey);
    final entries = lists is Map ? lists[side] : null;
    return entries is Map && FishListEntry.fromJson(id, entries[id]) != null;
  }

  static bool isHidden(String id) => _hasEntry('hidden', id);
  static bool isAllowed(String id) => _hasEntry('allowed', id);

  /// 名单是否已满。
  static bool get hiddenFull => hidden.length >= listCapacity;

  /// 剩余可新增条数。
  static int get hiddenRemaining =>
      (listCapacity - hidden.length).clamp(0, listCapacity);

  static Future<void> _saveLists(Map<String, dynamic> state) async {
    await _cache?.put(_listsKey, state);
    _touch();
  }

  /// 批量写入名单。
  ///
  /// 规则（按需求，与上游的静默裁剪不同）：
  /// - 只统计「本批真正新增」的条目，已在名单里的不占容量。
  /// - 若名单已满，或本批新增将超过剩余容量，则**拒绝整批**并返回原因，
  ///   名单保持零改动，绝不挤掉旧条目。
  /// - 白名单与隐藏名单互斥：加入一侧会从另一侧移除。
  /// - [dryRun] 为 true 时只做容量检查，不落盘，用于清场前的预检。
  static Future<FishBatchResult> applyBatch(
    List<FishListEntry> entries, {
    required bool allow,
    bool dryRun = false,
  }) async {
    final state = _rawLists;
    final target = Map<String, FishListEntry>.from(
      allow ? allowed : hidden,
    );
    final other = Map<String, FishListEntry>.from(
      allow ? hidden : allowed,
    );

    final fresh = <String, FishListEntry>{};
    for (final entry in entries) {
      final id = entry.id;
      if (id.isEmpty || id == '0') continue;
      if (target.containsKey(id)) {
        // 已在名单里：只更新展示信息，不占新容量。
        target[id] = entry;
        continue;
      }
      fresh[id] = entry;
    }

    final capacity = allow ? listCapacity : listCapacity;
    final overflow = fresh.length - (capacity - target.length);
    if (overflow > 0) {
      return FishBatchResult(
        accepted: false,
        addedIds: const [],
        overflowBy: overflow,
        reason: target.length >= capacity
            ? '本地名单已满（$capacity 条），本批未做任何改动。请先移除部分条目再试。'
            : '本批将新增 ${fresh.length} 条，超过剩余容量 '
                  '${capacity - target.length} 条，已拒绝整批，名单未改动。',
      );
    }

    if (dryRun) {
      return FishBatchResult(accepted: true, addedIds: fresh.keys.toList());
    }

    for (final entry in fresh.entries) {
      target[entry.key] = entry.value;
      other.remove(entry.key);
    }
    state[allow ? 'allowed' : 'hidden'] = {
      for (final e in target.entries) e.key: e.value.toJson(),
    };
    state[allow ? 'hidden' : 'allowed'] = {
      for (final e in other.entries) e.key: e.value.toJson(),
    };
    await _saveLists(state);
    return FishBatchResult(accepted: true, addedIds: fresh.keys.toList());
  }

  /// 移除若干条目（撤销 / 手动放回）。
  static Future<void> removeEntries(
    Iterable<String> ids, {
    required bool allow,
  }) async {
    final state = _rawLists;
    final target = Map<String, FishListEntry>.from(
      allow ? allowed : hidden,
    );
    var changed = false;
    for (final id in ids) {
      if (target.remove(id) != null) changed = true;
    }
    if (!changed) return;
    state[allow ? 'allowed' : 'hidden'] = {
      for (final e in target.entries) e.key: e.value.toJson(),
    };
    await _saveLists(state);
  }

  /// 清空一侧名单。
  static Future<void> clearList({required bool allow}) async {
    final state = _rawLists;
    state[allow ? 'allowed' : 'hidden'] = <String, dynamic>{};
    await _saveLists(state);
  }

  // ------------------------------------------------------------ 导入导出

  /// 导出名单为可序列化 JSON（走 BiliFox 内置的导入/导出通道）。
  ///
  /// 结构：`{'hidden': {mid: {...}}, 'allowed': {...}}`，键名与上游
  /// `blocklist` / `whitelist` 对应，便于和上游数据互通。
  static Map<String, dynamic> exportLists() => {
    'hidden': {
      for (final e in hidden.values) e.id: e.toJson(),
    },
    'allowed': {
      for (final e in allowed.values) e.id: e.toJson(),
    },
  };

  /// 导入名单。
  ///
  /// - 接受 [exportLists] 的结构，也接受上游风格（`blocklist` /
  ///   `whitelist`）与「值就是昵称字符串」的简写。
  /// - 同样遵守容量规则：任一侧将超过 [listCapacity] 时**拒绝整批**，
  ///   两侧名单都保持零改动（不挤掉旧条目）。
  /// - [merge] 为 true 时与现有名单合并；false 时整体覆盖。
  /// - 两侧同 mid 时按 `allow` 参数决定归属（默认 hidden 优先，与
  ///   [applyBatch] 的互斥方向一致，由调用方传入冲突处理）。
  static Future<FishBatchResult> importLists(
    Object? json, {
    bool merge = true,
  }) async {
    if (json is! Map) {
      return const FishBatchResult(
        accepted: false,
        addedIds: [],
        reason: '名单数据格式不正确',
      );
    }
    Map<String, FishListEntry> parseSide(Object? raw) {
      final out = <String, FishListEntry>{};
      if (raw is! Map) return out;
      for (final entry in raw.entries) {
        final id = entry.key.toString();
        if (id.isEmpty || id == '0') continue;
        final parsed = FishListEntry.fromJson(id, entry.value);
        if (parsed != null) out[id] = parsed;
      }
      return out;
    }

    // 兼容三套键名：本项目 hidden/allowed、上游 blocklist/whitelist、
    // 以及中文 hidden/whitelist。
    final inHidden = parseSide(
      json['hidden'] ?? json['blocklist'] ?? json['黑名单'],
    );
    final inAllowed = parseSide(
      json['allowed'] ?? json['whitelist'] ?? json['白名单'],
    );

    // 两侧同一 mid 时以 hidden 为准（与上游 blocklist 优先一致）。
    for (final id in inHidden.keys) {
      inAllowed.remove(id);
    }

    final baseHidden = merge ? Map<String, FishListEntry>.from(hidden) : {};
    final baseAllowed = merge ? Map<String, FishListEntry>.from(allowed) : {};
    for (final entry in inHidden.entries) {
      baseAllowed.remove(entry.key);
      baseHidden[entry.key] = entry.value;
    }
    for (final entry in inAllowed.entries) {
      baseHidden.remove(entry.key);
      baseAllowed[entry.key] = entry.value;
    }

    if (baseHidden.length > listCapacity || baseAllowed.length > listCapacity) {
      return const FishBatchResult(
        accepted: false,
        addedIds: [],
        reason: '导入后将有名单超过 $listCapacity 条上限，已拒绝整批，名单未改动。',
      );
    }

    final state = _rawLists;
    state['hidden'] = {
      for (final e in baseHidden.entries) e.key: e.value.toJson(),
    };
    state['allowed'] = {
      for (final e in baseAllowed.entries) e.key: e.value.toJson(),
    };
    await _saveLists(state);
    return FishBatchResult(
      accepted: true,
      addedIds: [...inHidden.keys, ...inAllowed.keys],
    );
  }

  // ---------------------------------------------------------------- 前科

  /// 跨页面记忆：mid -> 该账号被认出过大肥鱼的页面键列表（上游 `seen`）。
  static Map<String, List<String>> get history {
    final raw = _cache?.get(_historyKey);
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: (entry.value as List)
              .whereType<String>()
              .toList(),
    };
  }

  /// 在当前页面以外，该账号被认出过的页面数（上游 `memory.prior`）。
  static int priorPages(String id, String page) {
    final raw = _cache?.get(_historyKey);
    final pages = raw is Map ? raw[id] : null;
    if (pages is! List) return 0;
    return pages.where((p) => p is String && p != page).length;
  }

  /// 记录某账号在当前页面被认出（上游 `memory.mark`）。
  ///
  /// 只在离线分数达到阈值时调用，避免前科自我强化。
  static Future<void> markSeen(
    String id,
    String name,
    String page,
  ) async {
    if (id.isEmpty || page.isEmpty) return;
    final all = history;
    final pages = all[id] ?? const <String>[];
    if (pages.contains(page)) return;
    all[id] = [page, ...pages.take(5)];
    await _cache?.put(_historyKey, all);
  }

  static Future<void> clearHistory() async {
    await _cache?.delete(_historyKey);
    _touch();
  }

  // ---------------------------------------------------------------- 统计

  /// 累计清场条数与字符数（上游 `stats`）。
  static ({int total, int chars}) get stats {
    final raw = _cache?.get(_statsKey);
    if (raw is! Map) return (total: 0, chars: 0);
    return (
      total: raw['total'] is int ? raw['total'] as int : 0,
      chars: raw['chars'] is int ? raw['chars'] as int : 0,
    );
  }

  /// 记一笔清场战绩；撤销时传负数（上游 `recordKick`）。
  static Future<void> recordSweep(int count, int chars) async {
    final current = stats;
    await _cache?.put(_statsKey, {
      'total': (current.total + count).clamp(0, 1 << 31),
      'chars': (current.chars + chars).clamp(0, 1 << 31),
    });
    _touch();
  }
}
