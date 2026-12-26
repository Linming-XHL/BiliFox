import 'package:bilifox/models/video/play/url.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';

/// Treat legacy Lebo control URLs as receiver-rooted paths, not URI schemes.
void normalizeLegacyDlnaControlUrls(DLNADevice device) {
  for (final service in device.info.serviceList) {
    final path = service['controlURL'];
    if (path is! String) continue;
    const prefix = '_urn:schemas-upnp-org:service:';
    if (path.startsWith(prefix)) {
      service['controlURL'] = '/$path';
    } else if (path.startsWith('./$prefix')) {
      service['controlURL'] = '/${path.substring(2)}';
    }
  }
}

/// AVTransport receives one media URI. Each durl entry is a separate segment.
List<String> dlnaTvUrls(PlayUrlModel response) {
  final segments = response.durl;
  if (segments == null || segments.length != 1) return const [];
  return {
    for (final url in segments.single.playUrls)
      if (Uri.tryParse(url) case final uri?
          when (uri.scheme == 'http' || uri.scheme == 'https') &&
              uri.host.isNotEmpty)
        url,
  }.toList();
}

VideoMime dlnaTvMime(String url, String? format) {
  final path = Uri.parse(url).path.toLowerCase();
  final type = format?.toLowerCase() ?? '';
  if (path.endsWith('.mp4') || path.endsWith('.m4v')) return VideoMime.mp4;
  if (path.endsWith('.flv')) return VideoMime.flv;
  if (path.endsWith('.m3u8')) return VideoMime.hls;
  if (path.endsWith('.ts')) return VideoMime.ts;
  if (type.contains('mp4')) return VideoMime.mp4;
  if (type.startsWith('flv')) return VideoMime.flv;
  return VideoMime.any;
}
