/// 大肥鱼消除计划 · 离线识别引擎。
///
/// 移植自上游 dafeiyu-cleaner（MIT License）的 `src/detector.js`，
/// 引用提交 32866038316f81d77557f20a213b8c3723bf9ce0（v1.4.0）。
/// 保留上游的打分口径：文本 0~75、账号分叠加、阈值默认 60、
/// `levelOf` 的 fish / suspect / human 三档。
///
/// 与上游的差异（因平台能力不同）：
/// - 头像蓝色占比（`avatarBlue`）已移植：用 `dart:ui` 解码缩放到 32×32
///   后逐像素算 HSV（见 `avatar.dart`），口径与上游 canvas 版一致。由于
///   需要额外联网拉头像，默认关闭，需在设置里主动开启；拿不到头像时不
///   加分（与上游 avatarBlue 为 null 一致）。
/// - 签名（`sign`）在 BiliFox 的 gRPC 评论数据里没有，所以评论区判定
///   拿不到签名分；空间鉴定走 HTTP 资料卡时才有签名，见 [scoreFishProfile]。
/// - 上游的「前科」记忆按浏览器页面（BV 号）记录，这里按
///   `replyType:oid` 记录，语义一致。
library;

import 'package:bilifox/services/dafeiyu/avatar.dart';
import 'package:bilifox/services/dafeiyu/rules.dart';

/// 判定等级（上游 `levelOf` 的三档）。
enum FishLevel {
  /// 判定为大肥鱼。
  fish('大肥鱼'),

  /// 可疑，需要人工确认。
  suspect('疑似肥鱼'),

  /// 判定为人类。
  human('人类');

  const FishLevel(this.label);

  final String label;
}

/// 一条命中理由（上游 `reasons` 元素）。
class FishReason {
  const FishReason({
    required this.weight,
    required this.why,
    required this.tag,
    this.hit,
  });

  /// 分值，正数加分、负数减分。
  final int weight;

  /// 理由文案。
  final String why;

  /// 来源标签：text / human / name / sign / level / verify / vip /
  /// owner / repeat / up / callout / history / list / ai。
  final String tag;

  /// 命中的原文片段（上游截断到 16 字符）。
  final String? hit;

  @override
  String toString() => 'FishReason($weight, $why, $tag)';
}

/// 单项打分结果。
class FishScore {
  const FishScore({required this.score, required this.reasons});

  final int score;
  final List<FishReason> reasons;
}

/// 账号资料（上游 `scoreAccount` 的入参 `acc`）。
class FishAccount {
  const FishAccount({
    required this.id,
    required this.name,
    this.sign,
    this.level,
    this.official,
    this.vip,
    this.avatar,
    this.avatarBlue,
  });

  /// 用户 mid，字符串形式。
  final String id;

  /// 昵称。
  final String name;

  /// 个性签名；评论区数据里没有，仅空间鉴定可用。
  final String? sign;

  /// 等级；null 表示未知（上游 `+acc.level || 0` 会把未知当 0，
  /// 这里保留 null 以便区分，避免把「拿不到等级」当成「Lv0 新号」）。
  final int? level;

  /// 认证类型，0/1 为有官方认证（上游 `verify`）。
  final int? official;

  /// 大会员类型，>0 为开通（上游 `vip`）。
  final int? vip;

  /// 头像地址，仅用于展示，不参与打分。
  final String? avatar;

  /// 头像蓝色占比（0~1，由 [fishAvatarBlue] 异步算出后回填）。
  ///
  /// null 表示没取到头像或未开启头像检测，不参与打分（上游 `avatarBlue`
  /// 为 null 时的行为）。
  final double? avatarBlue;
}

/// 一条参与判定的评论（上游 `judge` 的 `texts` 元素）。
class FishComment {
  const FishComment({
    required this.id,
    required this.account,
    required this.text,
    this.rootId,
    this.parentId,
  });

  /// 评论 rpid。
  final String id;

  final FishAccount account;

  /// 评论正文。
  final String text;

  /// 根评论 id；非空表示楼中楼回复。
  final String? rootId;

  /// 直接父评论 id。
  final String? parentId;

  /// 是否楼中楼回复（上游 `isReply`）。
  bool get isReply => rootId != null && rootId!.isNotEmpty;
}

/// 文本规范化：去零宽字符、全角空白转半角（上游 `clean`）。
String fishClean(String? input) {
  if (input == null || input.isEmpty) return '';
  return input.replaceAll(kZeroWidth, '').replaceAll(kWideSpace, ' ');
}

List<FishReason> _applyRules(
  String text,
  List<FishRule> rules,
  String tag,
) {
  final reasons = <FishReason>[];
  for (final rule in rules) {
    final hit = rule.firstHit(text);
    if (hit == null) continue;
    var weight = rule.weight;
    if (rule.cap case final cap?) {
      weight = (rule.weight * rule.hitCount(text)).clamp(0, cap);
    }
    reasons.add(
      FishReason(weight: weight, why: rule.why, tag: tag, hit: hit),
    );
  }
  return reasons;
}

/// 判断 @ 的人是不是账号的主人（上游 `ownerLink`）。
bool fishOwnerLink(String? uname, String? mention) {
  if (uname == null || uname.isEmpty) return false;
  if (mention == null || mention.isEmpty) return false;
  if (uname == mention) return true;
  final core = uname.replaceAll(kOwnerFiller, '');
  if (core.isEmpty) return false;
  if (core.length >= 2) {
    for (var i = 0; i + 2 <= core.length; i++) {
      if (mention.contains(core.substring(i, i + 2))) return true;
    }
    return false;
  }
  return kCjk.hasMatch(core) && mention.contains(core);
}

/// 单条评论文本得分（上游 `scoreText`，0~75，实际下限 -20）。
FishScore scoreFishText(
  String text, {
  String? uname,
  bool isReply = false,
}) {
  final cleaned = fishClean(text);
  final reasons = <FishReason>[];
  var score = 0;
  for (final reason in _applyRules(cleaned, kTextRules, 'text')) {
    score += reason.weight;
    reasons.add(reason);
  }

  final lead = kLeadingMention.firstMatch(cleaned);
  final mentions = kAnyMention
      .allMatches(cleaned)
      .map((m) => m.group(1) ?? '')
      .where((m) => m.isNotEmpty)
      .toList();
  if (mentions.any((m) => fishOwnerLink(uname, m))) {
    score += 25;
    reasons.add(
      const FishReason(
        weight: 25,
        why: '@ 的是自己的主人（昵称同款）',
        tag: 'owner',
      ),
    );
  }
  if (lead != null && !cleaned.startsWith('回复') && !isReply) {
    final rest = (lead.group(2) ?? '').replaceAll(kEmoteBracket, '').trim();
    if (rest.isEmpty) {
      score += 15;
      reasons.add(
        const FishReason(
          weight: 15,
          why: '只 @ 了一个人，话都没说',
          tag: 'text',
        ),
      );
    } else if (rest.length >= 14) {
      score += 20;
      reasons.add(
        const FishReason(
          weight: 20,
          why: '开头 @ 一个人然后长篇安利',
          tag: 'text',
        ),
      );
    }
  }

  final length = cleaned.replaceAll(kEmoteBracket, '').length;
  if (length > 150) {
    score += 8;
    reasons.add(
      FishReason(weight: 8, why: '一口气写了 $length 字小作文', tag: 'text'),
    );
  } else if (length > 70) {
    score += 4;
    reasons.add(
      const FishReason(weight: 4, why: '评论偏长且工整', tag: 'text'),
    );
  }

  if (score < 40) {
    for (final reason in _applyRules(cleaned, kHumanRules, 'human')) {
      score += reason.weight;
      reasons.add(reason);
    }
  }
  return FishScore(score: score.clamp(-20, 75), reasons: reasons);
}

/// 账号得分：名字 + 签名 + 等级 + 认证 + 会员（上游 `scoreAccount`）。
FishScore scoreFishAccount(FishAccount account) {
  final reasons = <FishReason>[];
  final uname = fishClean(account.name);

  var name = 0;
  for (final rule in kNameRules) {
    if (rule.firstHit(uname) == null) continue;
    name += rule.weight;
    reasons.add(FishReason(weight: rule.weight, why: rule.why, tag: 'name'));
  }
  if (name == 0 && uname.contains('鱼')) {
    name = 8;
    reasons.add(
      const FishReason(weight: 8, why: '名字里有鱼', tag: 'name'),
    );
  }
  name = name.clamp(0, 55);

  var score = name;
  final signText = fishClean(account.sign);
  if (signText.isNotEmpty) {
    var sign = 0;
    final signReasons = _applyRules(signText, kSignRules, 'sign');
    for (final reason in signReasons) {
      sign += reason.weight;
    }
    sign = sign.clamp(0, 40);
    if (sign != 0) reasons.addAll(signReasons);
    score += sign;
  }

  final level = account.level;
  if (level != null) {
    if (level <= 2) {
      score += 14;
      reasons.add(
        FishReason(weight: 14, why: 'Lv$level 新号', tag: 'level'),
      );
    } else if (level == 3) {
      score += 6;
      reasons.add(
        const FishReason(weight: 6, why: 'Lv3 小号', tag: 'level'),
      );
    } else if (level >= 6) {
      score -= 10;
      reasons.add(
        const FishReason(weight: -10, why: 'Lv6 老冲浪人', tag: 'level'),
      );
    }
  }

  final official = account.official;
  if (official == 0 || official == 1) {
    score -= 25;
    reasons.add(
      const FishReason(weight: -25, why: '有官方认证', tag: 'verify'),
    );
  }

  final vip = account.vip;
  if (vip != null && vip > 0) {
    score -= 6;
    reasons.add(
      const FishReason(
        weight: -6,
        why: '开着大会员（鱼不会自己充钱）',
        tag: 'vip',
      ),
    );
  }

  // 头像蓝色占比（上游 scoreAccount 的 avatar 段）。
  final avatar = FishAvatarVerdict.fromRatio(account.avatarBlue);
  if (avatar.weight != 0 && avatar.why != null) {
    score += avatar.weight;
    reasons.add(
      FishReason(weight: avatar.weight, why: avatar.why!, tag: 'avatar'),
    );
  }

  return FishScore(score: score, reasons: reasons);
}

/// 只看名字像不像大肥鱼（上游 `fishName`，用于被 @ 的对象）。
bool looksLikeFishName(String? name) {
  final normalized = fishClean(name).replaceAll(kSplitWhale, '鲸');
  if (normalized.isEmpty) return false;
  if (kPetNameTail.hasMatch(normalized)) return true;
  var score = 0;
  for (final rule in kNameRules) {
    if (rule.firstHit(normalized) != null) score += rule.weight;
  }
  return score >= 40;
}

/// 综合判定结果。
class FishVerdict {
  const FishVerdict({
    required this.score,
    required this.rawScore,
    required this.reasons,
    this.offlineScore,
    this.aiScore,
    this.aiReason,
  });

  /// 最终分数 0~99。
  final int score;

  /// 不含「前科」的分数，用于决定是否记前科，避免自我强化。
  final int rawScore;

  final List<FishReason> reasons;

  /// 离线分数；接入 DeepSeek 精判后与 [score] 不同。
  final int? offlineScore;

  /// DeepSeek 给出的 AI 概率。
  final int? aiScore;

  /// DeepSeek 的一句判词。
  final String? aiReason;

  /// 按阈值取等级（上游 `levelOf`）。
  FishLevel levelAt(int threshold) {
    if (score >= threshold) return FishLevel.fish;
    if (score >= (threshold - 25).clamp(25, threshold)) {
      return FishLevel.suspect;
    }
    return FishLevel.human;
  }

  /// 等级文案标签。
  String labelAt(int threshold) => levelAt(threshold).label;
}

/// 综合判定一个账号（上游 `judge`）。
///
/// [comments] 是该账号在当前页面的评论；[upId] 是 UP 主 mid；
/// [priorPages] 是该账号在其它页面被认出的次数；[calledOut] 是楼中楼里
/// 点名它是大肥鱼的人数。
FishVerdict judgeFish(
  FishAccount account,
  List<FishComment> comments, {
  String? upId,
  int? topCount,
  int priorPages = 0,
  int calledOut = 0,
  int? aiScore,
  String? aiReason,
}) {
  final accountScore = scoreFishAccount(account);
  var best = const FishScore(score: 0, reasons: <FishReason>[]);
  var textSum = 0;
  var hasBest = false;
  for (final comment in comments) {
    final result = scoreFishText(
      comment.text,
      uname: account.name,
      isReply: comment.isReply,
    );
    textSum += result.score > 0 ? result.score : 0;
    if (result.score > best.score || !hasBest) {
      best = result;
      hasBest = true;
    }
  }

  var score = accountScore.score + best.score;
  final reasons = <FishReason>[...accountScore.reasons, ...best.reasons];

  final top = topCount ?? comments.length;
  if (top >= 3) {
    final weight = (5 * (top - 1)).clamp(0, 15);
    score += weight;
    reasons.add(
      FishReason(weight: weight, why: '在本页刷了 $top 条', tag: 'repeat'),
    );
  }
  if (comments.length >= 2 &&
      textSum - (best.score > 0 ? best.score : 0) >= 20) {
    score += 8;
    reasons.add(
      const FishReason(weight: 8, why: '每条都是一个味儿', tag: 'repeat'),
    );
  }
  if (upId != null && upId.isNotEmpty && upId == account.id) {
    score -= 40;
    reasons.add(
      const FishReason(weight: -40, why: 'UP 主本人，给点面子', tag: 'up'),
    );
  }
  if (calledOut > 0) {
    final weight = (12 + (calledOut - 1) * 4).clamp(0, 20);
    score += weight;
    reasons.add(
      FishReason(
        weight: weight,
        why: calledOut > 1 ? '被 $calledOut 个人点名是大肥鱼' : '楼中楼有人点名它是大肥鱼',
        tag: 'callout',
      ),
    );
  }

  final raw = score.clamp(0, 99);
  if (priorPages >= 2) {
    final weight = (10 + priorPages * 6).clamp(0, 30);
    score += weight;
    reasons.add(
      FishReason(
        weight: weight,
        why: '前科：在另外 $priorPages 个页面也被认出是大肥鱼',
        tag: 'history',
      ),
    );
  } else if (priorPages == 1) {
    score += 10;
    reasons.add(
      const FishReason(
        weight: 10,
        why: '前科：在别的页面被认出过一次',
        tag: 'history',
      ),
    );
  }

  var finalScore = score.clamp(0, 99);
  final offline = finalScore;
  if (aiScore != null) {
    finalScore = (offline * 0.45 + aiScore.clamp(0, 100) * 0.55).round();
    finalScore = finalScore.clamp(0, 99);
  }

  final sorted = reasons.where((r) => r.weight != 0).toList()
    ..sort((a, b) => b.weight.compareTo(a.weight));

  return FishVerdict(
    score: finalScore,
    rawScore: raw,
    reasons: sorted,
    offlineScore: aiScore == null ? null : offline,
    aiScore: aiScore,
    aiReason: aiReason,
  );
}

/// 楼中楼点名统计（上游 `callouts`）。
///
/// 返回 `mid -> 被几个不同的人点名`。只统计回复，且点名者与被点名者
/// 不能是同一人。
Map<String, int> fishCallouts(List<FishComment> comments) {
  final byId = <String, FishComment>{};
  final byName = <String, String>{};
  for (final comment in comments) {
    byId[comment.id] = comment;
    if (comment.account.name.isNotEmpty) {
      byName[comment.account.name] = comment.account.id;
    }
  }

  final who = <String, Set<String>>{};
  for (final comment in comments) {
    if (!comment.isReply) continue;
    final text = fishClean(comment.text);
    final match = kReplyPrefix.firstMatch(text);
    String? target;
    String body;
    if (match != null) {
      target = byName[match.group(1) ?? ''];
      body = match.group(2) ?? '';
    } else {
      target = byId[comment.rootId ?? '']?.account.id;
      body = text;
    }
    if (target == null || target.isEmpty) continue;
    if (target == comment.account.id) continue;
    if (!kCallout.hasMatch(body)) continue;
    (who[target] ??= <String>{}).add(comment.account.id);
  }
  return {for (final entry in who.entries) entry.key: entry.value.length};
}

/// 一条投稿（空间鉴定用，上游 `space.js` 的 `videos` 元素）。
class FishArchive {
  const FishArchive({required this.title, required this.published});

  final String title;

  /// 发布时间（秒级 Unix 时间戳）。
  final int published;
}

/// 空间主页离线鉴定（上游 `S.inspect` 的打分部分）。
///
/// 上游会额外请求资料卡与投稿列表并分析头像颜色；这里接收已取到的
/// 资料，只做纯计算，不发任何网络请求。
FishVerdict judgeFishProfile(
  FishAccount account, {
  List<FishArchive> archives = const [],
  int fans = 0,
  int archiveCount = 0,
  String verifyDesc = '',
  required DateTime now,
}) {
  final base = scoreFishAccount(account);
  var score = base.score;
  final reasons = <FishReason>[...base.reasons];

  final nowSeconds = now.millisecondsSinceEpoch ~/ 1000;
  final recent = archives
      .where((v) => nowSeconds - v.published < 14 * 86400)
      .toList();
  if (recent.isNotEmpty) {
    final first = recent
        .map((v) => v.published)
        .reduce((a, b) => a < b ? a : b);
    final days = ((nowSeconds - first) / 86400).clamp(1, 1 << 30);
    final perDay = recent.length / days;
    if (perDay >= 3) {
      score += 25;
      reasons.add(
        FishReason(
          weight: 25,
          why: '日更 ${perDay.toStringAsFixed(1)} 条，比本鲸吃饭还勤',
          tag: 'space',
        ),
      );
    } else if (perDay >= 0.9 && recent.length >= 4) {
      score += 12;
      reasons.add(
        FishReason(
          weight: 12,
          why: '近两周 ${recent.length} 条，几乎天天更',
          tag: 'space',
        ),
      );
    }
  }

  if (archives.length >= 3) {
    final aiTitles = archives
        .where((v) => kSpaceAiTitle.hasMatch(v.title))
        .length;
    final ratio = aiTitles / archives.length;
    if (ratio >= 0.4) {
      score += 12;
      reasons.add(
        FishReason(
          weight: 12,
          why: '${(ratio * 100).round()}% 的投稿都在聊鲸鱼和 AI',
          tag: 'space',
        ),
      );
    }
    final series = archives
        .where((v) => kSpaceSeriesTitle.hasMatch(v.title))
        .length;
    if (series >= 3) {
      score += 8;
      reasons.add(
        const FishReason(weight: 8, why: '「Day N」流水线日更', tag: 'space'),
      );
    }
  }

  final level = account.level ?? 0;
  if (level <= 2 && fans >= 10000) {
    score += 6;
    reasons.add(
      FishReason(
        weight: 6,
        why: 'Lv$level 却有 ${_fmtNum(fans)} 粉，涨粉像开了挂',
        tag: 'space',
      ),
    );
  }
  if (verifyDesc.isNotEmpty) {
    reasons.add(FishReason(weight: 0, why: '认证：$verifyDesc', tag: 'verify'));
  }

  final clamped = score.clamp(0, 99);
  final sorted = reasons.toList()..sort((a, b) => b.weight.compareTo(a.weight));
  return FishVerdict(
    score: clamped,
    rawScore: clamped,
    reasons: sorted,
  );
}

String _fmtNum(int n) =>
    n >= 10000 ? '${(n / 10000).toStringAsFixed(1)}万' : '$n';
