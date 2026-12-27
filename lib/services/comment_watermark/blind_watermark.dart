// Adapted from the MIT-licensed browser-watermark block DCT, global shuffled
// block assignments and repetition/voting (drvillo/browser-watermark,
// 3314ffc7561f73a3b2d4f54636cc8e10376194fe).
// Copyright (c) 2026. See docs/third-party/browser-watermark-LICENSE.txt.
//
// The Dart adaptation projects only the two modified orthonormal DCT
// coefficients, uses parity quantization to bound pixel changes, and frames
// actual UTF-8 text with a checksum so extraction needs neither the original
// image nor an expected username. This is attribution, NOT authentication or
// guaranteed resistance to cropping/rescaling/recompression.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

abstract final class BlindCommentWatermark {
  static const _blockSize = 8;
  static const _step = 28.0;
  static const _headerBytes = 7;
  static const _headerBits = _headerBytes * 8;
  static const _headerRepeat = 7;
  static const _headerSlots = _headerBits * _headerRepeat;
  static const _slotsPerBlock = 2;
  static const _minimumPayloadRepeat = 3;
  static const maxPixels = 16777216; // 4096², prevents huge allocations.

  // Two mid-frequency orthonormal DCT-II basis vectors selected from
  // browser-watermark. Computing only these is equivalent to the complete
  // DCT followed by replacing these two coefficients and an inverse DCT.
  static final List<Float64List> _basis = [
    for (final (u, v) in [(1, 2), (2, 1)])
      Float64List.fromList([
        for (var y = 0; y < _blockSize; y++)
          for (var x = 0; x < _blockSize; x++)
            0.25 *
                math.cos((2 * y + 1) * u * math.pi / 16) *
                math.cos((2 * x + 1) * v * math.pi / 16),
      ]),
  ];

  static img.Image embed(img.Image source, String username) {
    final payload = utf8.encode(username);
    if (payload.isEmpty || payload.length > 255) {
      throw const FormatException('盲水印用户名长度超出限制');
    }
    final frame = source.convert(format: img.Format.uint8, numChannels: 4);
    final width = frame.width;
    final height = frame.height;
    if (width * height > maxPixels) {
      throw const FormatException('图片过大，无法安全添加盲水印');
    }
    final columns = width ~/ _blockSize;
    final rows = height ~/ _blockSize;
    final total = columns * rows * _slotsPerBlock;
    final payloadBits = payload.length * 8;
    if (total < _headerSlots + payloadBits * _minimumPayloadRepeat) {
      throw const FormatException('图片尺寸过小，无法可靠添加完整用户名盲水印');
    }
    final header = _header(payload);
    final order = _shuffled(total);
    final assignments = Uint8List(total);
    for (var i = 0; i < total; i++) {
      assignments[order[i]] = i < _headerSlots
          ? _bit(header, i % _headerBits)
          : _bit(payload, (i - _headerSlots) % payloadBits);
    }

    final rgba = Uint8List.fromList(
      frame.getBytes(order: img.ChannelOrder.rgba),
    );
    // Reserve minimal headroom at fully clipped colors. Without it, inverse
    // DCT modulation of saturated pixels tends to be halved by RGB clipping.
    for (var i = 0; i < rgba.length; i += 4) {
      if (rgba[i] <= 6 && rgba[i + 1] <= 6 && rgba[i + 2] <= 6) {
        for (var c = 0; c < 3; c++) {
          rgba[i + c] = 6 + rgba[i + c] ~/ 2;
        }
      } else if (rgba[i] >= 249 && rgba[i + 1] >= 249 && rgba[i + 2] >= 249) {
        for (var c = 0; c < 3; c++) {
          rgba[i + c] = 249 - (255 - rgba[i + c]) ~/ 2;
        }
      }
    }
    for (var block = 0; block < columns * rows; block++) {
      final x0 = (block % columns) * _blockSize;
      final y0 = (block ~/ columns) * _blockSize;
      final coefficients = _coefficients(rgba, width, x0, y0);
      final targets = [
        for (var c = 0; c < _slotsPerBlock; c++)
          _target(coefficients[c], assignments[block * _slotsPerBlock + c]),
      ];
      // Correct for integer rounding and saturation without touching alpha.
      for (var attempt = 0; attempt < 2; attempt++) {
        final current = attempt == 0
            ? coefficients
            : _coefficients(rgba, width, x0, y0);
        final delta0 = targets[0] - current[0];
        final delta1 = targets[1] - current[1];
        if (attempt > 0 &&
            _quantizedBit(current[0]) == assignments[block * _slotsPerBlock] &&
            _quantizedBit(current[1]) ==
                assignments[block * _slotsPerBlock + 1]) {
          break;
        }
        var k = 0;
        for (var y = y0; y < y0 + _blockSize; y++) {
          var offset = (y * width + x0) * 4;
          for (var x = 0; x < _blockSize; x++, offset += 4, k++) {
            final delta = delta0 * _basis[0][k] + delta1 * _basis[1][k];
            rgba[offset] = (rgba[offset] + delta).round().clamp(0, 255);
            rgba[offset + 1] = (rgba[offset + 1] + delta).round().clamp(0, 255);
            rgba[offset + 2] = (rgba[offset + 2] + delta).round().clamp(0, 255);
          }
        }
      }
    }
    return img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
  }

  /// Recover the UTF-8 username without the original image. Returns null if
  /// the marker is absent or damaged (including by some transformations).
  static String? extract(img.Image source) {
    final width = source.width;
    final height = source.height;
    if (width * height > maxPixels) return null;
    final columns = width ~/ _blockSize;
    final rows = height ~/ _blockSize;
    final total = columns * rows * _slotsPerBlock;
    if (total < _headerSlots + 8 * _minimumPayloadRepeat) return null;
    final rgba = source
        .convert(format: img.Format.uint8, numChannels: 4)
        .getBytes(order: img.ChannelOrder.rgba);
    final observed = Uint8List(total);
    for (var block = 0; block < columns * rows; block++) {
      final coefficients = _coefficients(
        rgba,
        width,
        (block % columns) * _blockSize,
        (block ~/ columns) * _blockSize,
      );
      for (var c = 0; c < _slotsPerBlock; c++) {
        observed[block * _slotsPerBlock + c] = _quantizedBit(coefficients[c]);
      }
    }

    final order = _shuffled(total);
    final header = _vote(observed, order, 0, _headerSlots, _headerBits);
    if (header[0] != 0x42 || header[1] != 0x46 || header[2] == 0) {
      return null;
    }
    final payloadBits = header[2] * 8;
    if (total - _headerSlots < payloadBits * _minimumPayloadRepeat) {
      return null;
    }
    final payload = _vote(
      observed,
      order,
      _headerSlots,
      total - _headerSlots,
      payloadBits,
    );
    final expected = _header(payload);
    for (var i = 0; i < _headerBytes; i++) {
      if (expected[i] != header[i]) return null;
    }
    try {
      return utf8.decode(payload);
    } on FormatException {
      return null;
    }
  }

  static List<double> _coefficients(Uint8List rgba, int width, int x0, int y0) {
    var a = 0.0;
    var b = 0.0;
    var k = 0;
    for (var y = y0; y < y0 + _blockSize; y++) {
      var offset = (y * width + x0) * 4;
      for (var x = 0; x < _blockSize; x++, offset += 4, k++) {
        final luminance =
            0.299 * rgba[offset] +
            0.587 * rgba[offset + 1] +
            0.114 * rgba[offset + 2];
        a += luminance * _basis[0][k];
        b += luminance * _basis[1][k];
      }
    }
    return [a, b];
  }

  static int _quantizedBit(double coefficient) =>
      (coefficient / _step).round() & 1;

  static double _target(double coefficient, int bit) =>
      (2 * ((coefficient / _step - bit) / 2).round() + bit) * _step;

  static Uint8List _header(List<int> payload) {
    final digest = sha256.convert(payload).bytes;
    return Uint8List.fromList([0x42, 0x46, payload.length, ...digest.take(4)]);
  }

  static int _bit(List<int> bytes, int bit) =>
      (bytes[bit ~/ 8] >> (7 - bit % 8)) & 1;

  static Uint8List _vote(
    Uint8List observed,
    Uint32List order,
    int offset,
    int count,
    int bits,
  ) {
    final votes = Int32List(bits);
    for (var i = 0; i < count; i++) {
      votes[i % bits] += observed[order[offset + i]] == 1 ? 1 : -1;
    }
    final bytes = Uint8List(bits ~/ 8);
    for (var i = 0; i < bits; i++) {
      if (votes[i] > 0) bytes[i ~/ 8] |= 1 << (7 - i % 8);
    }
    return bytes;
  }

  // Stable, deterministic Fisher-Yates block assignment, with a public
  // scheme seed so future readers do not need a user name or secret key.
  static Uint32List _shuffled(int count) {
    final list = Uint32List(count);
    for (var i = 0; i < count; i++) {
      list[i] = i;
    }
    var state = 0x42465731; // BFW1
    for (var i = count - 1; i > 0; i--) {
      state ^= (state << 13) & 0xffffffff;
      state ^= state >> 17;
      state ^= (state << 5) & 0xffffffff;
      final swap = state % (i + 1);
      final previous = list[swap];
      list[swap] = list[i];
      list[i] = previous;
    }
    return list;
  }
}
