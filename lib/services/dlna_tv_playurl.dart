import 'package:bilifox/http/video.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/models/video/play/url.dart';

/// Resolves TV-side media tracks. The phone only sends a small DASH manifest
/// to the renderer when a single-file MP4 URL is unavailable.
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

    Future<({PlayUrlModel? model, String error})> fetch(int fnval) async {
      final result = await VideoHttp.tvPlayUrl(
        cid: cid,
        objectId: isPgc ? epId! : aid,
        playurlType: isPgc ? 2 : 1,
        qn: quality,
        fnval: fnval,
      );
      return (model: result.dataOrNull, error: result.toString());
    }

    // Prefer a single MP4 resource for SDR qualities. This keeps ordinary
    // DLNA compatibility and lets the TV fetch the whole stream directly.
    if (quality < 125) {
      final mp4Result = await fetch(1);
      final mp4Model = mp4Result.model;
      if (mp4Model != null) {
        final direct = _singleDurl(mp4Model, quality);
        if (direct != null) return direct;
      }
      if (quality == 6) {
        throw const DlnaTvPlayUrlException('电视端没有返回 240P MP4 单文件播放地址');
      }
    }

    // HDR, Dolby Vision and 8K are DASH-only. Request all DASH capabilities
    // and select the exact representation returned by the TV API.
    final dashResult = await fetch(4048);
    final model = dashResult.model;
    if (model == null) {
      final message = dashResult.error.trim();
      throw DlnaTvPlayUrlException(
        message.isEmpty ? '获取电视端 DASH 播放地址失败，请检查视频取流账号权限' : message,
      );
    }

    final videos = model.dash?.video ?? const <VideoItem>[];
    VideoItem? selectedVideo;
    for (final item in videos) {
      if (item.id == quality) {
        selectedVideo = item;
        break;
      }
    }

    if (selectedVideo != null) {
      final audioTracks = model.dash?.audio ?? const <AudioItem>[];
      if (audioTracks.isEmpty) {
        throw const DlnaTvPlayUrlException('电视端没有返回 DASH 音轨，无法进行直连播放');
      }

      AudioItem? selectedAudio;
      if (quality == 126) {
        for (final item in audioTracks) {
          if (item.id == 30250) {
            selectedAudio = item;
            break;
          }
        }
      }
      selectedAudio ??= audioTracks.reduce(
        (a, b) => (a.bandWidth ?? 0) >= (b.bandWidth ?? 0) ? a : b,
      );

      return DlnaTvMediaUrl.dash(
        quality: selectedVideo.id,
        video: selectedVideo,
        audio: selectedAudio,
        durationSeconds: model.dash?.duration ?? (model.timeLength ?? 0) ~/ 1000,
      );
    }

    // Some older titles still return a single DURL alongside the DASH query.
    final direct = _singleDurl(model, quality);
    if (direct != null) return direct;

    if (quality == 125 || quality == 126 || quality == 127 || quality == 129) {
      throw DlnaTvPlayUrlException(
        '电视端没有返回所选的 ${VideoQuality.fromCode(quality).shortDesc} DASH 视频轨道',
      );
    }

    final segments = model.durl;
    if (segments != null && segments.length > 1) {
      throw const DlnaTvPlayUrlException(
        '电视端返回了多个旧式视频分段，且没有可用 DASH 轨道',
      );
    }
    throw const DlnaTvPlayUrlException('电视端没有返回所选清晰度的可播放地址');
  }

  static DlnaTvMediaUrl? _singleDurl(PlayUrlModel model, int requestedQuality) {
    final segments = model.durl;
    if (segments == null || segments.length != 1) return null;

    for (final candidate in segments.single.playUrls) {
      final parsed = Uri.tryParse(candidate);
      if (parsed != null &&
          (parsed.scheme == 'http' || parsed.scheme == 'https') &&
          parsed.host.isNotEmpty) {
        return DlnaTvMediaUrl.single(
          url: parsed,
          quality: model.quality ?? requestedQuality,
          format: model.format,
        );
      }
    }
    return null;
  }
}

class DlnaTvMediaUrl {
  const DlnaTvMediaUrl._({
    required this.quality,
    this.url,
    this.format,
    this.video,
    this.audio,
    this.durationSeconds = 0,
  });

  factory DlnaTvMediaUrl.single({
    required Uri url,
    required int quality,
    String? format,
  }) => DlnaTvMediaUrl._(url: url, quality: quality, format: format);

  factory DlnaTvMediaUrl.dash({
    required int quality,
    required VideoItem video,
    required AudioItem audio,
    required int durationSeconds,
  }) => DlnaTvMediaUrl._(
    quality: quality,
    video: video,
    audio: audio,
    durationSeconds: durationSeconds,
  );

  final Uri? url;
  final int quality;
  final String? format;
  final VideoItem? video;
  final AudioItem? audio;
  final int durationSeconds;

  bool get isDash => video != null && audio != null;
}

class DlnaTvPlayUrlException implements Exception {
  const DlnaTvPlayUrlException(this.message);

  final String message;

  @override
  String toString() => message;
}
