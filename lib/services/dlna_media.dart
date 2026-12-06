import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bilifox/http/browser_ua.dart';
import 'package:bilifox/http/constants.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

typedef DlnaTracks = ({String video, String? audio});

class DlnaStartupException implements Exception {
  const DlnaStartupException(this.message);

  final String message;
}

class DlnaMedia {
  final Directory _directory;
  final HttpServer _server;
  final String _token;
  // The HTTP server may listen on a wildcard address, but the URL sent to the
  // renderer must always advertise the interface selected for that renderer.
  final InternetAddress _hostAddress;

  DlnaMedia._(
    this._directory,
    this._server,
    this._token,
    this._hostAddress,
  );

  int? _sessionId;
  bool _closed = false;
  int _nextFile = 0;
  Future<void>? _rendering;

  static Future<InternetAddress> _localAddress(Uri receiver) async {
    if (receiver.host.isEmpty) throw const FormatException('投屏设备地址无效');
    if (Platform.isAndroid) {
      const channel = MethodChannel('io.github.linming_xhl.bilifox/dlna_route');
      final resolved = await InternetAddress.lookup(receiver.host);
      // Most DLNA renderers expose an IPv4 control endpoint. Prefer that
      // route on dual-stack phones so the advertised HTTP URL stays usable
      // by receivers that do not support IPv6 zone identifiers.
      final addresses = [
        ...resolved.where((address) => address.type == InternetAddressType.IPv4),
        ...resolved.where((address) => address.type == InternetAddressType.IPv6),
      ];
      for (final remote in addresses) {
        try {
          final bytes = await channel.invokeMethod<Uint8List>(
            'localAddress',
            remote.rawAddress,
          );
          if (bytes == null || (bytes.length != 4 && bytes.length != 16)) {
            continue;
          }
          final type = bytes.length == 16
              ? InternetAddressType.IPv6
              : InternetAddressType.IPv4;
          return InternetAddress.fromRawAddress(bytes, type: type);
        } on PlatformException {
          // A dual-stack renderer may only be reachable over one address family.
        } on MissingPluginException {
          break;
        }
      }
    }
    // Keep the streamless TCP route check for desktop and older Android engines.
    final probe = await RawSocket.connect(
      receiver.host,
      receiver.port,
      timeout: const Duration(seconds: 4),
    );
    try {
      return probe.address;
    } finally {
      await probe.close();
    }
  }

  static Future<HttpServer> _bindServer(InternetAddress address) async {
    try {
      return await HttpServer.bind(address, 0);
    } on SocketException catch (addressError) {
      // Android may select the correct Wi-Fi source address while refusing to
      // bind that address directly (for example, during Wi-Fi handover). A
      // same-family wildcard listener still receives traffic on that route.
      final wildcard = address.type == InternetAddressType.IPv6
          ? InternetAddress.anyIPv6
          : InternetAddress.anyIPv4;
      try {
        return await HttpServer.bind(wildcard, 0);
      } on SocketException catch (wildcardError) {
        throw SocketException(
          '指定地址监听失败：${addressError.message}；通配地址监听失败：${wildcardError.message}',
        );
      }
    }
  }

  static Future<DlnaMedia> open(Uri receiver) async {
    final InternetAddress address;
    try {
      address = await _localAddress(receiver);
    } catch (_) {
      throw const DlnaStartupException('找不到通往投屏设备的局域网地址');
    }
    final Directory directory;
    try {
      final cache = await getTemporaryDirectory();
      directory = await cache.createTemp('bilifox-cast-');
    } catch (_) {
      throw const DlnaStartupException('无法创建投屏缓存目录');
    }
    try {
      final server = await _bindServer(address);
      final random = Random.secure();
      final token = List.generate(
        24,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final media = DlnaMedia._(directory, server, token, address);
      server.listen(media._serve);
      return media;
    } catch (error) {
      await directory.delete(recursive: true);
      final detail = error is SocketException ? error.message : error.toString();
      throw DlnaStartupException('无法在局域网地址上监听投屏端口：$detail');
    }
  }

  Future<Uri> prepare(DlnaTracks tracks, String? danmaku) async {
    if (_closed || _rendering != null) throw StateError('投屏准备状态无效');
    final fileName = '${_nextFile++}.mp4';
    final path = '${_directory.path}/$fileName';
    final subtitles = File('${_directory.path}/$fileName.ass');
    final finished = Completer<void>();
    _rendering = finished.future;
    try {
      if (danmaku != null) await subtitles.writeAsString(danmaku);
      if (_closed) throw StateError('投屏已关闭');
      List<String> input(String url) {
        final uri = Uri.parse(url);
        if (uri.host.isEmpty || !['http', 'https'].contains(uri.scheme)) {
          throw const FormatException('无效的媒体地址');
        }
        return [
          '-rw_timeout',
          '15000000',
          '-user_agent',
          BrowserUa.pc,
          '-referer',
          '${HttpString.baseUrl}/',
          '-i',
          url,
        ];
      }

      final result = Completer<bool>();
      final session = await FFmpegKit.executeWithArgumentsAsync(
        [
          '-nostdin',
          '-y',
          '-loglevel',
          'error',
          ...input(tracks.video),
          if (tracks.audio case final audio?) ...input(audio),
          '-map',
          '0:v:0',
          if (tracks.audio != null) ...['-map', '1:a:0'],
          if (danmaku != null) ...[
            '-vf',
            'ass=filename=${_filterPath(subtitles.path)}'
                '${Platform.isAndroid ? ':fontsdir=/system/fonts' : ''}',
            '-c:v',
            'libx264',
            '-preset',
            'ultrafast',
            '-crf',
            '20',
            '-pix_fmt',
            'yuv420p',
          ] else ...[
            '-c:v',
            'copy',
          ],
          if (tracks.audio != null) ...['-c:a', 'aac', '-b:a', '160k'],
          '-movflags',
          '+faststart',
          path,
        ],
        (session) async {
          try {
            result.complete(
              ReturnCode.isSuccess(await session.getReturnCode()),
            );
          } catch (error, stack) {
            result.completeError(error, stack);
          }
        },
        (_) {},
      );
      _sessionId = session.getSessionId();
      if (_closed) await FFmpegKit.cancel(_sessionId);
      if (!await result.future || _closed) {
        throw StateError('本地音视频封装失败');
      }
      return Uri(
        scheme: 'http',
        host: _hostAddress.address,
        port: _server.port,
        pathSegments: [_token, fileName],
      );
    } finally {
      _sessionId = null;
      try {
        if (await subtitles.exists()) await subtitles.delete();
      } finally {
        finished.complete();
        _rendering = null;
      }
    }
  }

  // The filter graph and its option parser each consume one escape level.
  static String _filterPath(String path) {
    String escape(String value, String chars) => value
        .split('')
        .map((char) => chars.contains(char) ? '\\$char' : char)
        .join();
    return escape(escape(path.replaceAll('\\', '/'), "\\':"), "\\'[],;");
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final parts = request.uri.pathSegments;
      if (parts.length != 2 ||
          parts.first != _token ||
          !RegExp(r'^\d+\.mp4$').hasMatch(parts.last)) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final file = File('${_directory.path}/${parts.last}');
      if (!await file.exists()) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final size = await file.length();
      response.headers
        ..contentType = ContentType('video', 'mp4')
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set('transferMode.dlna.org', 'Streaming');
      final header = request.headers.value(HttpHeaders.rangeHeader);
      var start = 0;
      var end = size;
      if (header != null) {
        final range = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header);
        final from = int.tryParse(range?[1] ?? '');
        final to = int.tryParse(range?[2] ?? '');
        if (from != null) {
          start = from;
          if (to != null) end = min(to + 1, size);
        } else if (to != null) {
          start = max(0, size - to);
        }
        if (range == null || (from == null && to == null) || start >= end) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
          return;
        }
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${end - 1}/$size',
        );
      }
      response.contentLength = end - start;
      if (request.method == 'GET')
        await response.addStream(file.openRead(start, end));
    } on IOException {
      // A receiver can drop the connection while seeking or stopping playback.
    } finally {
      await response.close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      if (_sessionId case final id?) await FFmpegKit.cancel(id);
      await _rendering;
    } finally {
      await _server.close(force: true);
      await _directory.delete(recursive: true);
    }
  }
}
