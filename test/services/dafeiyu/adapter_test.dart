/// 评论适配测试：大会员字段映射（修复已过期会员被误判为开着大会员）。
library;

import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/reply_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('vipStatus=0 时，即使 vipType>0 也不算开着大会员', () {
    // 这是「没有大会员仍提示开了大会员」的根因：只看 vipType。
    expect(fishVipValue(2, 0), 0);
    expect(fishVipValue(1, 0), 0);
  });

  test('vipStatus>0 时按 vipType 保留大会员值', () {
    expect(fishVipValue(2, 1), 2);
    expect(fishVipValue(1, 1), 1);
  });

  test('未开通（vipType=0）始终为 0', () {
    expect(fishVipValue(0, 0), 0);
    expect(fishVipValue(0, 1), 0);
  });

  test('账号分：未开大会员不出现大会员理由，开通才减 6 分', () {
    const base = FishAccount(id: '1', name: '路人', level: 5);
    final noVip = scoreFishAccount(base);
    expect(noVip.reasons.any((r) => r.tag == 'vip'), isFalse);

    const withVip = FishAccount(id: '1', name: '路人', level: 5, vip: 2);
    final scored = scoreFishAccount(withVip);
    expect(scored.reasons.any((r) => r.tag == 'vip'), isTrue);
    expect(scored.score, noVip.score - 6);
  });
}
