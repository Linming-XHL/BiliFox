/// 大肥鱼消除计划 · gRPC 评论适配。
///
/// 把 BiliFox 现有的 gRPC `ReplyInfo` 转成检测引擎需要的 [FishReply]。
/// 纯转换，不发任何网络请求。
///
/// 字段对应上游 dafeiyu-cleaner（MIT，提交 3286603…）在
/// `src/main-world.js` 里从评论组件读取的字段：
/// - `mid` / `uname` / `level` / `verify` / `vip` / `avatar` ← `memberV2`（旧接口回退到 `member`）
/// - `text` ← `content.message`
/// - `ats` ← `content.atNameToMid`
/// - `rpid` / `root` / `parent` ← `ReplyInfo` 自身
///
/// gRPC 的 `Member` 有头像地址（`face`），头像蓝色分由调用方在开启
/// 头像检测后异步拉取并回填（见 `avatar.dart`）；没有签名（`sign`）字段，
/// 所以评论区判定拿不到签名分，签名分只在空间鉴定里可用。
library;

import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/session.dart';

/// 由 B 站的 vipType / vipStatus 得出「当前有效大会员」值。
///
/// gRPC 同时给出会员类型（vipType）与是否当前有效（vipStatus）。只看
/// vipType 会把已过期的会员也算成开着大会员；这里要求 vipStatus > 0
/// 才认为有效，与上游 `acc.vip`（当前有效）语义一致。
int fishVipValue(int vipType, int vipStatus) => vipStatus > 0 ? vipType : 0;

/// 单条评论转换。
///
/// [rootId] 为空表示顶层评论；楼中楼回复需要传入所属根评论 id。
FishReply? fishReplyFromGrpc(ReplyInfo item, {String? rootId}) {
  final id = item.id.toString();
  final mid = item.mid.toString();
  if (id.isEmpty || id == '0' || mid.isEmpty || mid == '0') return null;

  final member = item.member;
  final v2 = item.memberV2;
  final basic = v2.basic;
  final vip = v2.vip;
  final official = v2.official;
  final name = basic.name.isNotEmpty
      ? basic.name
      : member.name.isNotEmpty
      ? member.name
      : mid;
  final avatar = basic.face.isNotEmpty ? basic.face : member.face;
  final account = FishAccount(
    id: mid,
    name: name,
    level: basic.hasLevel()
        ? basic.level.toInt()
        : member.hasLevel()
        ? member.level.toInt()
        : null,
    official: official.hasVerifyType()
        ? official.verifyType.toInt()
        : member.hasOfficialVerifyType()
        ? member.officialVerifyType.toInt()
        : null,
    vip: v2.hasVip()
        ? fishVipValue(vip.type.toInt(), vip.status.toInt())
        : fishVipValue(member.vipType.toInt(), member.vipStatus.toInt()),
    avatar: avatar.isEmpty ? null : avatar,
  );

  final text = item.content.message;
  final mentions = <String>[
    for (final entry in item.content.atNameToMid.entries) entry.key,
  ];

  return FishReply(
    id: id,
    account: account,
    text: text,
    rootId: rootId ?? (item.root.toInt() == 0 ? null : item.root.toString()),
    parentId: item.parent.toInt() == 0 ? null : item.parent.toString(),
    mentions: mentions,
  );
}

/// 把一页顶层评论（含各自楼中楼）摊平成 [FishReply] 列表。
///
/// 楼中楼回复的 [FishReply.rootId] 指向所属根评论，供点名统计使用。
List<FishReply> fishRepliesFromGrpc(Iterable<ReplyInfo> items) {
  final out = <FishReply>[];
  for (final item in items) {
    final root = fishReplyFromGrpc(item);
    if (root == null) continue;
    out.add(root);
    final rootId = root.id;
    for (final child in item.replies) {
      final reply = fishReplyFromGrpc(child, rootId: rootId);
      if (reply != null) out.add(reply);
    }
  }
  return out;
}
