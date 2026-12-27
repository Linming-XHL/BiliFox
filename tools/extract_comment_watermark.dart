// Recover a BiliFox blind comment watermark locally without the original image.
import 'dart:io';

import 'package:bilifox/services/comment_watermark/blind_watermark.dart';
import 'package:image/image.dart' as img;

void main(List<String> arguments) {
  if (arguments.length != 1) {
    stderr.writeln(
      'Usage: dart run tools/extract_comment_watermark.dart IMAGE',
    );
    exitCode = 2;
    return;
  }
  try {
    final image = img.decodeImage(File(arguments.single).readAsBytesSync());
    final username = image == null
        ? null
        : BlindCommentWatermark.extract(image);
    if (username == null) {
      stderr.writeln('No intact BiliFox blind watermark found.');
      exitCode = 1;
    } else {
      stdout.writeln(username);
    }
  } catch (_) {
    stderr.writeln('Unable to read or decode the image.');
    exitCode = 1;
  }
}
