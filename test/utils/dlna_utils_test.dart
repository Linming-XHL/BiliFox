import 'package:bilifox/models/video/play/url.dart';
import 'package:bilifox/utils/dlna_utils.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';
import 'package:flutter_test/flutter_test.dart';

DLNADevice deviceWithControlUrl(String path) => DLNADevice(
  DeviceInfo(
    'http://192.0.2.1:49152',
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'Test TV',
    [
      {
        'serviceType': 'urn:schemas-upnp-org:service:AVTransport:1',
        'serviceId': 'urn:upnp-org:serviceId:AVTransport',
        'controlURL': path,
      },
    ],
  ),
);

void main() {
  test('dlna_dart directly resolves unmodified legacy control URL', () {
    const path = '_urn:schemas-upnp-org:service:AVTransport_control';
    final device = deviceWithControlUrl(path);
    expect(device.controlURL('AVTransport'), 'http://192.0.2.1:49152/$path');
    expect(device.info.serviceList.single['controlURL'], path);
  });

  test('legacy Lebo control URL resolves before sending a cast request', () {
    final device = deviceWithControlUrl(
      '_urn:schemas-upnp-org:service:AVTransport_control',
    );
    normalizeLegacyDlnaControlUrls(device);

    expect(
      device.controlURL('AVTransport'),
      'http://192.0.2.1:49152/_urn:schemas-upnp-org:service:AVTransport_control',
    );
    normalizeLegacyDlnaControlUrls(device);
    expect(
      device.info.serviceList.single['controlURL'],
      '/_urn:schemas-upnp-org:service:AVTransport_control',
    );
  });

  test('old dot-prefixed Lebo paths normalize once without a dot segment', () {
    final device = deviceWithControlUrl(
      './_urn:schemas-upnp-org:service:AVTransport_control',
    );
    normalizeLegacyDlnaControlUrls(device);
    normalizeLegacyDlnaControlUrls(device);
    expect(
      device.info.serviceList.single['controlURL'],
      '/_urn:schemas-upnp-org:service:AVTransport_control',
    );
    expect(
      device.controlURL('AVTransport'),
      'http://192.0.2.1:49152/_urn:schemas-upnp-org:service:AVTransport_control',
    );
  });

  test('standard control URLs retain their original resolution', () {
    for (final path in [
      '/_urn:schemas-upnp-org:service:AVTransport_control',
      '/upnp/control/AVTransport',
      './upnp/control/AVTransport',
      'upnp/control/AVTransport',
      'http://192.0.2.2:1234/control',
      'https://example.com/control',
    ]) {
      final device = deviceWithControlUrl(path);
      final original = device.controlURL('AVTransport');
      normalizeLegacyDlnaControlUrls(device);
      expect(device.info.serviceList.single['controlURL'], path);
      expect(device.controlURL('AVTransport'), original);
    }
  });

  test('all legacy services use the port advertised by the receiver', () {
    final device = DLNADevice(
      DeviceInfo(
        'http://192.0.2.1:54321',
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'Test TV',
        [
          for (final service in ['AVTransport', 'RenderingControl'])
            {
              'serviceType': 'urn:schemas-upnp-org:service:$service:1',
              'serviceId': 'urn:upnp-org:serviceId:$service',
              'controlURL': '_urn:schemas-upnp-org:service:${service}_control',
            },
        ],
      ),
    );
    normalizeLegacyDlnaControlUrls(device);
    for (final service in ['AVTransport', 'RenderingControl']) {
      expect(
        device.controlURL(service),
        'http://192.0.2.1:54321/_urn:schemas-upnp-org:service:${service}_control',
      );
    }
  });

  test('TV cast keeps signed URLs and their backups in response order', () {
    const primary = 'https://primary.example/video.mp4?token=a%2Bb&expiry=1';
    const backup = 'http://backup.example/video.mp4?expiry=2';
    final response = PlayUrlModel.fromJson({
      'quality': 64,
      'durl': [
        {
          'url': primary,
          'backup_url': [primary, 'file:///video.mp4', backup, '/video.mp4'],
        },
      ],
    });
    expect(dlnaTvUrls(response), [primary, backup]);
  });

  test('TV cast rejects empty and segmented responses', () {
    expect(dlnaTvUrls(PlayUrlModel()), isEmpty);
    final response = PlayUrlModel.fromJson({
      'durl': [
        {'url': 'https://example.com/part1.mp4'},
        {'url': 'https://example.com/part2.mp4'},
      ],
    });
    expect(dlnaTvUrls(response), isEmpty);
  });

  test('DLNA uses the MIME of the TV stream', () {
    expect(
      dlnaTvMime('https://example.com/v.flv?token=1', 'mp4'),
      VideoMime.flv,
    );
    expect(dlnaTvMime('https://example.com/v', 'hdmp4'), VideoMime.mp4);
    expect(dlnaTvMime('https://example.com/v.m3u8', null), VideoMime.hls);
  });

  test('DIDL metadata stays escaped inside the SOAP text argument', () {
    final soap = XmlText.setPlayURLXml(
      'https://example.com/video.mp4?a=1&b=2',
      title: 'Test & TV',
      type: VideoMime.mp4,
    );
    expect(soap, contains('<CurrentURIMetaData>&lt;DIDL-Lite'));
    expect(soap, isNot(contains('<CurrentURIMetaData><DIDL-Lite')));
    expect(soap, contains('Test &amp;amp; TV'));
  });
}
