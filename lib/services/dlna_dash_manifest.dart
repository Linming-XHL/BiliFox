import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bilifox/models/video/play/url.dart';
import 'package:flutter/services.dart';

/// Builds a static MPEG-DASH on-demand manifest whose media bytes remain on
/// Bilibili CDN. BiliFox only serves this small manifest to the DLNA renderer.
class DlnaDashManifestBuilder {
  static String build({
    required VideoItem video,
    required AudioItem audio,
    required Duration duration,
  }) {
    final videoUrl = _mediaUrl(video.baseUrl, '视频');
    final audioUrl = _mediaUrl(audio.baseUrl, '音频');
    final videoRange = _segmentBase(video.segmentBase, '视频');
    final audioRange = _segmentBase(audio.segmentBase, '音频');
    final seconds = max(1, duration.inMilliseconds / 1000);

    String attributes(Map<String, String?> values) => values.entries
        .where((entry) => entry.value != null && entry.value!.isNotEmpty)
        .map((entry) => ' ${entry.key}="${_xml(entry.value!)}"')
        .join();

    String representation({
      required String id,
      required String mimeType,
      required String url,
      required (String, String) ranges,
      required int? bandwidth,
      String? codecs,
      int? width,
      int? height,
      String? frameRate,
    }) {
      final attrs = attributes({
        'id': id,
        'bandwidth': (bandwidth ?? 1).toString(),
        'mimeType': mimeType,
        'codecs': codecs,
        'width': width?.toString(),
        'height': height?.toString(),
        'frameRate': frameRate,
      });
      return '''
        <Representation$attrs>
          <BaseURL>${_xml(url)}</BaseURL>
          <SegmentBase indexRange="${_xml(ranges.$1)}">
            <Initialization range="${_xml(ranges.$2)}"/>
          </SegmentBase>
        </Representation>''';
    }

    final videoMime = video.mimeType ?? 'video/mp4';
    final audioMime = audio.mimeType ?? 'audio/mp4';
    final durationIso = 'PT${seconds.toStringAsFixed(3)}S';
    return '''<?xml version="1.0" encoding="UTF-8"?>
<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"
     type="static"
     profiles="urn:mpeg:dash:profile:isoff-on-demand:2011"
     minBufferTime="PT1.500S"
     mediaPresentationDuration="$durationIso">
  <Period id="0" duration="$durationIso">
    <AdaptationSet id="1" contentType="video" mimeType="${_xml(videoMime)}" segmentAlignment="true">
      ${representation(
        id: video.id.toString(),
        mimeType: videoMime,
        url: videoUrl,
        ranges: videoRange,
        bandwidth: video.bandWidth,
        codecs: video.codecs,
        width: video.width,
        height: video.height,
        frameRate: video.frameRate,
      )}
    </AdaptationSet>
    <AdaptationSet id="2" contentType="audio" mimeType="${_xml(audioMime)}" segmentAlignment="true">
      ${representation(
        id: audio.id.toString(),
        mimeType: audioMime,
        url: audioUrl,
        ranges: audioRange,
        bandwidth: audio.bandWidth,
        codecs: audio.codecs,
      )}
    </AdaptationSet>
  </Period>
</MPD>''';
  }

  static String _mediaUrl(String? value, String label) {
    final uri = Uri.tryParse(value ?? '');
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw FormatException('电视端返回的$label DASH 地址无效');
    }
    return uri.toString();
  }

  static (String, String) _segmentBase(Map? value, String label) {
    String? read(List<String> keys) {
      for (final key in keys) {
        final item = value?[key]?.toString();
        if (item != null && item.isNotEmpty) return item;
      }
      return null;
    }

    final indexRange = read(const ['index_range', 'indexRange']);
    final initialization = read(const ['initialization', 'Initialization']);
    bool validRange(String? range) {
      if (range == null) return false;
      final parts = range.split('-');
      if (parts.length != 2) return false;
      final first = int.tryParse(parts[0]);
      final last = int.tryParse(parts[1]);
      return first != null && last != null && first <= last;
    }

    if (!validRange(indexRange) || !validRange(initialization)) {
      throw FormatException('电视端返回的$label DASH 分段索引不完整');
    }
    return (indexRange!, initialization!);
  }

  static String _xml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

/// Serves only an MPD manifest. Video and audio bytes are fetched by the TV
/// directly from the original Bilibili CDN URLs.
class DlnaDashManifestServer {
  DlnaDashManifestServer._(this._server, this._host, this._token, this._body);

  final HttpServer _server;
  final InternetAddress _host;
  final String _token;
  final List<int> _body;
  bool _closed = false;

  Uri get url => Uri(
    scheme: 'http',
    host: _host.address,
    port: _server.port,
    pathSegments: [_token, 'stream.mpd'],
  );

  static Future<DlnaDashManifestServer> open({
    required Uri receiver,
    required VideoItem video,
    required AudioItem audio,
    required Duration duration,
  }) async {
    // Validate and serialize before opening a socket so malformed track
    // metadata cannot leak a listening server.
    final body = utf8.encode(
      DlnaDashManifestBuilder.build(
        video: video,
        audio: audio,
        duration: duration,
      ),
    );
    final host = await _localAddress(receiver);
    final server = await _bind(host);
    final token = List.generate(
      24,
      (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final instance = DlnaDashManifestServer._(server, host, token, body);
    server.listen(instance._serve);
    return instance;
  }

  static Future<InternetAddress> _localAddress(Uri receiver) async {
    if (receiver.host.isEmpty) throw const FormatException('投屏设备地址无效');
    if (Platform.isAndroid) {
      const channel = MethodChannel('io.github.linming_xhl.bilifox/dlna_route');
      final resolved = await InternetAddress.lookup(receiver.host);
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
          // Try the other address family on dual-stack receivers.
        } on MissingPluginException {
          break;
        }
      }
    }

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

  static Future<HttpServer> _bind(InternetAddress address) async {
    try {
      return await HttpServer.bind(address, 0);
    } on SocketException {
      final wildcard = address.type == InternetAddressType.IPv6
          ? InternetAddress.anyIPv6
          : InternetAddress.anyIPv4;
      return HttpServer.bind(wildcard, 0);
    }
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final parts = request.uri.pathSegments;
      if (parts.length != 2 ||
          parts.first != _token ||
          parts.last != 'stream.mpd') {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      response.headers
        ..contentType = ContentType('application', 'dash+xml', charset: 'utf-8')
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('transferMode.dlna.org', 'Streaming');
      response.contentLength = _body.length;
      if (request.method == 'GET') response.add(_body);
    } on IOException {
      // The renderer may disconnect while switching quality or stopping.
    } finally {
      await response.close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _server.close(force: true);
  }
}
);
    if (indexRange == null ||
        initialization == null ||
        !rangePattern.hasMatch(indexRange) ||
        !rangePattern.hasMatch(initialization)) {
      throw FormatException('电视端返回的$label DASH 分段索引不完整');
    }
    return (indexRange, initialization);
  }

  static String _xml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

/// Serves only an MPD manifest. Video and audio bytes are fetched by the TV
/// directly from the original Bilibili CDN URLs.
class DlnaDashManifestServer {
  DlnaDashManifestServer._(this._server, this._host, this._token, this._body);

  final HttpServer _server;
  final InternetAddress _host;
  final String _token;
  final List<int> _body;
  bool _closed = false;

  Uri get url => Uri(
    scheme: 'http',
    host: _host.address,
    port: _server.port,
    pathSegments: [_token, 'stream.mpd'],
  );

  static Future<DlnaDashManifestServer> open({
    required Uri receiver,
    required VideoItem video,
    required AudioItem audio,
    required Duration duration,
  }) async {
    // Validate and serialize before opening a socket so malformed track
    // metadata cannot leak a listening server.
    final body = utf8.encode(
      DlnaDashManifestBuilder.build(
        video: video,
        audio: audio,
        duration: duration,
      ),
    );
    final host = await _localAddress(receiver);
    final server = await _bind(host);
    final token = List.generate(
      24,
      (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final instance = DlnaDashManifestServer._(server, host, token, body);
    server.listen(instance._serve);
    return instance;
  }

  static Future<InternetAddress> _localAddress(Uri receiver) async {
    if (receiver.host.isEmpty) throw const FormatException('投屏设备地址无效');
    if (Platform.isAndroid) {
      const channel = MethodChannel('io.github.linming_xhl.bilifox/dlna_route');
      final resolved = await InternetAddress.lookup(receiver.host);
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
          // Try the other address family on dual-stack receivers.
        } on MissingPluginException {
          break;
        }
      }
    }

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

  static Future<HttpServer> _bind(InternetAddress address) async {
    try {
      return await HttpServer.bind(address, 0);
    } on SocketException {
      final wildcard = address.type == InternetAddressType.IPv6
          ? InternetAddress.anyIPv6
          : InternetAddress.anyIPv4;
      return HttpServer.bind(wildcard, 0);
    }
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final parts = request.uri.pathSegments;
      if (parts.length != 2 ||
          parts.first != _token ||
          parts.last != 'stream.mpd') {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      response.headers
        ..contentType = ContentType('application', 'dash+xml', charset: 'utf-8')
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set('transferMode.dlna.org', 'Streaming');
      response.contentLength = _body.length;
      if (request.method == 'GET') response.add(_body);
    } on IOException {
      // The renderer may disconnect while switching quality or stopping.
    } finally {
      await response.close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _server.close(force: true);
  }
}
