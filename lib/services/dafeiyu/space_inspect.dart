/// 大肥鱼消除计划 · 空间主页鉴定。
///
/// 移植自上游 dafeiyu-cleaner（MIT License）的 `src/space.js` `S.inspect`，
/// 引用提交 32866038316f81d77557f20a213b8c3723bf9ce0（v1.4.0）。
///
/// 打分逻辑在 `detector.dart` 的 [judgeFishProfile]（纯计算、有测试）。
/// 这里负责取数据：
/// - 资料卡来自 BiliFox 空间页已有的 `SpaceCard`（昵称、签名、等级、
///   认证、大会员、粉丝、头像），不重复请求；
/// - 投稿列表按上游请求公开接口 `recArchivesByKeywords` 拿精确 pubdate，
///   用于「日更频率」「Day N 流水线」「AI 投稿占比」三条规则；
/// - 头像蓝色占比可选：仅在用户开启头像检测时才拉头像。
///
/// 网络层用独立的 Dio（带浏览器 UA、不带 BiliFox 登录 Cookie），
/// 只访问 B 站公开资料接口。
library;

import 'dart:convert' show jsonDecode;

import 'package:bilifox/http/browser_ua.dart';
import 'package:bilifox/services/dafeiyu/avatar.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:dio/dio.dart';

/// 空间鉴定所需的资料卡信息（从 BiliFox 的 `SpaceCard` 转来）。
class FishSpaceCard {
  const FishSpaceCard({
    required this.mid,
    required this.name,
    this.sign,
    this.level,
    this.official,
    this.vip,
    this.avatar,
    this.fans = 0,
    this.archiveCount = 0,
    this.verifyDesc = '',
  });

  final String mid;
  final String name;
  final String? sign;
  final int? level;
  final int? official;
  final int? vip;
  final String? avatar;
  final int fans;
  final int archiveCount;
  final String verifyDesc;
}

/// 一次空间鉴定结果。
class FishSpaceReport {
  const FishSpaceReport({
    required this.verdict,
    required this.card,
    this.archiveCount = 0,
    this.avatarBlue,
  });

  final FishVerdict verdict;
  final FishSpaceCard card;
  final int archiveCount;
  final double? avatarBlue;
}

/// 投稿公开接口（与上游 `space.js` 一致）。
const String kSpaceArchivesEndpoint =
    'https://api.bilibili.com/x/series/recArchivesByKeywords';

/// 拉取最近 30 条投稿（标题 + 发布时间秒），失败返回空列表。
Future<List<FishArchive>> fetchSpaceArchives(
  String mid, {
  Dio? dio,
}) async {
  final client = dio ?? Dio();
  try {
    final response = await client.get<dynamic>(
      kSpaceArchivesEndpoint,
      queryParameters: {
        'mid': mid,
        'keywords': '',
        'ps': 30,
        'pn': 1,
        'orderby': 'pubdate',
      },
      options: Options(
        headers: {
          'User-Agent': BrowserUa.pc,
          'Referer': 'https://space.bilibili.com/',
        },
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    final data = response.data;
    Map<String, dynamic>? decoded;
    if (data is String) {
      try {
        decoded = jsonDecode(data) as Map<String, dynamic>;
      } catch (_) {
        return const [];
      }
    } else if (data is Map) {
      decoded = Map<String, dynamic>.from(data);
    }
    decoded ??= const {};
    if (decoded['code'] != 0 || decoded['data'] is! Map) return const [];
    final archives = (decoded['data'] as Map)['archives'];
    if (archives is! List) return const [];
    final out = <FishArchive>[];
    for (final item in archives) {
      if (item is! Map) continue;
      final title = item['title'];
      final pubdate = item['pubdate'] ?? item['ctime'];
      if (title is! String) continue;
      final t = pubdate is int
          ? pubdate
          : (pubdate is num ? pubdate.toInt() : 0);
      out.add(FishArchive(title: title, published: t));
    }
    return out;
  } catch (_) {
    return const [];
  } finally {
    if (dio == null) client.close();
  }
}

/// 组装鉴定输入并执行空间鉴定。
///
/// [dio] 可注入（测试用）。[avatarCheck] 是否拉头像算蓝色占比；调用方
/// 应传 [DafeiyuPrefs.avatarCheckActive]。[deepSeekJudge] 为可选的
/// DeepSeek 精判回调，返回空间 AI 概率；不传则只做离线判定。
Future<FishSpaceReport> inspectSpace(
  FishSpaceCard card, {
  Dio? dio,
  bool avatarCheck = false,
  DateTime? now,
  Future<int?> Function(FishSpaceReport report)? deepSeekJudge,
}) async {
  final archives = await fetchSpaceArchives(card.mid, dio: dio);

  double? avatarBlue;
  if (avatarCheck && card.avatar != null && card.avatar!.isNotEmpty) {
    avatarBlue = await fetchAvatarBlue(card.avatar, dio: dio);
  }

  final account = FishAccount(
    id: card.mid,
    name: card.name,
    sign: card.sign,
    level: card.level,
    official: card.official,
    vip: card.vip,
    avatar: card.avatar,
    avatarBlue: avatarBlue,
  );
  var verdict = judgeFishProfile(
    account,
    archives: archives,
    fans: card.fans,
    archiveCount: card.archiveCount,
    verifyDesc: card.verifyDesc,
    now: now ?? DateTime.now(),
  );

  final report = FishSpaceReport(
    verdict: verdict,
    card: card,
    archiveCount: archives.length,
    avatarBlue: avatarBlue,
  );

  // 可选 DeepSeek 空间精判：把离线分与 AI 分按 30/70 混合（上游口径）。
  if (deepSeekJudge != null) {
    final ai = await deepSeekJudge(report);
    if (ai != null) {
      final score = (verdict.score * 0.3 + ai.clamp(0, 100) * 0.7).round();
      verdict = FishVerdict(
        score: score.clamp(0, 99),
        rawScore: verdict.rawScore,
        reasons: verdict.reasons,
        offlineScore: verdict.score,
        aiScore: ai,
      );
      return FishSpaceReport(
        verdict: verdict,
        card: card,
        archiveCount: archives.length,
        avatarBlue: avatarBlue,
      );
    }
  }
  return report;
}
