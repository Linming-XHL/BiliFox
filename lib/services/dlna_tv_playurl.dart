import 'dart:convert';

import 'package:bilifox/http/init.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show Options;

/// Resolves a single-file stream through Bilibili's TV playurl API.
///
/// The TV API returns the media URL itself, so the phone does not download,
/// mux, transcode, cache, or re-serve the video.
class DlnaTvPlayUrl {
  static const _baseUrl = 'https://api.snm0516.aisee.tv';
  static const _appKey = '4409e2ce8ffd12b8';
  static const _appSecret = '59b43e04ad6965f34319062b478f83dd';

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
    // Keep this insertion order: the TV app signature is calculated over the
    // ordered query string, not over the sorted WBI parameter representation.
    final params = <String, String>{
      'appkey': _appKey,
      'build': '106500',
      'cid': cid.toString(),
      'device': 'android',
      if (epId != null) 'ep_id': epId.toString(),
      if (epId != null) 'expire': '0',
      'fnval': quality == 120 ? '128' : (quality <= 16 ? '1' : '0'),
      'fnver': '0',
      'fourk': '1',
      'mid': '0',
      'mobi_app': 'android_tv_yst',
      'object_id': aid.toString(),
      'platform': 'android',
      'playurl_type': '1',
      'qn': quality.toString(),
      'ts': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
    };

    final signedQuery = Uri(queryParameters: params).query;
    final signature = md5
        .convert(utf8.encode('$signedQuery$_appSecret'))
        .toString();

    final endpoint = isPgc
        ? '$_baseUrl/pgc/player/api/playurltv'
        : '$_baseUrl/x/tv/ugc/playurl';

    final response = await Request().get(
      endpoint,
      queryParameters: {...params, 'sign': signature},
      options: Options(
        headers: {
          'user-agent': 'BiliDroid/8.25.0 (bbcallen@bilibili.com)',
          'referer': 'https://www.bilibili.com/',
        },
        // TV playurl is an app-key signed endpoint. Do not leak the user's
        // regular web cookies to the TV API host.
        extra: {'account': const NoAccount()},
      ),
    );

    final body = response.data;
    if (body is! Map) {
      throw const DlnaTvPlayUrlException('电视端播放接口返回了无效响应');
    }
    final code = body['code'];
    if (code != 0) {
      final message = body['message']?.toString();
      throw DlnaTvPlayUrlException(
        message == null || message.isEmpty
            ? '获取电视端播放地址失败（$code）'
            : '获取电视端播放地址失败：$message',
      );
    }

    final payload = body['data'] ?? body['result'];
    if (payload is! Map) {
      throw const DlnaTvPlayUrlException('电视端没有返回播放数据');
    }

    final segments = payload['durl'];
    if (segments is! List || segments.isEmpty) {
      throw const DlnaTvPlayUrlException(
        '电视端没有返回可直连的单文件播放地址',
      );
    }
    if (segments.length != 1) {
      throw const DlnaTvPlayUrlException(
        '该视频被电视端拆分为多个片段，暂不支持无转码直连播放',
      );
    }

    final segment = segments.single;
    if (segment is! Map) {
      throw const DlnaTvPlayUrlException('电视端播放地址格式无效');
    }

    final primary = segment['url']?.toString();
    final backups = segment['backup_url'];
    final candidates = [
      if (primary != null && primary.isNotEmpty) primary,
      if (backups is List)
        ...backups.whereType<String>().where((url) => url.isNotEmpty),
    ];
    Uri? uri;
    for (final candidate in candidates) {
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

    final actualQuality = int.tryParse(payload['quality']?.toString() ?? '');
    return DlnaTvMediaUrl(
      url: uri,
      quality: actualQuality ?? quality,
      format: payload['format']?.toString(),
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
