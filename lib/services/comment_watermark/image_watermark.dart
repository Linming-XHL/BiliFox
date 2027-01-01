import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bilifox/models/common/reply/comment_image_watermark.dart';
import 'package:bilifox/services/comment_watermark/blind_watermark.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// Prepared attachment and its true file type. No source file is changed.
typedef WatermarkedAttachment = ({Uint8List bytes, String extension});

abstract final class CommentWatermarkProcessor {
  static bool _isJpeg(Uint8List bytes) =>
      bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;

  static bool _isWebP(Uint8List bytes) =>
      bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50;

  static Future<WatermarkedAttachment> prepare(
    Uint8List bytes, {
    required CommentImageWatermark mode,
    required String username,
    int? uid,
    required String originalExtension,
  }) async {
    if (mode == CommentImageWatermark.off) {
      return (bytes: bytes, extension: originalExtension);
    }
    if (username.trim().isEmpty) {
      throw const FormatException('无法获取发图账号用户名');
    }
    final outputFormat = _isJpeg(bytes)
        ? 'jpg'
        : _isWebP(bytes)
        ? 'webp'
        : 'png';
    // For blind and visible paths use the same platform image codec to
    // validate frame count and dimensions before allocating full-size RGBA.
    // Animated input is not flattened or silently uploaded unwatermarked.
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? original;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height >
          BlindCommentWatermark.maxPixels) {
        throw const FormatException('图片过大，无法安全添加水印');
      }
      codec = await descriptor.instantiateCodec();
      if (codec.frameCount != 1) {
        throw const FormatException('暂不支持为动图添加水印，请关闭发图水印或选择静态图片');
      }
      original = (await codec.getNextFrame()).image;
      final width = original.width;
      final height = original.height;
      if (mode == CommentImageWatermark.blind) {
        final pixels = await original.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (pixels == null) throw const FormatException('无法读取图片像素');
        return await compute(_encodeBlind, (
          width: width,
          height: height,
          rgba: pixels.buffer.asUint8List(
            pixels.offsetInBytes,
            pixels.lengthInBytes,
          ),
          username: username,
          uid: uid,
          extension: outputFormat,
        ));
      }
      return await _visible(original, mode, username, outputFormat);
    } finally {
      original?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  /// Inspect the original image only when requested. Pixel bounds are checked
  /// before full decoding, and the DCT runs outside the UI isolate.
  static Future<BlindWatermarkContent?> inspect(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? original;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height >
          BlindCommentWatermark.maxPixels) {
        throw const FormatException('图片过大，无法安全检查盲水印');
      }
      codec = await descriptor.instantiateCodec();
      original = (await codec.getNextFrame()).image;
      final pixels = await original.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (pixels == null) throw const FormatException('无法读取图片像素');
      return await compute(_inspectBlind, (
        width: original.width,
        height: original.height,
        rgba: pixels.buffer.asUint8List(
          pixels.offsetInBytes,
          pixels.lengthInBytes,
        ),
      ));
    } finally {
      original?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<WatermarkedAttachment> _visible(
    ui.Image original,
    CommentImageWatermark mode,
    String username,
    String extension,
  ) async {
    final width = original.width.toDouble();
    final height = original.height.toDouble();
    final shortSide = math.min(width, height);
    final margin = shortSide * 0.035;
    final fontSize = shortSide * 0.047;
    final painter = TextPainter(
      textDirection: ui.TextDirection.ltr,
      text: TextSpan(
        text: username,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: ui.FontWeight.w400,
          color: const ui.Color(0xc9ffffff),
          shadows: [
            Shadow(
              color: const ui.Color(0x99000000),
              blurRadius: fontSize * 0.11,
              offset: ui.Offset(0, fontSize * 0.045),
            ),
          ],
        ),
      ),
    )..layout();
    // Fit even unusually long CJK/emoji names without truncation.
    final scale = math.min(
      1.0,
      math.min(
        (width - margin * 2) / math.max(painter.width, 1),
        (height - margin * 2) / math.max(painter.height, 1),
      ),
    );
    final textWidth = painter.width * scale;
    final textHeight = painter.height * scale;
    final offset = mode == CommentImageWatermark.center
        ? ui.Offset((width - textWidth) / 2, (height - textHeight) / 2)
        : ui.Offset(width - margin - textWidth, height - margin - textHeight);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawImage(original, ui.Offset.zero, ui.Paint())
      ..save()
      ..translate(offset.dx, offset.dy)
      ..scale(scale);
    painter.paint(canvas, ui.Offset.zero);
    canvas.restore();
    painter.dispose();
    final picture = recorder.endRecording();
    ui.Image? watermarked;
    try {
      watermarked = await picture.toImage(original.width, original.height);
      final output = await watermarked.toByteData(
        format: extension == 'png'
            ? ui.ImageByteFormat.png
            : ui.ImageByteFormat.rawStraightRgba,
      );
      if (output == null) throw const FormatException('图片水印编码失败');
      final bytes = output.buffer.asUint8List(
        output.offsetInBytes,
        output.lengthInBytes,
      );
      if (extension == 'png') return (bytes: bytes, extension: extension);
      return (
        bytes: await compute(_encodeRgba, (
          width: original.width,
          height: original.height,
          rgba: bytes,
          extension: extension,
        )),
        extension: extension,
      );
    } finally {
      watermarked?.dispose();
      picture.dispose();
    }
  }
}

img.Image _fromRgba(int width, int height, Uint8List rgba) =>
    img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );

Uint8List _encode(img.Image image, String extension) => switch (extension) {
  'jpg' => img.encodeJpg(image, quality: 96),
  'webp' => img.encodeWebP(image, lossless: true),
  _ => img.encodePng(image),
};

Uint8List _encodeRgba(
  ({int width, int height, Uint8List rgba, String extension}) data,
) => _encode(_fromRgba(data.width, data.height, data.rgba), data.extension);

WatermarkedAttachment _encodeBlind(
  ({
    int width,
    int height,
    Uint8List rgba,
    String username,
    int? uid,
    String extension,
  })
  data,
) {
  final source = _fromRgba(data.width, data.height, data.rgba);
  final uid = data.uid;
  final watermarked = uid == null
      ? BlindCommentWatermark.embed(source, data.username)
      : BlindCommentWatermark.embedAccount(source, uid, data.username);
  final bytes = _encode(watermarked, data.extension);
  final decoded = img.decodeImage(bytes);
  final extracted = decoded == null
      ? null
      : BlindCommentWatermark.extractContent(decoded);
  final raw = uid == null
      ? data.username
      : BlindCommentWatermark.accountPayload(uid, data.username);
  if (extracted?.raw != raw || extracted?.uid != uid) {
    throw const FormatException('此图片无法可靠保留盲水印，请选择其他水印样式');
  }
  return (bytes: bytes, extension: data.extension);
}

BlindWatermarkContent? _inspectBlind(
  ({int width, int height, Uint8List rgba}) data,
) => BlindCommentWatermark.extractContent(
  _fromRgba(data.width, data.height, data.rgba),
);
