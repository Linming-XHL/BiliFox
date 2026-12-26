import 'package:bilifox/http/download.dart';
import 'package:bilifox/models_new/download/bili_download_entry_info.dart';
import 'package:bilifox/models_new/video/video_detail/page.dart';
import 'package:bilifox/models/video/play/url.dart';
import 'package:bilifox/plugin/pl_player/models/data_source.dart';
import 'package:bilifox/services/download/download_plan.dart';
import 'package:bilifox/utils/path_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

BiliDownloadEntryInfo _entry({bool audioOnly = false}) => BiliDownloadEntryInfo(
  mediaType: 2,
  isCompleted: true,
  totalBytes: 12,
  downloadedBytes: 12,
  title: 'Fixture',
  typeTag: '80',
  cover: 'https://example.test/cover.jpg',
  preferedVideoQuality: 80,
  preferedAudioQuality: 30280,
  guessedTotalBytes: 12,
  totalTimeMilli: 30 * 1000,
  danmakuCount: 0,
  avid: 123,
  bvid: 'BV1fixture',
  audioOnly: audioOnly,
)..entryDirPath = '/fixture';

void main() {
  test('old cache entries keep video and optional audio settings', () {
    final json = _entry().toJson()
      ..remove('audio_only')
      ..remove('audio_quality')
      ..remove('audio_quality_pithy_description');
    final decoded = BiliDownloadEntryInfo.fromJson(json, '/fixture')
      ..entryDirPath = '/fixture';
    expect(decoded.audioOnly, isFalse);
    expect(decoded.audioQuality, isNull);
    expect(decoded.preferedAudioQuality, 30280);
    final file = FileSource.fromEntry(decoded..hasDashAudio = true);
    expect(
      file.videoSource,
      path.join('/fixture', '80', PathUtils.videoNameType2),
    );
    expect(
      file.audioSource,
      path.join('/fixture', '80', PathUtils.audioNameType2),
    );
  });

  test('audio-only metadata survives reload; uses primary cache file', () {
    final entry = _entry(audioOnly: true)
      ..hasDashAudio =
          true // upstream 2.2.2-pre cache metadata
      ..audioQuality = 30280
      ..audioQualityPithyDescription = '192K';
    final decoded = BiliDownloadEntryInfo.fromJson(entry.toJson(), '/fixture')
      ..entryDirPath = '/fixture';
    expect(decoded.audioOnly, isTrue);
    expect(decoded.audioQuality, 30280);
    expect(decoded.audioQualityPithyDescription, '192K');
    final file = FileSource.fromEntry(decoded);
    expect(
      file.videoSource,
      path.join('/fixture', '80', PathUtils.videoNameType2),
    );
    expect(file.audioSource, isNull);
  });

  test(
    'audio-only job needs no video stream, selects only configured audio',
    () {
      final entry = _entry(audioOnly: true);
      final dash = Dash(
        duration: 30,
        audio: [
          AudioItem.fromJson({
            'id': 30251,
            'baseUrl': 'https://example.test/flac',
          }),
          AudioItem.fromJson({
            'id': 30280,
            'baseUrl': 'https://example.test/audio',
          }),
        ],
      );
      final info = DownloadHttp.buildAudioOnlyMediaInfo(
        entry: entry,
        dash: dash,
        defaultAudioQuality: 30251,
        resolveAudioUrl: (urls) => urls.first,
      );
      expect(info.video.single.id, 30280);
      expect(info.video.single.baseUrl, 'https://example.test/audio');
      expect(info.audio, isNull);
      expect(entry.typeTag, '80'); // preserve primary cache directory
      expect(entry.audioQuality, 30280);
      expect(entry.hasDashAudio, isFalse);
    },
  );

  test('audio-only rejects a response without a separate audio stream', () {
    final entry = _entry(audioOnly: true);
    expect(
      () => DownloadHttp.buildAudioOnlyMediaInfo(
        entry: entry,
        dash: Dash(duration: 30),
        defaultAudioQuality: 30280,
        resolveAudioUrl: (urls) => urls.first,
      ),
      throwsA(DownloadStatus.noAudioFile),
    );
  });

  test('batch caches missing parts even when first part was cached', () {
    final existing = {1};
    final pending = pendingDownloadParts([
      Part(cid: 1),
      Part(cid: 2),
      Part(cid: 2),
      Part(),
      Part(cid: 3),
    ], existing);
    expect(pending.map((part) => part.cid), [2, 3]);
    expect(existing, {1});
  });
}
