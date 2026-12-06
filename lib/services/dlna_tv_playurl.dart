import 'package:bilifox/http/video.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/models/video/play/url.dart';

/// Resolves TV-side media tracks. The phone only sends a small DASH manifest
/// to the renderer; all actual video/audio bytes stay on Bilibili CDN.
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

    final result = await VideoHttp.tvPlayUrl(
      cid: cid,
      objectId: isPgc ? epId! : aid,
      playurlType: isPgc ? 2 : 1,
      qn: quality,
      // 240P is MP4-only; all other qualities request every DASH capability.
      // HDR, Dolby Vision, Dolby Audio and 8K are separate DASH tracks.
      fnval: quality == 6 ? 1 : 4048,
    );
    final model = result.dataOrNull;
    if (model == null) {
      final message = result.toString().trim();
      throw DlnaTvPlayUrlException(
        message.isEmpty ? '获取电视端播放地址失败' : message,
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

    // Legacy MP4/DURL is still useful for low resolutions and older content.
    // Never downgrade an HDR/Dolby Vision/8K request to an ordinary stream.
    if (quality == 125 || quality == 126 || quality == 127 || quality == 129) {
      throw DlnaTvPlayUrlException(
        '电视端没有返回所选的 ${VideoQuality.fromCode(quality).shortDesc} DASH 视频轨道',
      );
    }

    final segments = model.durl;
    if (segments == null || segments.isEmpty) {
      throw const DlnaTvPlayUrlException('电视端没有返回可播放的 DASH 或单文件地址');
    }
    if (segments.length != 1) {
      throw const DlnaTvPlayUrlException(
        '电视端返回了多个旧式视频分段，且没有可用 DASH 轨道',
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

    return DlnaTvMediaUrl.single(
      url: uri,
      quality: model.quality ?? quality,
      format: model.format,
    );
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
