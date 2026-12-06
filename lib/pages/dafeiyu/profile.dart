import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bilifox/http/member.dart';
import 'package:bilifox/models_new/space/space/card.dart';
import 'package:bilifox/pages/dafeiyu/report.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:flutter/material.dart';

class DafeiyuProfileAction extends StatefulWidget {
  const DafeiyuProfileAction({
    super.key,
    required this.mid,
    required this.card,
    required this.isOwner,
  });

  final int mid;
  final SpaceCard card;
  final bool isOwner;

  @override
  State<DafeiyuProfileAction> createState() => _DafeiyuProfileActionState();
}

class _DafeiyuProfileActionState extends State<DafeiyuProfileAction> {
  bool _busy = false;

  Future<void> _inspect() async {
    setState(() => _busy = true);
    final card = widget.card;
    final mid = widget.mid;
    try {
      final (blue, videos) = await (
        _avatarBlue(card.face),
        _recentPosts(mid),
      ).wait;
      if (!mounted || !DafeiyuPrefs.enabled) return;
      final account = FishAccount(
        id: mid.toString(),
        name: card.name ?? '',
        sign: card.sign ?? '',
        level: card.levelInfo?.currentLevel,
        official: card.officialVerify?.type,
        vip: (card.vip?.status ?? 0) > 0,
        avatarBlue: blue,
      );
      await showFishReport(
        context,
        account: account,
        result: judgeFishProfile(
          account,
          videos ?? const [],
          fans: card.fans ?? 0,
          now: DateTime.now(),
        ),
        detail: [
          if (blue == null) '未能取样头像',
          if (videos == null) '未能读取公开投稿' else '已检查 ${videos.length} 条公开投稿',
        ].join(' · '),
        text: [
          account.sign,
          ...?videos?.take(5).map((e) => e.title),
        ].where((text) => text.isNotEmpty).join('\n'),
        protected: widget.isOwner,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: DafeiyuPrefs.revision,
    builder: (context, _) => !DafeiyuPrefs.enabled || widget.mid <= 0
        ? const SizedBox.shrink()
        : IconButton(
            tooltip: _busy ? '正在生成空间鉴定报告' : '大肥鱼空间鉴定报告',
            onPressed: _busy ? null : _inspect,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.fact_check_outlined),
          ),
  );
}

typedef _VideoSample = ({String title, DateTime published});

Future<List<_VideoSample>?> _recentPosts(int mid) async {
  try {
    final response = await MemberHttp.searchArchive(
      mid: mid,
      pn: 1,
      ps: 30,
    ).timeout(const Duration(seconds: 8));
    final items = response.dataOrNull?.list?.vlist;
    if (items == null) return null;
    return [
      for (final v in items)
        if (v.pubdate case final int time when time > 0)
          (
            title: v.title,
            published: DateTime.fromMillisecondsSinceEpoch(time * 1000),
          ),
    ];
  } catch (_) {
    return null;
  }
}

Future<double?> _avatarBlue(String? avatar) async {
  if (avatar == null || avatar.isEmpty) return null;
  final uri = Uri.tryParse(avatar.startsWith('//') ? 'https:$avatar' : avatar);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      !uri.host.endsWith('.hdslb.com') ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final imageUri = Uri.https(
    uri.host,
    '${uri.path.split('@').first}@48w_48h.png',
  );
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    return await _readAvatar(
      client,
      imageUri,
    ).timeout(const Duration(seconds: 6));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<double?> _readAvatar(HttpClient client, Uri uri) async {
  final req = await client.getUrl(uri);
  req.followRedirects = false;
  final res = await req.close();
  if (res.statusCode != HttpStatus.ok) return null;
  final bytes = BytesBuilder(copy: false);
  await for (final data in res) {
    if (bytes.length + data.length > 262144) return null;
    bytes.add(data);
  }
  final codec = await ui.instantiateImageCodec(
    bytes.takeBytes(),
    targetWidth: 32,
    targetHeight: 32,
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final rgba = await image.toByteData();
      return rgba == null
          ? null
          : fishBlueRatio(
              rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
            );
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
