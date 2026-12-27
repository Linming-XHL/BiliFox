import 'dart:async';

import 'package:bilifox/http/toy.dart';
import 'package:bilifox/models_new/toy/toy_detail.dart';
import 'package:bilifox/pages/video/introduction/ugc/widgets/action_item.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:bilifox/utils/login_utils.dart';
import 'package:bilifox/utils/num_utils.dart';
import 'package:bilifox/utils/share_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Native controls for a verified Toy. Reuses video action items and the
/// app's full comment page rather than placing a second HTML comment system
/// or shipping a separate plugin.
class ToyInteractionBar extends StatefulWidget {
  const ToyInteractionBar({
    super.key,
    required this.uri,
    this.onReadyChanged,
    this.onOverlayChanged,
  });

  final Uri uri;

  /// True only after the server has confirmed this exact page and returned the
  /// data needed for all controls. Hide only redundant web controls on true.
  final ValueChanged<bool>? onReadyChanged;

  /// Hide a platform view behind an opaque native route if its compositor
  /// requires it (Linux). The caller must keep this bar mounted.
  final ValueChanged<bool>? onOverlayChanged;

  @override
  State<ToyInteractionBar> createState() => _ToyInteractionBarState();
}

class _ToyInteractionBarState extends State<ToyInteractionBar> {
  ToyDetail? _detail;
  Account? _account;
  CancelToken? _cancel;
  StreamSubscription<bool>? _authSubscription;
  bool _busy = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _authSubscription = LoginUtils.webAuthChanges.listen((_) {
      if (mounted) _load(reset: true);
    });
    _load(reset: true);
  }

  @override
  void didUpdateWidget(covariant ToyInteractionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ToyWebIdentity.pageKey(widget.uri) !=
        ToyWebIdentity.pageKey(oldWidget.uri)) {
      _load(reset: true);
    }
  }

  void _notifyReady() {
    final generation = _generation;
    // Parent widgets can change their layout/JS in this callback, so never
    // invoke it during their build/didUpdateWidget phase.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        widget.onReadyChanged?.call(_detail != null);
      }
    });
  }

  Future<void> _load({required bool reset}) async {
    final generation = ++_generation;
    _cancel?.cancel();
    final token = _cancel = CancelToken();
    final identity = ToyWebIdentity.fromUri(widget.uri);
    final account = Accounts.main;
    final old = !reset && identical(_account, account) ? _detail : null;
    _account = account;
    setState(() {
      _busy = true;
      if (reset || old == null) _detail = null;
    });
    _notifyReady();
    final detail = identity == null
        ? null
        : old == null
        ? await ToyHttp.detail(identity, account, cancelToken: token)
        : await ToyHttp.detailById(
            identity,
            old.id,
            account,
            cancelToken: token,
          );
    if (!mounted || generation != _generation) return;
    if (!identical(account, Accounts.main)) {
      unawaited(_load(reset: true));
      return;
    }
    setState(() {
      _detail = detail;
      _busy = false;
    });
    _notifyReady();
  }

  Future<void> _toggle({required bool favorite}) async {
    final detail = _detail;
    final account = _account;
    if (_busy || detail == null || account == null) return;
    if (!identical(account, Accounts.main)) {
      unawaited(_load(reset: true));
      return;
    }
    if (!account.isLogin) {
      SmartDialog.showToast('请先登录 B 站账号');
      return;
    }
    final generation = _generation;
    setState(() => _busy = true);
    final success = favorite
        ? await ToyHttp.setFavorite(
            detail,
            account,
            favorited: !detail.favorited,
          )
        : await ToyHttp.setLike(detail, account, liked: !detail.liked);
    if (!mounted || generation != _generation) return;
    if (!success) SmartDialog.showToast('互动操作未确认，请刷新后重试');
    // Always reload actual server data, even for a timed-out write. Never
    // invent counts or automatically retry an ambiguous mutation.
    await _load(reset: false);
  }

  Future<void> _openComments() async {
    final detail = _detail;
    if (_busy || detail == null) return;
    if (!identical(_account, Accounts.main)) {
      unawaited(_load(reset: true));
      return;
    }
    final generation = _generation;
    setState(() => _busy = true);
    widget.onOverlayChanged?.call(true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || generation != _generation) return;
      // Same route as MainReplyPage.toMainReplyPage, but await the pop so
      // changes to the comment count and platform visibility can be refreshed.
      await Get.toNamed(
        '/mainReply',
        arguments: {'oid': detail.replyOid, 'replyType': ToyDetail.replyType},
      );
    } finally {
      if (mounted) {
        widget.onOverlayChanged?.call(false);
        if (generation == _generation) unawaited(_load(reset: false));
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _cancel?.cancel();
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    if (detail == null) return const SizedBox.shrink();
    return Material(
      color: ColorScheme.of(context).surface,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 52,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ActionItem(
                icon: const Icon(FontAwesomeIcons.thumbsUp),
                selectIcon: const Icon(FontAwesomeIcons.solidThumbsUp),
                selectStatus: detail.liked,
                semanticsLabel: detail.liked ? '取消点赞' : '点赞',
                onTap: _busy ? null : () => _toggle(favorite: false),
                text: NumUtils.numFormat(detail.likes),
              ),
              ActionItem(
                icon: const Icon(FontAwesomeIcons.comment),
                onTap: _busy ? null : _openComments,
                semanticsLabel: '评论',
                text: NumUtils.numFormat(detail.comments),
              ),
              ActionItem(
                icon: const Icon(FontAwesomeIcons.star),
                selectIcon: const Icon(FontAwesomeIcons.solidStar),
                selectStatus: detail.favorited,
                semanticsLabel: detail.favorited ? '取消收藏' : '收藏',
                onTap: _busy ? null : () => _toggle(favorite: true),
                text: NumUtils.numFormat(detail.favorites),
              ),
              ActionItem(
                icon: const Icon(FontAwesomeIcons.shareFromSquare),
                onTap: () =>
                    ShareUtils.shareText('${detail.title}\n${detail.page}'),
                semanticsLabel: '分享',
                text: '分享',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
