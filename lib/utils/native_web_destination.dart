import 'package:bilifox/common/widgets/image/network_img_layer.dart';
import 'package:bilifox/http/dynamics.dart';
import 'package:bilifox/http/live.dart';
import 'package:bilifox/http/member.dart';
import 'package:bilifox/http/search.dart';
import 'package:bilifox/http/video.dart';
import 'package:bilifox/utils/app_scheme.dart';
import 'package:bilifox/utils/bili_web_route.dart';
import 'package:bilifox/utils/id_utils.dart';
import 'package:bilifox/utils/native_web_route.dart';
import 'package:bilifox/utils/url_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Read-only native metadata preview of a validated Bilibili destination.
final class NativeWebPreview {
  const NativeWebPreview({required this.title, this.subtitle, this.cover});

  final String title;
  final String? subtitle;
  final String? cover;
}

/// Resolve the destination once, preview it, and navigate only when confirmed.
/// No original page credentials or arbitrary URL are passed to native APIs.
final class NativeWebDestination {
  const NativeWebDestination._(this.route);

  final NativeWebRoute route;

  /// Resolve short links anonymously and with a bounded timeout. No request
  /// is made to an external redirect destination; unsupported links stay web.
  static Future<NativeWebDestination?> resolve(Uri source) async {
    try {
      var uri =
          BiliWebRoute.webUriFromAppLink(source, allowOfficialHostPath: true) ??
          source;
      if (BiliWebRoute.isShortLink(uri)) {
        final visited = <Uri>{uri};
        for (var hop = 0; hop < 4 && BiliWebRoute.isShortLink(uri); hop++) {
          final location = await UrlUtils.parseRedirectUrl(uri.toString())
              .timeout(const Duration(seconds: 2), onTimeout: () => null);
          final target = BiliWebRoute.redirectedWebUri(uri, location);
          if (target == null || !visited.add(target)) return null;
          uri = target;
        }
      }
      final route = NativeWebRoute.parse(uri);
      return route == null ? null : NativeWebDestination._(route);
    } catch (_) {
      return null;
    }
  }

  NativeWebPreview get fallback => NativeWebPreview(title: route.fallbackTitle);

  static String? _trustedCover(String? source) {
    if (source == null || source.isEmpty) return null;
    final uri = Uri.tryParse(
      source.startsWith('//') ? 'https:$source' : source,
    );
    if (!BiliWebRoute.isHttpWebUri(uri)) return null;
    final host = uri!.host;
    if (host != 'hdslb.com' &&
        !host.endsWith('.hdslb.com') &&
        !BiliWebRoute.isBiliHost(host)) {
      return null;
    }
    if (uri.port != (uri.scheme == 'https' ? 443 : 80)) return null;
    return uri.replace(scheme: 'https', port: 443).toString();
  }

  NativeWebPreview _metadata(
    String? title, {
    String? subtitle,
    String? cover,
  }) => NativeWebPreview(
    title: title?.trim().isNotEmpty == true ? title! : route.fallbackTitle,
    subtitle: subtitle,
    cover: _trustedCover(cover),
  );

  /// Metadata failure or a slow network does not prevent an informed choice:
  /// the canonical type and resource identifier remain visible.
  Future<NativeWebPreview> preview() async {
    try {
      return await _fetchPreview().timeout(
        const Duration(seconds: 5),
        onTimeout: () => fallback,
      );
    } catch (_) {
      return fallback;
    }
  }

  Future<NativeWebPreview> _fetchPreview() async {
    final id = route.id;
    switch (route.kind) {
      case .video:
        final bvid = id.startsWith('av')
            ? IdUtils.av2bv(int.parse(id.substring(2)))
            : id;
        final data = (await VideoHttp.videoIntro(bvid: bvid)).dataOrNull;
        return _metadata(
          data?.title,
          subtitle: data?.owner?.name,
          cover: data?.pic,
        );
      case .member || .follow || .fans || .followed:
        final data = (await MemberHttp.memberInfo(mid: int.parse(id)))
            .dataOrNull;
        return _metadata(
          route.kind == .member || data?.name == null
              ? data?.name
              : '${data!.name}的${route.kind.label}',
          subtitle: data?.sign,
          cover: data?.face,
        );
      case .live:
        final data = (await LiveHttp.liveRoomInfoH5(roomId: id)).dataOrNull;
        return _metadata(
          data?.roomInfo?.title,
          subtitle: data?.anchorInfo?.baseInfo?.uname,
          cover: data?.roomInfo?.cover,
        );
      case .bangumi || .course:
        final seasonId = id.startsWith('ss') ? id.substring(2) : null;
        final epId = id.startsWith('ep') ? int.parse(id.substring(2)) : null;
        final result = route.kind == .bangumi
            ? await SearchHttp.pgcInfo(seasonId: seasonId, epId: epId)
            : await SearchHttp.pugvInfo(seasonId: seasonId, epId: epId);
        final data = result.dataOrNull;
        final episode = epId == null ? null : data?.findEpisode(epId).$1;
        return _metadata(
          data?.title ?? data?.seasonTitle,
          subtitle: episode?.title,
          cover: episode?.cover ?? data?.cover,
        );
      case .dynamic:
        final isRid = route.uri.queryParameters['type'] == '2';
        final data = (await DynamicsHttp.dynamicDetail(
          id: isRid ? null : id,
          rid: isRid ? id : null,
          type: isRid ? 2 : null,
        )).dataOrNull;
        final module = data?.modules.moduleDynamic;
        return _metadata(
          module?.major?.opus?.title ??
              module?.major?.archive?.title ??
              module?.major?.opus?.summary?.text ??
              module?.desc?.text,
          subtitle: data?.modules.moduleAuthor?.name,
          cover:
              module?.major?.archive?.cover ??
              module?.major?.opus?.pics?.firstOrNull?.url,
        );
      case .article:
        final data = (await DynamicsHttp.articleInfo(cvId: id)).dataOrNull;
        return _metadata(
          data?.title,
          cover: data?.originImageUrls?.firstOrNull,
        );
      default:
        return fallback;
    }
  }

  /// Use the existing native route dispatcher; only a *canonical* target is
  /// routed. Caller must have completed confirmation before invoking this.
  Future<void> open({bool off = false}) async {
    try {
      if (!await BiliFoxScheme.routePush(
        route.uri,
        selfHandle: true,
        off: off,
      )) {
        SmartDialog.showToast('无法打开此页面');
      }
    } catch (_) {
      SmartDialog.showToast('无法打开此页面');
    }
  }

  Future<void> confirmAndOpen(BuildContext context, {bool off = false}) async {
    if (!context.mounted) return;
    final previewFuture = preview();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('即将在 BiliFox 中打开'),
        scrollable: true,
        content: NativeWebPreviewCard(destination: this, future: previewFuture),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('打开'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) await open(off: off);
  }
}

/// Shared by the dialog and platforms that need an in-body confirmation UI.
class NativeWebPreviewCard extends StatelessWidget {
  const NativeWebPreviewCard({
    super.key,
    required this.destination,
    required this.future,
    this.confirmationText = '是否打开原生页面？取消后继续停留在当前网页。',
  });

  final NativeWebDestination destination;
  final Future<NativeWebPreview> future;
  final String confirmationText;

  @override
  Widget build(BuildContext context) => FutureBuilder<NativeWebPreview>(
    future: future,
    builder: (context, snapshot) {
      final preview = snapshot.data ?? destination.fallback;
      final theme = Theme.of(context);
      return SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: preview.cover != null
                  ? NetworkImgLayer(
                      src: preview.cover,
                      width: destination.route.kind == .member ? 48 : 80,
                      height: 48,
                      type: destination.route.kind == .member ? .avatar : .def,
                    )
                  : const Icon(Icons.open_in_new_rounded),
              title: Text(
                preview.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                preview.subtitle?.isNotEmpty == true
                    ? preview.subtitle!
                    : destination.route.kind.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(
              destination.route.fallbackTitle,
              style: theme.textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Text(confirmationText),
          ],
        ),
      );
    },
  );
}
