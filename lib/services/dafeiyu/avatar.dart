/// 大肥鱼消除计划 · 头像蓝色占比。
///
/// 移植自上游 dafeiyu-cleaner（MIT License）的 `src/detector.js`
/// `blueRatio` / `DFY.avatarBlue`，引用提交
/// 32866038316f81d77557f20a213b8c3723bf9ce0（v1.4.0）。
///
/// 上游用浏览器 canvas 把头像画到 32×32 再读像素，这里用 `dart:ui` 的
/// 图片解码 + [instantiateImageCodec] 缩放到 32×32，逐像素算 HSV，口径
/// 与上游一致：
/// - 饱和度 s ≤ 0.35、明度 v ≤ 0.18 的像素不算；
/// - 最大分量必须是蓝色通道（mx === b）；
/// - 色相 h 落在 205°~250° 记为一个蓝像素；
/// - 蓝色占比 = 蓝像素 / 1024。
///
/// 分档（上游 `scoreAccount`）：≥0.4 加 22 分并写「头像 xx% 是鲸鱼蓝」，
/// ≥0.25 加 12 分并写「头像蓝得可疑」。
///
/// 网络部分用独立的 Dio 实例，不带 BiliFox 登录态/Cookie；拉取失败、
/// 超时（6 秒，与上游一致）或解码失败都返回 null（不参与判定）。
library;

import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';

/// 把头像 URL 规范成上游请求的 48×48 PNG 缩略图地址。
///
/// 上游：`url.split('@')[0].replace(/^http:/,'https:') + '@48w_48h.png'`。
String fishAvatarThumbUrl(String? url) {
  if (url == null || url.isEmpty) return '';
  final base = url.split('@').first.replaceFirst('http:', 'https:');
  return '$base@48w_48h.png';
}

/// 纯函数：从 RGBA 像素算蓝色占比（上游 `blueRatio` 的等价实现）。
///
/// [bytes] 必须是 32×32 的 RGBA 数据（长度 32*32*4）。返回 0~1。
double fishBlueRatio(Uint8List bytes) {
  if (bytes.length < 32 * 32 * 4) return 0;
  var blue = 0;
  for (var i = 0; i < 32 * 32 * 4; i += 4) {
    final r = bytes[i] / 255;
    final g = bytes[i + 1] / 255;
    final b = bytes[i + 2] / 255;
    final mx = _max3(r, g, b);
    final mn = _min3(r, g, b);
    final v = mx;
    final s = mx == 0 ? 0 : (mx - mn) / mx;
    if (s <= 0.35 || v <= 0.18 || mx != b) continue;
    var h = mx == mn ? 0.0 : 60 * (4 + (r - g) / (mx - mn));
    if (h < 0) h += 360;
    if (h >= 205 && h <= 250) blue++;
  }
  return blue / 1024;
}

double _max3(double a, double b, double c) =>
    a > b ? (a > c ? a : c) : (b > c ? b : c);

double _min3(double a, double b, double c) =>
    a < b ? (a < c ? a : c) : (b < c ? b : c);

/// 把任意图片字节解码并缩放到 32×32，返回 RGBA 像素；失败返回 null。
Future<Uint8List?> decodeAvatar32(Uint8List bytes) async {
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 32,
      targetHeight: 32,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return byteData?.buffer.asUint8List();
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}

/// 拉取头像并计算蓝色占比；失败/超时返回 null（与上游 `avatarBlue` 一致）。
///
/// [dio] 可注入自定义实例（测试用）；默认新建独立 Dio，不带登录态。
Future<double?> fetchAvatarBlue(
  String? avatarUrl, {
  Dio? dio,
  Duration timeout = const Duration(seconds: 6),
}) async {
  final url = fishAvatarThumbUrl(avatarUrl);
  if (url.isEmpty) return null;
  final client = dio ?? Dio();
  try {
    final response = await client.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'referrerPolicy': 'no-referrer'},
        sendTimeout: timeout,
        receiveTimeout: timeout,
      ),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) return null;
    final rgba = await decodeAvatar32(Uint8List.fromList(bytes));
    if (rgba == null) return null;
    return fishBlueRatio(rgba);
  } catch (_) {
    return null;
  } finally {
    if (dio == null) client.close();
  }
}

/// 头像蓝色占比的分档结果（上游 `scoreAccount` 的 avatar 段）。
class FishAvatarVerdict {
  const FishAvatarVerdict({this.weight = 0, this.why});

  final int weight;
  final String? why;

  /// [ratio] 为 null（没取到头像）时不加分。
  factory FishAvatarVerdict.fromRatio(double? ratio) {
    if (ratio == null) return const FishAvatarVerdict();
    if (ratio >= 0.4) {
      return FishAvatarVerdict(
        weight: 22,
        why: '头像 ${(ratio * 100).round()}% 是鲸鱼蓝',
      );
    }
    if (ratio >= 0.25) {
      return const FishAvatarVerdict(weight: 12, why: '头像蓝得可疑');
    }
    return const FishAvatarVerdict();
  }
}
