import 'package:bilifox/plugin/pl_player/models/video_output_size.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps exact natural dimensions including 4K and ultrawide', () {
    for (final (w, h) in [
      (1920, 1080),
      (3840, 2160),
      (3440, 1440),
      (1080, 1920),
    ]) {
      expect(
        naturalVideoOutputSize(displayWidth: w, displayHeight: h, rotation: 0),
        (width: w, height: h),
      );
    }
  });

  test('new track dimensions and rotation follow video metadata', () {
    expect(
      naturalVideoOutputSize(
        displayWidth: 1920,
        displayHeight: 1080,
        rotation: null,
      ),
      (width: 1920, height: 1080),
    );
    expect(
      naturalVideoOutputSize(
        displayWidth: 3840,
        displayHeight: 2160,
        rotation: 90,
      ),
      (width: 2160, height: 3840),
    );
    expect(
      naturalVideoOutputSize(
        displayWidth: 3840,
        displayHeight: 2160,
        rotation: 180,
      ),
      (width: 3840, height: 2160),
    );
    expect(
      naturalVideoOutputSize(
        displayWidth: 3840,
        displayHeight: 2160,
        rotation: 270,
      ),
      (width: 2160, height: 3840),
    );
  });

  test('initial and unloaded metadata use automatic native sizing', () {
    for (final (w, h) in <(int?, int?)>[
      (null, null),
      (1920, null),
      (0, 1080),
      (1920, -1),
    ]) {
      expect(
        naturalVideoOutputSize(
          displayWidth: w,
          displayHeight: h,
          rotation: null,
        ),
        isNull,
      );
    }
  });
}
