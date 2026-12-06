import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';

FishComment fishCommentFromReply(ReplyInfo reply) {
  final member = reply.member;
  return FishComment(
    id: reply.id.toString(),
    rootId: reply.root.isZero ? null : reply.root.toString(),
    account: FishAccount(
      id: reply.mid.toString(),
      name: member.name,
      level: member.hasLevel() ? member.level.toInt() : null,
      official: member.hasOfficialVerifyType()
          ? member.officialVerifyType.toInt()
          : null,
      vip: member.vipStatus > 0,
    ),
    text: reply.content.message,
  );
}

class DafeiyuReplyIndex {
  DafeiyuReplyIndex(
    Iterable<ReplyInfo> roots, {
    required this.page,
    required this.selfId,
    this.upId,
  }) : threshold = DafeiyuPrefs.threshold,
       mode = DafeiyuPrefs.mode,
       _lists = DafeiyuPrefs.lists {
    final history = DafeiyuPrefs.history;
    final comments = <FishComment>[];
    final seen = <String>{};
    for (final root in roots) {
      for (final reply in [root, ...root.replies]) {
        if (reply.id.isZero ||
            reply.mid.isZero ||
            !seen.add(reply.id.toString())) {
          continue;
        }
        final c = fishCommentFromReply(reply);
        comments.add(c);
        _accounts[c.account.id] = c.account;
        _byAccount.putIfAbsent(c.account.id, () => []).add(c);
        if (c.account.name.isNotEmpty) {
          _idsByName.putIfAbsent(c.account.name, () => {}).add(c.account.id);
        }
      }
    }
    final callouts = fishCallouts(comments);
    for (final MapEntry(key: id, value: items) in _byAccount.entries) {
      _results[id] = judgeFish(
        _accounts[id]!,
        items,
        upId: upId,
        callouts: callouts[id] ?? 0,
        priorPages: history[id]?.where((p) => p != page).length ?? 0,
      );
    }
    if (DafeiyuPrefs.hideMentions) {
      final known = _lists['hidden']!.entries
          .where((e) => e.value.isNotEmpty && !isProtected(e.key))
          .map((e) => e.value)
          .toSet();
      final allowedNames = _lists['allowed']!.values.toSet();
      for (final c in comments) {
        if (isProtected(c.account.id)) continue;
        if (fishMentions(c.text).any((name) {
          if (allowedNames.contains(name)) return false;
          final ids = _idsByName[name];
          if (ids != null) {
            return ids.length == 1 && isLikely(ids.single);
          }
          return known.contains(name) || looksLikeFishName(name);
        })) {
          _mentions.add(c.id);
        }
      }
    }
    hiddenCount = comments.where(isFolded).length;
  }

  final String page;
  final String selfId;
  final String? upId;
  final int threshold;
  final FishMode mode;
  final Map<String, Map<String, String>> _lists;
  final _results = <String, FishResult>{};
  final _accounts = <String, FishAccount>{};
  final _byAccount = <String, List<FishComment>>{};
  final _idsByName = <String, Set<String>>{};
  final _mentions = <String>{};
  late final int hiddenCount;

  bool isProtected(String id) =>
      id == '0' || id == selfId || _lists['allowed']!.containsKey(id);
  bool isManuallyHidden(String id) =>
      !isProtected(id) && _lists['hidden']!.containsKey(id);
  FishResult? result(String id) => isProtected(id) ? null : _results[id];
  bool isLikely(String id) =>
      isManuallyHidden(id) ||
      result(id)?.levelAt(threshold) == FishLevel.likely;
  bool isMention(FishComment comment) => _mentions.contains(comment.id);
  bool isFolded(FishComment comment) =>
      isManuallyHidden(comment.account.id) ||
      isMention(comment) ||
      (mode != FishMode.mark && isLikely(comment.account.id));

  Map<String, String> get clearable => {
    for (final account in _accounts.values)
      if (!isManuallyHidden(account.id) &&
          account.id != upId &&
          isLikely(account.id))
        account.id: account.name,
  };

  Iterable<String> get recordable => _results.entries
      .where(
        (e) =>
            !isProtected(e.key) &&
            e.key != upId &&
            (e.value.rawScore ?? 0) >= threshold,
      )
      .map((e) => e.key);
}
