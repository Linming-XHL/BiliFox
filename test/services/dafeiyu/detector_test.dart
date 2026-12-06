import 'package:bilifox/services/dafeiyu/deepseek.dart';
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
  test('离线判定保留上游阈值，区分样例自曝与普通提问', () {
    expect(scoreFishText(post).score, 75);
    expect(judgeFish(fish, [post]).levelAt(60), FishLevel.likely);
    expect(judgeFish(human, [question]).levelAt(60), FishLevel.ordinary);
  });

  test('零宽字符规范化，昵称变体和 @ 提及', () {
    expect(looksLikeFishName('某用户的小肥鱼京'), isTrue);
    expect(looksLikeFishName('看风景的人'), isFalse);
    expect(fishMentions('@小蓝\u200b，看看 @路人'), ['小蓝', '路人']);
  });

  test('同一用户的点名不重复叠加，跨页加分不反哺原始分', () {
    const candidate = FishAccount(id: '22', name: '小蓝', level: 1);
    const root = FishComment(id: '3', account: candidate, text: '嗯');
    const callout = FishComment(
      id: '4',
      account: human,
      text: '你是 AI 吧',
      rootId: '3',
    );
    expect(fishCallouts([root, callout, callout]), {'22': 1});
    final first = judgeFish(candidate, [root]);
    final later = judgeFish(candidate, [root], priorPages: 2);
    expect(later.score, greaterThan(first.score));
    expect(later.rawScore, first.score);
  });

  test('缺失等级不当作低等级，认证和本人信号扣分', () {
    const missing = FishAccount(id: '6', name: '人机');
    const verified = FishAccount(id: '6', name: '人机', official: 0);
    expect(scoreFishAccount(missing).score, 45);
    expect(scoreFishAccount(verified).score, 20);
    expect(judgeFish(missing, const [], upId: '6').score, 5);
  });

  test('头像取样和空间近期投稿规则', () {
    expect(fishBlueRatio([51, 120, 220, 255, 220, 120, 51, 255]), .5);
    final now = DateTime(2026, 1, 5);
    final result = judgeFishProfile(
      human,
      List.generate(
        4,
        (i) => (
          title: 'Day $i 大肥鱼',
          published: now.subtract(Duration(hours: i + 1)),
        ),
      ),
      now: now,
    );
    expect(result.reasons.map((e) => e.weight), containsAll([25, 12, 8]));
  });

  test('DeepSeek JSON 严格检查分值和理由', () {
    expect(FishAiResult.fromJson({'score': 75, 'reason': '命中若干特征'}).score, 75);
    expect(
      () => FishAiResult.fromJson({'score': 101, 'reason': 'x'}),
      throwsFormatException,
    );
    expect(
      () => FishAiResult.fromJson({'score': '60', 'reason': 'x'}),
      throwsFormatException,
    );
    expect(
      () => FishAiResult.fromJson({'score': 0, 'reason': ' '}),
      throwsFormatException,
    );
  });
}
