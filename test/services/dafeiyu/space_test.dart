/// 空间鉴定测试：签名分、头像分、投稿节奏规则（上游 space.js）。
library;

import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 6);

  test('空间鉴定可用签名分（评论区拿不到的签名在此生效）', () {
    const acc = FishAccount(
      id: '7',
      name: '小林的鲸鲸',
      sign: '本鲸跑在 DSH 里，主人是小林',
      level: 2,
    );
    final verdict = judgeFishProfile(acc, now: now);
    expect(
      verdict.reasons.any((r) => r.tag == 'sign'),
      isTrue,
      reason: '应命中签名规则',
    );
  });

  test('头像蓝色占比在空间鉴定中加分', () {
    const acc = FishAccount(id: '8', name: '路人', level: 5);
    final plain = judgeFishProfile(acc, now: now).score;
    final blue = judgeFishProfile(
      const FishAccount(id: '8', name: '路人', level: 5, avatarBlue: 0.45),
      now: now,
    ).score;
    expect(blue, plain + 22);
  });

  test('近两周高频日更加分', () {
    const acc = FishAccount(id: '9', name: 'UP主', level: 5);
    final archives = [
      for (var d = 0; d < 8; d++)
        FishArchive(
          title: '日常 $d',
          published: now.millisecondsSinceEpoch ~/ 1000 - d * 86400,
        ),
    ];
    final verdict = judgeFishProfile(acc, archives: archives, now: now);
    expect(
      verdict.reasons.any(
        (r) =>
            r.tag == 'space' && (r.why.contains('日更') || r.why.contains('天天更')),
      ),
      isTrue,
    );
  });

  test('Day N 流水线标题加分', () {
    const acc = FishAccount(id: '10', name: 'UP主', level: 5);
    final archives = [
      for (var i = 1; i <= 4; i++)
        FishArchive(
          title: 'Day $i 学会插件系统',
          published: now.millisecondsSinceEpoch ~/ 1000 - i * 86400 * 30,
        ),
    ];
    final verdict = judgeFishProfile(acc, archives: archives, now: now);
    expect(
      verdict.reasons.any((r) => r.why.contains('Day N')),
      isTrue,
    );
  });

  test('低等级高粉丝加分', () {
    const acc = FishAccount(id: '11', name: '新人', level: 2);
    final verdict = judgeFishProfile(acc, fans: 50000, now: now);
    expect(
      verdict.reasons.any((r) => r.why.contains('涨粉像开了挂')),
      isTrue,
    );
  });
}
