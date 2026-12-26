/// 评论适配测试：大会员字段映射（修复已过期会员被误判为开着大会员）。
library;

import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart'
    show
        ReplyInfo,
        Member,
        MemberV2,
        MemberV2_Basic,
        MemberV2_Vip,
        MemberV2_Official;
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:fixnum/fixnum.dart';
import 'package:bilifox/services/dafeiyu/reply_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('新版 MemberV2 优先，会员过期不误判，认证字段缺失时不猜测', () {
    final reply = ReplyInfo(
      id: Int64(1),
      mid: Int64(2),
      member: Member(name: '旧昵称', vipType: Int64(2), vipStatus: Int64(1)),
      memberV2: MemberV2(
        basic: MemberV2_Basic(
          name: '新昵称',
          level: Int64(5),
          face: 'https://example.com/avatar',
        ),
        vip: MemberV2_Vip(type: Int64(2), status: Int64(0)),
      ),
    );
    final account = fishReplyFromGrpc(reply)!.account;
    expect(account.name, '新昵称');
    expect(account.level, 5);
    expect(account.vip, 0);
    expect(account.avatar, 'https://example.com/avatar');
    expect(account.official, isNull);
    reply.memberV2.official = MemberV2_Official(verifyType: Int64(0));
    expect(fishReplyFromGrpc(reply)!.account.official, 0);
  });

  test('旧接口 Member 仍可用于评论检测', () {
    final account = fishReplyFromGrpc(
      ReplyInfo(
        id: Int64(1),
        mid: Int64(2),
        member: Member(
          name: '旧昵称',
          level: Int64(4),
          vipType: Int64(2),
          vipStatus: Int64(1),
        ),
      ),
    )!.account;
    expect(account.name, '旧昵称');
    expect(account.level, 4);
    expect(account.vip, 2);
  });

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
