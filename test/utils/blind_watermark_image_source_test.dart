import 'dart:typed_data';

import 'package:bilifox/utils/blind_watermark_image_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('use original trusted CDN path and discard the thumbnail suffix', () {
    expect(
      BlindWatermarkImageSource.originalUri(
        '//i0.hdslb.com/bfs/new_dyn/example.png@320w_80q.webp',
      ).toString(),
      'https://i0.hdslb.com/bfs/new_dyn/example.png',
    );
    expect(
      BlindWatermarkImageSource.originalUri(
        'http://i2.hdslb.com/bfs/album/example.jpg',
      ).toString(),
      'https://i2.hdslb.com/bfs/album/example.jpg',
    );
    expect(
      BlindWatermarkImageSource.originalUri(
        'https://i0.hdslb.com/bfs/new_dyn/example.png%40320w_80q.webp?x=y%2Fz',
      ).toString(),
      'https://i0.hdslb.com/bfs/new_dyn/example.png?x=y%2Fz',
    );
  });

  test(
    'reject external, local, credential-bearing and nonstandard origins',
    () {
      for (final url in [
        'https://i0.hdslb.com.evil.example/x.png',
        'https://evilhdslb.com/x.png',
        'https://api.bilibili.com/x.png',
        'https://i0.hdslb.com:8443/x.png',
        'https://name:secret@i0.hdslb.com/x.png',
        'https://127.0.0.1/x.png',
        'https://i0.hdslb.com/x.png#fragment',
        'file:///tmp/image.png',
        'data:image/png;base64,abcd',
      ]) {
        expect(BlindWatermarkImageSource.originalUri(url), isNull, reason: url);
      }
    },
  );

  test('collect original byte chunks without modification', () async {
    expect(
      await BlindWatermarkImageSource.collect(
        Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        expectedBytes: 4,
      ),
      [1, 2, 3, 4],
    );
  });

  test('reject over-limit declared and actual response sizes', () async {
    await expectLater(
      BlindWatermarkImageSource.collect(
        const Stream.empty(),
        expectedBytes: BlindWatermarkImageSource.maxBytes + 1,
      ),
      throwsFormatException,
    );
    await expectLater(
      BlindWatermarkImageSource.collect(
        Stream.fromIterable([
          Uint8List(BlindWatermarkImageSource.maxBytes),
          Uint8List(1),
        ]),
      ),
      throwsFormatException,
    );
    await expectLater(
      BlindWatermarkImageSource.collect(const Stream.empty()),
      throwsFormatException,
    );
  });
}
