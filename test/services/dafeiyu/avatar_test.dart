/// 头像蓝色占比测试：纯函数分档，与上游 blueRatio 口径对照。
library;

import 'dart:typed_data' show Uint8List;

import 'package:bilifox/services/dafeiyu/avatar.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// 生成一块 32×32 的纯色 RGBA 图。
Uint8List solid(int r, int g, int b) {
  final bytes = Uint8List(32 * 32 * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = r;
    bytes[i + 1] = g;
    bytes[i + 2] = b;
    bytes[i + 3] = 255;
  }
  return bytes;
}

void main() {
  test('头像 URL 规范为 48×48 PNG 缩略图', () {
    expect(
      fishAvatarThumbUrl('http://i0.hdslb.com/bfs/face/a.jpg@80w_80h.webp'),
      'https://i0.hdslb.com/bfs/face/a.jpg@48w_48h.png',
    );
    expect(fishAvatarThumbUrl(null), '');
  });

  test('鲸鱼蓝（色相 205~250）占比接近 1', () {
    // #1E50C8 是明显蓝色，色相约 222。
    expect(fishBlueRatio(solid(0x1E, 0x50, 0xC8)), greaterThan(0.9));
  });

  test('红色 / 白色不算蓝色', () {
    expect(fishBlueRatio(solid(220, 30, 30)), 0);
    expect(fishBlueRatio(solid(255, 255, 255)), 0);
  });

  test('低明度 / 低饱和度不算蓝色', () {
    // 近黑蓝：v < 0.18。
    expect(fishBlueRatio(solid(5, 10, 40)), 0);
    // 近灰蓝：s < 0.35。
    expect(fishBlueRatio(solid(120, 125, 140)), 0);
  });

  test('分档：≥0.4 加 22，≥0.25 加 12，其余不加', () {
    expect(FishAvatarVerdict.fromRatio(0.42).weight, 22);
    expect(FishAvatarVerdict.fromRatio(0.42).why, contains('鲸鱼蓝'));
    expect(FishAvatarVerdict.fromRatio(0.3).weight, 12);
    expect(FishAvatarVerdict.fromRatio(0.1).weight, 0);
    expect(FishAvatarVerdict.fromRatio(null).weight, 0);
  });

  test('头像蓝色占比并入账号分', () {
    // 用规则的普通账号 + 高蓝色占比，分数应高于不带占比的副本。
    const acc = FishAccount(id: '9', name: '路人', level: 5);
    final without = scoreFishAccount(acc).score;
    final withBlue = scoreFishAccount(
      const FishAccount(id: '9', name: '路人', level: 5, avatarBlue: 0.5),
    ).score;
    expect(withBlue, without + 22);
  });
}
