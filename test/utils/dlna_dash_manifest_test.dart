import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/models/video/play/url.dart';
import 'package:bilifox/services/dlna_dash_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds a DASH manifest referencing remote video and audio tracks', () {
    final video = VideoItem(
      id: 125,
      baseUrl: 'https://video.example/video.m4s?token=a&expires=1',
      bandWidth: 12000000,
      mimeType: 'video/mp4',
      codecs: 'hev1.1.6.L150.B0',
      width: 3840,
      height: 2160,
      frameRate: '60/1',
      segmentBase: {
        'initialization': '0-999',
        'index_range': '1000-1999',
      },
      quality: VideoQuality.hdr,
    );
    final audio = AudioItem.fromJson({
      'id': 30280,
      'baseUrl': 'https://audio.example/audio.m4s?token=b&expires=2',
      'bandwidth': 384000,
      'mime_type': 'audio/mp4',
      'codecs': 'mp4a.40.2',
      'segment_base': {
        'initialization': '0-511',
        'index_range': '512-1023',
      },
    });

    final manifest = DlnaDashManifestBuilder.build(
      video: video,
      audio: audio,
      duration: const Duration(minutes: 2),
    );

    expect(manifest, contains('type="static"'));
    expect(manifest, contains('mediaPresentationDuration="PT120.000S"'));
    expect(manifest, contains('id="125"'));
    expect(manifest, contains('codecs="hev1.1.6.L150.B0"'));
    expect(manifest, contains('width="3840"'));
    expect(manifest, contains('height="2160"'));
    expect(
      manifest,
      contains('https://video.example/video.m4s?token=a&amp;expires=1'),
    );
    expect(
      manifest,
      contains('https://audio.example/audio.m4s?token=b&amp;expires=2'),
    );
    expect(manifest, contains('<Initialization range="0-999"/>'));
    expect(manifest, contains('indexRange="1000-1999"'));
    expect(manifest, contains('<AdaptationSet id="2" contentType="audio"'));
  });

  test('rejects DASH tracks without byte-range metadata', () {
    final video = VideoItem(
      id: 127,
      baseUrl: 'https://video.example/8k.m4s',
      mimeType: 'video/mp4',
      quality: VideoQuality.super8k,
    );
    final audio = AudioItem.fromJson({
      'id': 30280,
      'baseUrl': 'https://audio.example/audio.m4s',
      'mime_type': 'audio/mp4',
    });

    expect(
      () => DlnaDashManifestBuilder.build(
        video: video,
        audio: audio,
        duration: const Duration(seconds: 30),
      ),
      throwsFormatException,
    );
  });
}
