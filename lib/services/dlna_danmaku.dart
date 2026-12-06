import 'package:bilifox/grpc/dm.dart';

// DLNA renderers do not implement Bilibili danmaku. Burn ordinary comments
// into the outgoing video when this option is enabled.
Future<String?> buildDlnaDanmaku(int cid, int durationMs) async {
  final script = StringBuffer('''[Script Info]
ScriptType: v4.00+
PlayResX: 1920
PlayResY: 1080
WrapStyle: 2
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,sans-serif,36,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,1
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
''');
  final lanes = List.filled(8, -5000);
  var written = false;
  for (var segment = 1; segment <= (durationMs + 359999) ~/ 360000; segment++) {
    final result = await DmGrpc.dmSegMobile(cid: cid, segmentIndex: segment);
    final reply = result.dataOrNull;
    if (reply == null) throw StateError('弹幕获取失败');
    final comments = reply.elems.toList()
      ..sort((a, b) => a.progress.compareTo(b.progress));
    for (final item in comments) {
      if (item.progress < 0 || item.progress >= durationMs) continue;
      final text = item.content.replaceAll(RegExp(r'[{}\\\x00-\x1f]'), ' ');
      if (text.trim().isEmpty) continue;
      final String placement;
      switch (item.mode) {
        case 1 || 2 || 3:
          final lane = lanes.indexWhere((last) => item.progress - last >= 1500);
          if (lane < 0) continue;
          lanes[lane] = item.progress;
          final y = 24 + lane * 48;
          final endX = -text.runes.length * 40;
          placement = r'{\move(1920,' + '$y,$endX,$y)}';
        case 4:
          placement = r'{\an2\pos(960,1024)}';
        case 5:
          placement = r'{\an8\pos(960,18)}';
        default:
          continue;
      }
      final color = item.color;
      final bgr =
          ((color & 255) << 16) | (color & 0xff00) | ((color >> 16) & 255);
      final tint = bgr.toRadixString(16).padLeft(6, '0');
      final end = (item.progress + 5000).clamp(0, durationMs);
      script.writeln(
        'Dialogue: 0,${_assTime(item.progress)},${_assTime(end)},'
        'Default,,0,0,0,,$placement{\\1c&H$tint&}$text',
      );
      written = true;
    }
  }
  return written ? script.toString() : null;
}

String _assTime(int milliseconds) {
  String pad(int value) => value.toString().padLeft(2, '0');
  final hours = milliseconds ~/ 3600000;
  final minutes = pad(milliseconds ~/ 60000 % 60);
  final seconds = pad(milliseconds ~/ 1000 % 60);
  final hundredths = pad(milliseconds ~/ 10 % 100);
  return '$hours:$minutes:$seconds.$hundredths';
}
