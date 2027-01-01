import 'dart:async';
import 'dart:typed_data';

import 'package:bilifox/http/init.dart';
import 'package:bilifox/http/request_options.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:bilifox/utils/bili_web_route.dart';
import 'package:bilifox/utils/extension/string_ext.dart';
import 'package:dio/dio.dart';

/// Read the original Bilibili picture bytes, not the gallery preview cache.
/// This request is anonymous, never follows a redirect and is size-bounded.
abstract final class BlindWatermarkImageSource {
  static const maxBytes = 32 * 1024 * 1024;
  static final _thumbnailSuffix = RegExp(
    r'(\.(?:jpg|jpeg|png|webp|gif|avif|bmp))@[^/]*$',
    caseSensitive: false,
  );

  static Uri? originalUri(String source) {
    final uri = Uri.tryParse(source.http2https);
    if (uri == null ||
        !BiliWebRoute.isHttpWebUri(uri) ||
        uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.hasFragment) {
      return null;
    }
    final host = uri.host;
    if (!const [
      'hdslb.com',
      'biliimg.com',
    ].any((domain) => host == domain || host.endsWith('.$domain'))) {
      return null;
    }
    // Bilibili may already have attached an @ size/quality format suffix
    // before the image was given to our gallery. Request the original instead.
    final segments = uri.pathSegments;
    if (segments.isEmpty || segments.last.isEmpty) return null;
    final last = segments.last.replaceFirstMapped(
      _thumbnailSuffix,
      (match) => match.group(1)!,
    );
    return last == segments.last
        ? uri
        : uri.replace(
            pathSegments: [...segments.take(segments.length - 1), last],
          );
  }

  static Future<Uint8List> collect(
    Stream<List<int>> chunks, {
    int? expectedBytes,
  }) async {
    if (expectedBytes != null && expectedBytes > maxBytes) {
      throw const FormatException('原图过大，无法安全检查盲水印');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in chunks) {
      if (chunk.length > maxBytes - bytes.length) {
        throw const FormatException('原图过大，无法安全检查盲水印');
      }
      bytes.add(chunk);
    }
    if (bytes.isEmpty) throw const FormatException('无法读取原图');
    return bytes.takeBytes();
  }

  static Future<Uint8List> load(String source, CancelToken cancelToken) async {
    final uri = originalUri(source);
    if (uri == null) throw const FormatException('不支持的原图地址');
    final timer = Timer(
      const Duration(seconds: 30),
      () => cancelToken.cancel('watermark image timeout'),
    );
    try {
      final response = await Request.dio.getUri<ResponseBody>(
        uri,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          maxRedirects: 0,
          headers: const {'accept-encoding': 'identity'},
          extra: const {'account': NoAccount(), sensitiveRequestExtraKey: true},
        ),
      );
      final body = response.data;
      if (response.statusCode != 200 || body == null) {
        throw const FormatException('无法读取原图');
      }
      final encoding = response.headers.value('content-encoding');
      if (encoding != null && encoding.toLowerCase() != 'identity') {
        throw const FormatException('无法读取原图编码');
      }
      final length = int.tryParse(
        response.headers.value('content-length') ?? '',
      );
      return await collect(body.stream, expectedBytes: length);
    } catch (_) {
      if (!cancelToken.isCancelled) cancelToken.cancel();
      rethrow;
    } finally {
      timer.cancel();
    }
  }
}
