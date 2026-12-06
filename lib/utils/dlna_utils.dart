import 'package:dlna_dart/dlna.dart';

/// Treat legacy Lebo control URLs as relative paths, not URI schemes.
void normalizeLegacyDlnaControlUrls(DLNADevice device) {
  for (final service in device.info.serviceList) {
    final path = service['controlURL'];
    if (path is String && path.startsWith('_urn:schemas-upnp-org:service:')) {
      service['controlURL'] = './$path';
    }
  }
}

typedef DlnaStream = ({String url, int? quality});

DlnaStream? selectDlnaStream(
  int requested,
  DlnaStream? project,
  DlnaStream? tv,
) {
  if (project == null) return tv;
  if (tv == null) return project;
  final projectQuality = project.quality;
  final tvQuality = tv.quality;
  if (projectQuality == null) return tvQuality == null ? project : tv;
  if (tvQuality == null) return project;
  if (projectQuality <= requested && tvQuality <= requested) {
    return tvQuality > projectQuality ? tv : project;
  }
  return tvQuality < projectQuality ? tv : project;
}
