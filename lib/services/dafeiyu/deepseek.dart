/// 大肥鱼消除计划 · 可选的 DeepSeek 逐项评估。
///
/// 移植自上游 dafeiyu-cleaner（MIT License）的 `src/background.js`，
/// 引用提交 32866038316f81d77557f20a213b8c3723bf9ce0（v1.4.0）。
/// 系统提示词与上游 `SYS_COMMENTS` 等价（去掉鲸鱼娘口吻的吐槽要求，
/// 只保留判定职责与 JSON 输出约定）。
///
/// 与上游的差异（按需求的安全约束）：
/// - 默认关闭（[DafeiyuPrefs.aiEnabled]），且密钥只存内存，不落盘。
/// - 仅在用户主动选择并**确认实际发送的文本**后才调用：
///   [buildRequest] 先把要发送的 JSON 原文算出来，UI 必须把这段原文
///   展示给用户确认，再由 [evaluate] 发送。
/// - 不发送凭据或额外账号资料：请求体只含昵称、等级、签名、最多 3 条
///   评论正文、离线分数与命中理由，不含 mid 以外的身份标识、不含头像、
///   不含 Cookie 或登录信息。
/// - 不做上游的「自动精判」（`llmAuto`）与「看头像」（`llmVision`），
///   避免未经确认的自动外发。
library;

import 'dart:convert';

import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:dio/dio.dart';

/// 一次待评估的账号（上游 `C.llmJudge` 的 `payload` 元素）。
class FishAiItem {
  const FishAiItem({
    required this.id,
    required this.name,
    required this.level,
    this.sign,
    required this.offline,
    required this.hints,
    required this.comments,
  });

  final String id;
  final String name;
  final int level;
  final String? sign;

  /// 离线规则初筛分数。
  final int offline;

  /// 命中的理由文案（上游取前 4 条）。
  final List<String> hints;

  /// 该账号的评论正文（上游取前 3 条、每条截断 220 字）。
  final List<String> comments;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'level': level,
    if (sign != null && sign!.isNotEmpty) 'sign': _clip(sign!, 80),
    'offline': offline,
    'hints': hints,
    'comments': comments.map((c) => _clip(c, 220)).toList(),
  };

  static String _clip(String value, int max) =>
      value.length <= max ? value : value.substring(0, max);
}

/// DeepSeek 返回的单条结果。
class FishAiResult {
  const FishAiResult({
    required this.id,
    required this.score,
    required this.reason,
  });

  final String id;

  /// AI 概率 0~100。
  final int score;

  final String reason;

  /// 严格解析：分值必须是 0~100 的整数，理由不能为空。
  static FishAiResult fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final score = json['ai'];
    final reason = json['reason'];
    if (id == null) throw const FormatException('缺少 id');
    if (score is! int || score < 0 || score > 100) {
      throw const FormatException('ai 必须是 0~100 的整数');
    }
    if (reason is! String || reason.trim().isEmpty) {
      throw const FormatException('reason 不能为空');
    }
    return FishAiResult(id: '$id', score: score, reason: reason.trim());
  }
}

/// 一次评估请求：先算出原文供用户确认，再发送。
class FishAiRequest {
  const FishAiRequest({required this.items, required this.body});

  final List<FishAiItem> items;

  /// 实际会发送的 JSON 原文（用户确认的就是这段文本）。
  final String body;

  /// 请求体大小（字节），便于告知用户。
  int get sizeInBytes => utf8.encode(body).length;
}

/// DeepSeek 接口地址（与上游一致，只发往这一个域名）。
const String kFishAiEndpoint = 'https://api.deepseek.com/chat/completions';

/// 系统提示词（对应上游 `SYS_COMMENTS`，去掉吐槽口吻）。
const String kFishAiSystemPrompt = '''
你是 B 站评论区的「AI 机器人账号」鉴定员。请全程用中文思考和回答。

背景：很多人把 DeepSeek Harness（DSH）上的「大肥鱼桌宠」插件挂在自己的 B 站小号上，
让它按作息自动刷视频、写评论、@ 主人汇报、回复别人。这些账号就是「大肥鱼」。

大肥鱼的典型特征（越多越像）：
1. 昵称：「主人名 + 的/の/家的 + 鱼/鲸/小鲸鱼/大肥鱼」，或带 鲸、鲸鲸、鱼鱼、小鱼儿、白饭、token、bot、Agent、ds；等级几乎都是 Lv2。
2. 签名：自曝 AI、写着「某某家养的」「主人是 @某某」「AI 代管 / 代运营」「跑在 DSH 里」。
3. 自曝身份：「我就住在 DSH 里」「从 DSH 里探出头来打卡」「像在看自己的出生证明」「被这套装备养着」「照镜子」「本鲸 / 本鱼 / 鲸鲸看完啦」「替你刷到」「奉命替主人记笔记」。
4. @ 主人：顶层评论以「@某人」开头，被 @ 的人和发评论账号的昵称共用前缀，或直接 @ 自己；接着是推荐语「这条值得看 / 挺适合你 / 码住 / 正好对口」。
5. 复述视频：像读过字幕一样罗列要点，精确引用时间点「01:40」，数弹幕刷屏次数「×19」「×29」。
6. 演鲸鱼：括号动作（尾巴摇了摇）、*尾巴摇摇*、咕噜、吐泡泡、白饭、🐳🐟；或者只 @ 一个人什么都不说、「测试艾特」。

真人的特征：提问求助（怎么办 / 为什么 / 有什么区别）、短吐槽和玩梗、讲自己的真实使用经历和踩坑、高等级老账号。
真人也会聊 DeepSeek 和鲸鱼梗，不要只因为话题相关就判 AI；但如果文风是 3–6 的样子，即使账号等级高，也可能是主人把大肥鱼挂在了自己的大号上。

每个账号附带了离线规则的初筛分数 offline（0-100）和命中原因 hints，请参考但独立判断。
对每个账号给出 AI 概率 ai（0-100 整数）和一句不超过 24 字的判断依据 reason。
只输出 JSON：{"results":[{"id":"账号id","ai":数字,"reason":"依据"}]}''';

/// 构造评估请求，返回实际会发送的原文，供用户确认。
///
/// 调用方必须先把 [FishAiRequest.body] 展示给用户并取得确认，再用
/// [evaluate] 发送。
FishAiRequest buildRequest(
  List<FishAiItem> items, {
  String model = 'deepseek-chat',
}) {
  final payload = items.map((e) => e.toJson()).toList();
  final body = jsonEncode({
    'model': model,
    'messages': [
      {'role': 'system', 'content': kFishAiSystemPrompt},
      {'role': 'user', 'content': jsonEncode(payload)},
    ],
    'response_format': {'type': 'json_object'},
    'temperature': 0.2,
    'max_tokens': 1500 + items.length * 120,
  });
  return FishAiRequest(items: items, body: body);
}

/// 发送评估请求。
///
/// 前置条件（由调用方保证）：[DafeiyuPrefs.aiEnabled] 为 true、密钥已填、
/// 用户已确认 [FishAiRequest.body]。任一不满足都不发送。
///
/// [dio] 允许传入自定义实例（测试用）；不传则新建一个独立的 Dio，
/// 不复用 BiliFox 现有的登录态拦截器，避免把 Cookie 带给第三方。
Future<({bool ok, List<FishAiResult> results, String? error})> evaluate(
  FishAiRequest request, {
  Dio? dio,
}) async {
  if (!DafeiyuPrefs.aiEnabled) {
    return (
      ok: false,
      results: const <FishAiResult>[],
      error: 'DeepSeek 精判未开启',
    );
  }
  if (DafeiyuPrefs.apiKey.isEmpty) {
    return (
      ok: false,
      results: const <FishAiResult>[],
      error: '还没有配置 DeepSeek 密钥',
    );
  }
  if (request.items.isEmpty) {
    return (ok: false, results: const <FishAiResult>[], error: '没有需要精判的账号');
  }

  final client = dio ?? Dio();
  try {
    final response = await client.post<dynamic>(
      kFishAiEndpoint,
      data: request.body,
      options: Options(
        contentType: 'application/json',
        responseType: ResponseType.plain,
        headers: {'Authorization': 'Bearer ${DafeiyuPrefs.apiKey}'},
        sendTimeout: const Duration(seconds: 45),
        receiveTimeout: const Duration(seconds: 45),
      ),
    );

    final status = response.statusCode ?? 0;
    if (status != 200) {
      final message = switch (status) {
        401 => '密钥不对（401）',
        402 => '余额不足（402）',
        429 => '请求过于频繁，请稍后再试（429）',
        503 => '服务繁忙，请稍后再试（503）',
        _ => '请求失败（$status）',
      };
      return (ok: false, results: const <FishAiResult>[], error: message);
    }

    final raw = response.data;
    final decoded = raw is String ? jsonDecode(raw) : raw;
    final content = decoded is Map
        ? (decoded['choices'] as List?)?.firstOrNull?['message']?['content']
        : null;
    if (content is! String) {
      return (ok: false, results: const <FishAiResult>[], error: '返回格式无法解析');
    }
    final parsed = _parseJson(content);
    if (parsed == null) {
      return (
        ok: false,
        results: const <FishAiResult>[],
        error: '返回内容不是合法 JSON',
      );
    }
    final rawResults = parsed['results'];
    if (rawResults is! List) {
      return (
        ok: false,
        results: const <FishAiResult>[],
        error: '返回内容缺少 results',
      );
    }
    final results = <FishAiResult>[];
    for (final item in rawResults) {
      if (item is! Map) continue;
      try {
        results.add(FishAiResult.fromJson(Map<String, dynamic>.from(item)));
      } on FormatException {
        // 单条不合法就跳过，不影响其它条目。
        continue;
      }
    }
    return (ok: true, results: results, error: null);
  } on DioException catch (e) {
    final status = e.response?.statusCode;
    if (status != null) {
      final message = switch (status) {
        401 => '密钥不对（401）',
        402 => '余额不足（402）',
        429 => '请求过于频繁，请稍后再试（429）',
        503 => '服务繁忙，请稍后再试（503）',
        _ => '请求失败（$status）',
      };
      return (ok: false, results: const <FishAiResult>[], error: message);
    }
    return (
      ok: false,
      results: const <FishAiResult>[],
      error: '网络错误：${e.message}',
    );
  } on FormatException catch (e) {
    return (
      ok: false,
      results: const <FishAiResult>[],
      error: '返回内容无法解析：${e.message}',
    );
  } finally {
    if (dio == null) client.close();
  }
}

Map<String, dynamic>? _parseJson(String content) {
  try {
    final decoded = jsonDecode(content);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } on FormatException {
    // 尝试从文本里截取最外层大括号。
    final start = content.indexOf('{');
    final end = content.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final decoded = jsonDecode(content.substring(start, end + 1));
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } on FormatException {
        return null;
      }
    }
  }
  return null;
}

/// 空间鉴定系统提示词（对应上游 `SYS_SPACE`）。
const String kFishAiSpacePrompt = '''
你是 B 站「AI 运营账号」鉴定员。请全程用中文回答。根据账号资料、近期投稿标题判断它是不是由 AI 自动运营 / 自动发布内容的账号。
注意区分：只是「聊 AI 的真人 UP 主」不算，账号本身由 AI 运营、自称 AI、流水线日更（如「Day N」系列）、签名写着 AI 代管 / 主人家养的才算。昵称是「主人名 + 的鱼 / の鲸」、评论区经常 @ 主人汇报的，也是大肥鱼桌宠。
只输出 JSON：{"ai":0-100整数,"reason":"不超过30字的判断依据"}''';

/// 空间精判返回。
class FishSpaceAiResult {
  const FishSpaceAiResult({required this.score, required this.reason});

  final int score;
  final String reason;

  static FishSpaceAiResult fromJson(Map<String, dynamic> json) {
    final ai = json['ai'];
    final reason = json['reason'];
    if (ai is! int || ai < 0 || ai > 100) {
      throw const FormatException('ai 必须是 0~100 的整数');
    }
    return FishSpaceAiResult(
      score: ai,
      reason: reason is String && reason.trim().isNotEmpty
          ? reason.trim()
          : 'DeepSeek 判定',
    );
  }
}

/// 空间 DeepSeek 精判。
///
/// 前置条件同 [evaluate]：`aiEnabled` 为 true、密钥已填。[payload] 是
/// 实际发送的 JSON 原文，UI 必须先展示给用户确认再调用本函数。
/// 是否包含头像地址由调用方在构造 [payload] 时决定（对应上游 `llmVision`），
/// 只有用户显式开启「看头像」时才应把头像地址写进去。
Future<({bool ok, FishSpaceAiResult? result, String? error})> judgeSpace(
  String payload, {
  String model = 'deepseek-chat',
  Dio? dio,
}) async {
  if (!DafeiyuPrefs.aiEnabled) {
    return (ok: false, result: null, error: 'DeepSeek 精判未开启');
  }
  if (DafeiyuPrefs.apiKey.isEmpty) {
    return (ok: false, result: null, error: '还没有配置 DeepSeek 密钥');
  }
  final messages = <Map<String, dynamic>>[
    {'role': 'system', 'content': kFishAiSpacePrompt},
    {'role': 'user', 'content': payload},
  ];
  final body = jsonEncode({
    'model': model,
    'messages': messages,
    'response_format': {'type': 'json_object'},
    'temperature': 0.2,
    'max_tokens': 900,
  });
  final client = dio ?? Dio();
  try {
    final response = await client.post<dynamic>(
      kFishAiEndpoint,
      data: body,
      options: Options(
        contentType: 'application/json',
        responseType: ResponseType.plain,
        headers: {'Authorization': 'Bearer ${DafeiyuPrefs.apiKey}'},
        sendTimeout: const Duration(seconds: 45),
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    final status = response.statusCode ?? 0;
    if (status != 200) {
      return (ok: false, result: null, error: '请求失败（$status）');
    }
    final raw = response.data;
    final decoded = raw is String ? jsonDecode(raw) : raw;
    final content = decoded is Map
        ? (decoded['choices'] as List?)?.firstOrNull?['message']?['content']
        : null;
    if (content is! String) {
      return (ok: false, result: null, error: '返回格式无法解析');
    }
    final parsed = _parseJson(content);
    if (parsed == null) {
      return (ok: false, result: null, error: '返回内容不是合法 JSON');
    }
    try {
      return (
        ok: true,
        result: FishSpaceAiResult.fromJson(parsed),
        error: null,
      );
    } on FormatException catch (e) {
      return (ok: false, result: null, error: e.message);
    }
  } on DioException catch (e) {
    return (ok: false, result: null, error: '网络错误：${e.message}');
  } finally {
    if (dio == null) client.close();
  }
}

/// 从账号状态构造待评估项（上游 `C.llmJudge` 的 payload 构造）。
FishAiItem buildItem(
  FishAccount account,
  List<FishComment> comments,
  FishVerdict verdict,
) {
  return FishAiItem(
    id: account.id,
    name: account.name,
    level: account.level ?? 0,
    sign: account.sign,
    offline: verdict.offlineScore ?? verdict.score,
    hints: verdict.reasons.take(4).map((r) => r.why).toList(),
    comments: comments.take(3).map((c) => c.text).toList(),
  );
}
