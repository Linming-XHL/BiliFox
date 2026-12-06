import 'package:bilifox/http/video.dart';
import 'package:bilifox/models/video/play/url.dart';

/// Resolves a single-file stream using BiliFox's existing TV playurl API.
///
/// The phone only fetches the play URL and sends it to the DLNA renderer. It
/// does not download, mux, transcode, cache, or re-serve any video bytes.
class DlnaTvPlayUrl {
  static Future<DlnaTvMediaUrl> resolve({
    required int aid,
    required int cid,
    required int quality,
    int? epId,
    required bool isPgc,
  }) async {
    if (isPgc && epId == null) {
      throw const DlnaTvPlayUrlException('番剧缺少剧集 ID，无法获取电视端播放地址');
    }

    // Reuse VideoHttp.tvPlayUrl so TV requests follow the app's existing
    // AccountType.video credential and AppSign configuration.
    final result = await VideoHttp.tvPlayUrl(
      cid: cid,
      objectId: isPgc ? epId! : aid,
      playurlType: isPgc ? 2 : 1,
      qn: quality,
    );
    final model = result.dataOrNull;
    if (model == null) {
      final message = result.toString().trim();
      throw DlnaTvPlayUrlException(
        message.isEmpty ? '获取电视端播放地址失败' : message,
      );
    }

    final segments = model.durl;
    if (segments == null || segments.isEmpty) {
      throw const DlnaTvPlayUrlException(
        '电视端没有返回可直连的单文件播放地址',
      );
    }
    if (segments.length != 1) {
      throw const DlnaTvPlayUrlException(
        '该视频被电视端拆分为多个片段，暂不支持无转码直连播放',
      );
    }

    Uri? uri;
    for (final candidate in segments.single.playUrls) {
      final parsed = Uri.tryParse(candidate);
      if (parsed != null &&
          (parsed.scheme == 'http' || parsed.scheme == 'https') &&
          parsed.host.isNotEmpty) {
        uri = parsed;
        break;
      }
    }
    if (uri == null) {
      throw const DlnaTvPlayUrlException('电视端返回的播放地址不可用');
    }

    return DlnaTvMediaUrl(
      url: uri,
      quality: model.quality ?? quality,
      format: model.format,
    );
  }
}

class DlnaTvMediaUrl {
  const DlnaTvMediaUrl({
    required this.url,
    required this.quality,
    this.format,
  });

  final Uri url;
  final int quality;
  final String? format;
}

class DlnaTvPlayUrlException implements Exception {
  const DlnaTvPlayUrlException(this.message);

  final String message;

  @override
  String toString() => message;
}
