import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bilifox/models/common/reply/comment_image_watermark.dart';
import 'package:bilifox/services/comment_watermark/blind_watermark.dart';
import 'package:bilifox/services/comment_watermark/image_watermark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const username = '测试用户_小狐狸🎵';

  img.Image texture({int width = 640, int height = 480, bool alpha = false}) {
    final image = img.Image(
      width: width,
      height: height,
      numChannels: alpha ? 4 : 3,
    );
    final random = math.Random(14);
    for (final p in image) {
      final v = 75 + p.x * 100 ~/ width + p.y * 40 ~/ height;
      final noise = random.nextInt(25) - 12;
      p
        ..r = v + noise
        ..g = v + noise ~/ 2 + 15
        ..b = v - noise - 15;
      if (alpha) p.a = 100 + p.x * 155 ~/ width;
    }
    return image;
  }

  test('setting defaults to off and handles invalid persisted values', () {
    for (final invalid in [null, -1, 4, '2', true]) {
      expect(
        CommentImageWatermark.fromStored(invalid),
        CommentImageWatermark.off,
      );
    }
    for (final mode in CommentImageWatermark.values) {
      expect(CommentImageWatermark.fromStored(mode.index), mode);
    }
  });

  test('off bypasses decoding, account name and rewriting entirely', () async {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final result = await CommentWatermarkProcessor.prepare(
      bytes,
      mode: CommentImageWatermark.off,
      username: '',
      originalExtension: 'gif',
    );
    expect(identical(result.bytes, bytes), isTrue);
    expect(result.extension, 'gif');
  });

  for (final mode in [
    CommentImageWatermark.center,
    CommentImageWatermark.bottomRight,
  ]) {
    test('${mode.label} renders only in the intended region', () async {
      final source = img.Image(width: 800, height: 600, numChannels: 4)
        ..clear(img.ColorRgba8(30, 40, 50, 255));
      final bytes = img.encodePng(source);
      final result = await CommentWatermarkProcessor.prepare(
        bytes,
        mode: mode,
        username: username,
        originalExtension: 'png',
      );
      final decoded = img.decodePng(result.bytes)!;
      expect(result.extension, 'png');
      expect((decoded.width, decoded.height), (800, 600));
      var count = 0;
      for (final p in decoded) {
        if (p.r != 30 || p.g != 40 || p.b != 50) {
          ++count;
          if (mode == CommentImageWatermark.center) {
            expect(p.y, inInclusiveRange(250, 350));
          } else {
            expect(p.y, greaterThan(500));
          }
        }
      }
      expect(count, greaterThan(30));
      expect(img.decodePng(bytes)!.getPixel(400, 300).r, 30);
    });
  }

  test('visible JPEG preserves actual format and dimensions', () async {
    final input = img.encodeJpg(texture(), quality: 95);
    final result = await CommentWatermarkProcessor.prepare(
      input,
      mode: CommentImageWatermark.bottomRight,
      username: username,
      originalExtension: 'jpeg',
    );
    expect(result.extension, 'jpg');
    final decoded = img.decodeJpg(result.bytes)!;
    expect((decoded.width, decoded.height), (640, 480));
  });

  test(
    'blind watermark extracts full CJK + emoji username without original',
    () {
      final source = texture();
      final embedded = BlindCommentWatermark.embed(source, username);
      final png = img.decodePng(img.encodePng(embedded))!;
      expect(BlindCommentWatermark.extract(png), username);
      expect(BlindCommentWatermark.extract(source), isNull);
      expect((png.width, png.height), (source.width, source.height));
      var squaredError = 0.0;
      for (final p in png) {
        final original = source.getPixel(p.x, p.y);
        squaredError +=
            math.pow(p.r - original.r, 2) +
            math.pow(p.g - original.g, 2) +
            math.pow(p.b - original.b, 2);
      }
      final mse = squaredError / (source.width * source.height * 3);
      final psnr = 10 * math.log(255 * 255 / mse) / math.ln10;
      expect(psnr, greaterThan(36));
    },
  );

  test('typed account watermark preserves large UID and full Unicode name', () {
    const uid = 3493123456789012;
    final source = texture(width: 1080, height: 808);
    final embedded = BlindCommentWatermark.embedAccount(source, uid, username);
    for (final encoded in [
      img.encodePng(embedded),
      img.encodeJpg(embedded, quality: 80),
      img.encodeWebP(embedded, lossless: true),
    ]) {
      final content = BlindCommentWatermark.extractContent(
        img.decodeImage(encoded)!,
      );
      expect(content?.uid, uid);
      expect(content?.username, username);
      expect(content?.raw, 'UID:$uid\n$username');
    }
  });

  test('legacy text never supplies a UID even if it resembles an account', () {
    final source = texture();
    for (final raw in ['123456', 'UID:123456\n$username', username]) {
      final content = BlindCommentWatermark.extractContent(
        BlindCommentWatermark.embed(source, raw),
      );
      expect(content?.raw, raw);
      expect(content?.uid, isNull);
      expect(content?.username, isNull);
    }
    expect(BlindCommentWatermark.extractContent(source), isNull);
  });

  test('account watermark rejects nonpositive UID or blank username', () {
    final source = texture();
    for (final uid in [0, -1]) {
      expect(
        () => BlindCommentWatermark.embedAccount(source, uid, username),
        throwsFormatException,
      );
    }
    expect(
      () => BlindCommentWatermark.embedAccount(source, 1, ' '),
      throwsFormatException,
    );
  });

  test('account watermark is inspected after output encoding', () async {
    const uid = 3493123456789012;
    final source = texture(width: 960, height: 720);
    for (final input in [
      img.encodePng(source),
      img.encodeJpg(source, quality: 96),
      img.encodeWebP(source, lossless: true),
    ]) {
      final prepared = await CommentWatermarkProcessor.prepare(
        input,
        mode: CommentImageWatermark.blind,
        username: username,
        uid: uid,
        originalExtension: '',
      );
      final content = await CommentWatermarkProcessor.inspect(prepared.bytes);
      expect(content?.uid, uid);
      expect(content?.username, username);
      expect(content?.raw, 'UID:$uid\n$username');
    }
    expect(
      await CommentWatermarkProcessor.inspect(img.encodePng(source)),
      isNull,
    );
    final old = img.encodePng(BlindCommentWatermark.embed(source, username));
    final legacy = await CommentWatermarkProcessor.inspect(old);
    expect(legacy?.raw, username);
    expect(legacy?.uid, isNull);
  });

  test(
    'invalid account UID does not embed or silently strip watermark',
    () async {
      await expectLater(
        CommentWatermarkProcessor.prepare(
          img.encodePng(texture()),
          mode: CommentImageWatermark.blind,
          username: username,
          uid: 0,
          originalExtension: 'png',
        ),
        throwsFormatException,
      );
    },
  );

  test('blind name survives representative JPEG quality 80 recompression', () {
    final source = texture(width: 1080, height: 808);
    final embedded = BlindCommentWatermark.embed(source, username);
    final jpg = img.decodeJpg(img.encodeJpg(embedded, quality: 80))!;
    expect(BlindCommentWatermark.extract(jpg), username);
  });

  test('blind watermark survives JPEG quality 80 on pure black/white', () {
    for (final level in [0, 255]) {
      final source = img.Image(width: 640, height: 480)
        ..clear(img.ColorRgb8(level, level, level));
      final embedded = BlindCommentWatermark.embed(source, username);
      expect(source.getPixel(0, 0).r, level);
      final jpg = img.decodeJpg(img.encodeJpg(embedded, quality: 80))!;
      expect(BlindCommentWatermark.extract(jpg), username);
    }
  });

  test('static WebP remains WebP in visible and blind modes', () async {
    final source = texture(width: 640, height: 480, alpha: true);
    final input = img.encodeWebP(source, lossless: true);
    for (final mode in CommentImageWatermark.values.skip(1)) {
      final result = await CommentWatermarkProcessor.prepare(
        input,
        mode: mode,
        username: username,
        originalExtension: 'webp',
      );
      expect(result.extension, 'webp');
      final decoded = img.decodeWebP(result.bytes)!;
      expect((decoded.width, decoded.height), (640, 480));
      if (mode == CommentImageWatermark.blind) {
        expect(BlindCommentWatermark.extract(decoded), username);
        expect(decoded.getPixel(100, 100).a, source.getPixel(100, 100).a);
      }
    }
  });

  test('blind pipeline preserves PNG and actual JPEG output', () async {
    for (final jpeg in [false, true]) {
      final source = texture(width: 800, height: 600, alpha: !jpeg);
      final input = jpeg
          ? img.encodeJpg(source, quality: 96)
          : img.encodePng(source);
      final result = await CommentWatermarkProcessor.prepare(
        input,
        mode: CommentImageWatermark.blind,
        username: username,
        originalExtension: jpeg ? 'jpg' : 'png',
      );
      expect(result.extension, jpeg ? 'jpg' : 'png');
      final decoded = img.decodeImage(result.bytes)!;
      expect(BlindCommentWatermark.extract(decoded), username);
      expect((decoded.width, decoded.height), (800, 600));
      if (!jpeg) {
        for (final p in decoded) {
          expect(p.a, source.getPixel(p.x, p.y).a);
        }
      }
    }
  });

  test(
    'tiny image and animated input fail clearly instead of removing watermark',
    () async {
      final tiny = img.Image(width: 24, height: 24);
      expect(
        () => BlindCommentWatermark.embed(tiny, username),
        throwsFormatException,
      );
      final animation = img.Image(width: 32, height: 32);
      animation.addFrame(img.Image(width: 32, height: 32));
      for (final mode in CommentImageWatermark.values.skip(1)) {
        await expectLater(
          CommentWatermarkProcessor.prepare(
            img.encodeGif(animation),
            mode: mode,
            username: username,
            originalExtension: 'gif',
          ),
          throwsFormatException,
        );
      }
    },
  );
}
