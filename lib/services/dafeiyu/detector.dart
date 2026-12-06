// Ported from liyupi/dafeiyu-cleaner, MIT. See docs/licenses/dafeiyu-cleaner-MIT.txt.
import 'dart:math' as math;

part 'rules.dart';

enum FishLevel { ordinary, suspect, likely }

class FishAccount {
  const FishAccount({
    required this.id,
    required this.name,
    this.sign = '',
    this.level,
    this.official,
    this.vip = false,
    this.avatarBlue,
  });

  final String id, name, sign;
  final int? level, official;
  final bool vip;
  final double? avatarBlue;
}

class FishComment {
  const FishComment({
    required this.id,
    required this.account,
    required this.text,
    this.rootId,
  });

  final String id, text;
  final String? rootId;
  final FishAccount account;

  bool get isReply => rootId != null;
}

class FishReason {
  const FishReason(this.weight, this.label);

  final int weight;
  final String label;
}

class FishResult {
  const FishResult(this.score, this.reasons, {this.rawScore});

  final int score;
  final int? rawScore;
  final List<FishReason> reasons;

  FishLevel levelAt(int threshold) => score >= threshold
      ? FishLevel.likely
      : score >= math.max(25, threshold - 25)
      ? FishLevel.suspect
      : FishLevel.ordinary;
}

class _Rule {
  const _Rule(this.pattern, this.weight, this.label, [this.cap]);

  final RegExp pattern;
  final int weight;
  final String label;
  final int? cap;
}

final _invisible = RegExp(r'[\u200b-\u200f\u2060\ufeff]');
final _spaces = RegExp(r'[\u00a0\u3000]');
final _mention = RegExp(r'@([^\s@:：，,。！!?？]{1,24})');
final _leadingMention = RegExp(r'^\s*@([^\s@:：，,。！!?？]{1,24})\s*([\s\S]*)$');
final _emoji = RegExp(r'\[[^\]]{1,12}\]');
final _filler = RegExp(r'的|の|家|大|小|肥|鱼|鲸|娘|蓝色|蓝|白饭|吃|爱|不|是|之|[\s_\-—·・.\d]');
final _fishSuffix = RegExp(r'(?:的|の)(?:大|小)?肥?(?:鱼|鲸)$');
final _replyTarget = RegExp(r'^回复\s*@([^\s:：]{1,24})\s*[:：]?\s*([\s\S]*)$');
final _callout = RegExp(
  r'大?肥鱼|肥鲸|人机|鱼小弟|回去干活|回家吃白饭|是\s*(?:AI|bot|机器人)|(?:AI|bot|机器人)(?:吧|吗|是吧|无疑|实锤)|别刷了|又是你|ds\s*味|deepseek\s*味',
  caseSensitive: false,
);
final _aiTitle = RegExp(
  r'deep\s*seek|鲸鱼娘|大肥鱼|白饭|\bAI\b|AIGC|大模型|本鲸',
  caseSensitive: false,
);
final _seriesTitle = RegExp(
  r'【?Day\s*\d+|第\s*\d+\s*天|\bD\d+\b',
  caseSensitive: false,
);

String _clean(String text) =>
    text.replaceAll(_invisible, '').replaceAll(_spaces, ' ');

Iterable<String> fishMentions(String text) =>
    _mention.allMatches(_clean(text)).map((m) => m[1]!);

bool looksLikeFishName(String name) {
  final cleaned = _clean(name).replaceAll('鱼京', '鲸');
  return _fishSuffix.hasMatch(cleaned) ||
      _ruleScore(cleaned, _nameRules, []) >= 40;
}

bool _ownerLink(String name, String target) {
  if (name.isEmpty || target.isEmpty) return false;
  if (name == target) return true;
  final core = name.replaceAll(_filler, '');
  if (core.length == 1) {
    return RegExp(r'[一-龥]').hasMatch(core) && target.contains(core);
  }
  for (var i = 0; i + 2 <= core.length; i++) {
    if (target.contains(core.substring(i, i + 2))) return true;
  }
  return false;
}

int _ruleScore(String text, List<_Rule> rules, List<FishReason> reasons) {
  var score = 0;
  for (final rule in rules) {
    if (!rule.pattern.hasMatch(text)) continue;
    final cap = rule.cap;
    final w = cap == null
        ? rule.weight
        : math.min(cap, rule.weight * rule.pattern.allMatches(text).length);
    score += w;
    reasons.add(FishReason(w, rule.label));
  }
  return score;
}

FishResult scoreFishText(FishComment comment) {
  final text = _clean(comment.text);
  final reasons = <FishReason>[];
  var score = _ruleScore(text, _textRules, reasons);
  void add(int weight, String label) {
    score += weight;
    reasons.add(FishReason(weight, label));
  }

  if (fishMentions(text)
      .any((target) => _ownerLink(_clean(comment.account.name), target))) {
    add(25, '@ 对象与自己的昵称相似');
  }
  final lead = _leadingMention.firstMatch(text);
  if (lead != null && !comment.isReply) {
    final rest = lead[2]!.replaceAll(_emoji, '').trim();
    if (rest.isEmpty) {
      add(15, '只 @ 一人，没有其他内容');
    } else if (rest.length >= 14) {
      add(20, '开头 @ 一人后长篇介绍');
    }
  }
  final length = text.replaceAll(_emoji, '').length;
  if (length > 150) {
    add(8, '长评论（$length 字）');
  } else if (length > 70) {
    add(4, '评论偏长且工整');
  }
  if (score < 40) score += _ruleScore(text, _humanRules, reasons);
  return FishResult(score.clamp(-20, 75), reasons);
}

FishResult scoreFishAccount(FishAccount account) {
  final reasons = <FishReason>[];
  final name = _clean(account.name);
  var score = math.min(55, _ruleScore(name, _nameRules, reasons));
  void add(int weight, String label) {
    score += weight;
    reasons.add(FishReason(weight, label));
  }

  if (score == 0 && name.contains('鱼')) add(8, '昵称带「鱼」');
  score += math.min(40, _ruleScore(_clean(account.sign), _signRules, reasons));
  if (account.level case final level?) {
    if (level <= 2) {
      add(14, 'Lv$level 低等级');
    } else if (level == 3) {
      add(6, 'Lv3 账号');
    } else if (level >= 6) {
      add(-10, 'Lv6 账号');
    }
  }
  if (account.official == 0 || account.official == 1) add(-25, '有官方认证');
  if (account.vip) add(-6, '开通大会员');
  if (account.avatarBlue case final blue?) {
    if (blue >= .4) {
      add(22, '头像含较多蓝色（${(blue * 100).round()}%）');
    } else if (blue >= .25) {
      add(12, '头像蓝色占比偏高');
    }
  }
  return FishResult(score, reasons);
}

FishResult judgeFish(
  FishAccount account,
  Iterable<FishComment> comments, {
  String? upId,
  int callouts = 0,
  int priorPages = 0,
}) {
  final base = scoreFishAccount(account);
  var best = const FishResult(0, []);
  var positive = 0, tops = 0, count = 0;
  for (final comment in comments) {
    count++;
    if (!comment.isReply) tops++;
    final r = scoreFishText(comment);
    positive += math.max(0, r.score);
    if (r.score > best.score || best.reasons.isEmpty) best = r;
  }
  var score = base.score + best.score;
  final reasons = [...base.reasons, ...best.reasons];
  void add(int weight, String label) {
    score += weight;
    reasons.add(FishReason(weight, label));
  }

  if (tops >= 3) add(math.min(15, 5 * (tops - 1)), '同页有 $tops 条主评论');
  if (count >= 2 && positive - math.max(0, best.score) >= 20) {
    add(8, '多条评论具有相似特征');
  }
  if (account.id == upId) add(-40, '投稿者本人');
  if (callouts > 0) {
    add(math.min(20, 12 + (callouts - 1) * 4), '有 $callouts 个不同账号点名');
  }
  final raw = score.clamp(0, 99);
  if (priorPages > 0) {
    add(
      priorPages == 1 ? 10 : math.min(30, 10 + priorPages * 6),
      '其他页面也出现相似特征',
    );
  }
  reasons.sort((a, b) => b.weight.compareTo(a.weight));
  return FishResult(score.clamp(0, 99), reasons, rawScore: raw);
}

Map<String, int> fishCallouts(Iterable<FishComment> comments) {
  final byId = <String, String>{}, byName = <String, String>{};
  for (final c in comments) {
    byId[c.id] = c.account.id;
    if (c.account.name.isNotEmpty) byName[c.account.name] = c.account.id;
  }
  final mentions = <String, Set<String>>{};
  for (final c in comments) {
    if (!c.isReply) continue;
    final text = _clean(c.text);
    final match = _replyTarget.firstMatch(text);
    final target = match == null ? byId[c.rootId] : byName[match[1]];
    if (target == null ||
        target == c.account.id ||
        !_callout.hasMatch(match?[2] ?? text)) {
      continue;
    }
    mentions.putIfAbsent(target, () => {}).add(c.account.id);
  }
  return mentions.map((key, users) => MapEntry(key, users.length));
}

FishResult judgeFishProfile(
  FishAccount account,
  Iterable<({String title, DateTime published})> videos, {
  int fans = 0,
  required DateTime now,
}) {
  final base = scoreFishAccount(account);
  var score = base.score;
  final reasons = [...base.reasons];
  void add(int weight, String label) {
    score += weight;
    reasons.add(FishReason(weight, label));
  }

  var total = 0, matching = 0, series = 0, recent = 0;
  var oldest = now;
  for (final video in videos) {
    total++;
    if (_aiTitle.hasMatch(video.title)) matching++;
    if (_seriesTitle.hasMatch(video.title)) series++;
    if (video.published.isAfter(now) ||
        now.difference(video.published) >= const Duration(days: 14)) {
      continue;
    }
    recent++;
    if (video.published.isBefore(oldest)) oldest = video.published;
  }
  final perDay = recent / math.max(1, now.difference(oldest).inHours / 24);
  if (perDay >= 3) {
    add(25, '近期日均投稿 ${perDay.toStringAsFixed(1)} 条');
  } else if (perDay >= .9 && recent >= 4) {
    add(12, '近两周投稿 $recent 条');
  }
  if (total >= 3 && matching / total >= .4) add(12, '投稿中经常出现相关主题');
  if (series >= 3) add(8, '多条投稿以「Day N」等连续编号命名');
  if ((account.level ?? 99) <= 2 && fans >= 10000) add(6, '低等级且有较多关注者');
  reasons.sort((a, b) => b.weight.compareTo(a.weight));
  return FishResult(score.clamp(0, 99), reasons);
}

/// Ratio of opaque pixels in the upstream HSV blue range.
double fishBlueRatio(List<int> rgba) {
  var blue = 0, pixels = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] == 0) continue;
    pixels++;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final min = math.min(r, g);
    if (b < r || b < g || b <= 255 * .18 || (b - min) / b <= .35) continue;
    final hue = 60 * (4 + (r - g) / (b - min));
    if (hue >= 205 && hue <= 250) blue++;
  }
  return pixels == 0 ? 0 : blue / pixels;
}
