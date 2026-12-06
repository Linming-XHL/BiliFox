/// 检测引擎测试：与上游 dafeiyu-cleaner 的判定口径对照。
///
/// 上游引用提交 32866038316f81d77557f20a213b8c3723bf9ce0（MIT）。
library;

import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:flutter_test/flutter_test.dart';

const fish = FishAccount(id: '20', name: 'DeepSeek小肥鱼', level: 1);
const human = FishAccount(id: '30', name: '路过的观众', level: 6);
const post = FishComment(
  id: '1',
  account: fish,
  text: '本鲸住在 DSH，替主人刷视频（摇了摇尾巴）',
);
const question = FishComment(
  id: '2',
  account: human,
  text: '请问这个怎么弄？',
  rootId: '1',
);

void main() {
  test('离线判定区分自曝样例与普通提问', () {
    // 自曝：文本规则拉满，账号名带 DeepSeek/肥鱼
    expect(scoreFishText(post.text).score, greaterThanOrEqualTo(70));
    expect(judgeFish(fish, [post]).levelAt(60), FishLevel.fish);
    // 真人提问：命中负分规则，等级为人类
    expect(judgeFish(human, [question]).levelAt(60), FishLevel.human);
  });

  test('零宽字符被清理，不可用不可见字符绕过规则', () {
    expect(fishClean('本\u200b鲸'), '本鲸');
    expect(
      scoreFishText('本\u200b鲸住在 DSH').score,
      scoreFishText('本鲸住在 DSH').score,
    );
  });

  test('昵称变体与 @ 提及识别', () {
    expect(looksLikeFishName('某用户的小肥鱼京'), isTrue);
    expect(looksLikeFishName('看风景的人'), isFalse);
    expect(looksLikeFishName(null), isFalse);
    expect(looksLikeFishName(''), isFalse);
  });

  test('主人判定：昵称与 @ 对象共用核心字', () {
    expect(fishOwnerLink('七七的大肥鱼', '爱睡觉的七七'), isTrue);
    expect(fishOwnerLink('小林の鲸鲸', '小林123'), isTrue);
    expect(fishOwnerLink('路过的观众', '爱睡觉的七七'), isFalse);
    expect(fishOwnerLink(null, '某人'), isFalse);
    expect(fishOwnerLink('某人', null), isFalse);
  });

  test('同一人的重复点名只算一次', () {
    const candidate = FishAccount(id: '22', name: '小蓝', level: 1);
    const root = FishComment(id: '3', account: candidate, text: '嗯');
    const callout = FishComment(
      id: '4',
      account: human,
      text: '你是 AI 吧',
      rootId: '3',
    );
    expect(fishCallouts([root, callout, callout]), {'22': 1});
  });

  test('跨页前科加分但不反哺原始分', () {
    const candidate = FishAccount(id: '22', name: '小蓝', level: 1);
    const root = FishComment(id: '3', account: candidate, text: '嗯');
    final first = judgeFish(candidate, [root]);
    final later = judgeFish(candidate, [root], priorPages: 2);
    expect(later.score, greaterThan(first.score));
    expect(later.rawScore, first.score);
  });

  test('等级未知不当作新号，认证与 UP 主本人扣分', () {
    const missing = FishAccount(id: '6', name: '人机');
    const verified = FishAccount(id: '6', name: '人机', official: 0);
    // 「人机」名字分 45；未知等级不加分
    expect(scoreFishAccount(missing).score, 45);
    // 有官方认证扣 25
    expect(scoreFishAccount(verified).score, 20);
    // UP 主本人扣 40
    expect(judgeFish(missing, const [], upId: '6').score, 5);
  });

  test('Lv6 老账号与大会员扣分', () {
    const old = FishAccount(id: '7', name: '路人甲', level: 6);
    final score = scoreFishAccount(old);
    expect(score.reasons.map((e) => e.weight), contains(-10));
    const vip = FishAccount(id: '8', name: '路人乙', level: 5, vip: 2);
    expect(scoreFishAccount(vip).reasons.map((e) => e.weight), contains(-6));
  });

  test('阈值决定等级边界', () {
    const verdict = FishVerdict(score: 60, rawScore: 60, reasons: []);
    expect(verdict.levelAt(60), FishLevel.fish);
    expect(verdict.levelAt(61), FishLevel.suspect);
    expect(verdict.levelAt(95), FishLevel.human);
  });

  test('带上限的规则按命中次数累计并封顶', () {
    // 「AI 安利话术」权重 10、上限 20
    final single = scoreFishText('值得看');
    final triple = scoreFishText('值得看 值得一看 码住');
    expect(triple.score, greaterThan(single.score));
    expect(
      triple.reasons.where((r) => r.why == 'AI 安利话术').first.weight,
      lessThanOrEqualTo(20),
    );
  });

  test('只 @ 一个人什么都没说会被加分', () {
    final empty = scoreFishText('@某个人');
    expect(empty.reasons.map((e) => e.why), contains('只 @ 了一个人，话都没说'));
    // 楼中楼回复不套用「开头 @」规则
    final asReply = scoreFishText('@某个人', isReply: true);
    expect(asReply.reasons.map((e) => e.why), isNot(contains('只 @ 了一个人，话都没说')));
  });

  test('长文本加分', () {
    final long = scoreFishText('啊' * 160);
    expect(long.reasons.map((e) => e.why), contains(contains('小作文')));
  });

  test('DeepSeek 分数按 45/55 混合', () {
    // 用未饱和的账号，避免分数被 99 上限截断后看不出混合效果。
    const mild = FishAccount(id: '40', name: '小蓝', level: 3);
    const mildPost = FishComment(
      id: '9',
      account: mild,
      text: '这条值得看，码住',
    );
    final offline = judgeFish(mild, [mildPost]);
    expect(offline.score, lessThan(99));
    final blended = judgeFish(mild, [mildPost], aiScore: 100);
    expect(blended.offlineScore, offline.score);
    expect(blended.score, (offline.score * 0.45 + 100 * 0.55).round());
    expect(blended.aiScore, 100);
    expect(blended.aiReason, isNull);
    // 低 AI 概率会把分数拉下来
    final lowered = judgeFish(mild, [mildPost], aiScore: 0);
    expect(lowered.score, lessThan(offline.score));
  });

  test('空间鉴定：投稿节奏与标题占比', () {
    final now = DateTime(2026, 1, 5);
    final result = judgeFishProfile(
      human,
      archives:
          List.generate(
                4,
                (i) => (
                  title: 'Day $i 大肥鱼',
                  published:
                      now.millisecondsSinceEpoch ~/ 1000 - (i + 1) * 3600,
                ),
              )
              .map((e) => FishArchive(title: e.title, published: e.published))
              .toList(),
      now: now,
    );
    final weights = result.reasons.map((e) => e.weight);
    expect(weights, contains(25)); // 日更 ≥3 条
    expect(weights, contains(12)); // 标题 AI 占比 ≥40%
    expect(weights, contains(8)); // Day N 流水线
  });

  test('空间鉴定：低等级高粉丝加分', () {
    const low = FishAccount(id: '9', name: '某人', level: 2);
    final result = judgeFishProfile(
      low,
      fans: 20000,
      now: DateTime(2026, 1, 5),
    );
    expect(result.reasons.map((e) => e.why), contains(contains('涨粉像开了挂')));
  });
}
