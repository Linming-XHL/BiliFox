import 'dart:async';
import 'dart:ui' as ui;

import 'package:bilifox/common/widgets/cropped_image.dart';
import 'package:bilifox/plugin/pl_player/models/seek_preview_cache.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Image _image([int size = 4]) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xffabcdef), ui.BlendMode.src);
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(size, size);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'coalesces concurrent decode and releases only cache-owned handles',
    () async {
      final cache = SeekPreviewCache();
      final pending = Completer<ui.Image?>();
      var loads = 0;
      Future<ui.Image?> loader() {
        loads++;
        return pending.future;
      }

      final first = cache.load('same', loader);
      final second = cache.load('same', loader);
      expect(loads, 1);
      final original = _image();
      pending.complete(original);
      final a = (await first)!;
      final b = (await second)!;
      expect(identical(a, b), isFalse);
      expect(a.isCloneOf(b), isTrue);
      expect(cache.cachedBytes, 64);
      final c = cache.lookup('same')!;
      cache.clear();
      expect(original.debugDisposed, isTrue);
      expect(a.debugDisposed, isFalse);
      expect(b.debugDisposed, isFalse);
      expect(c.debugDisposed, isFalse);
      a.dispose();
      b.dispose();
      c.dispose();
    },
  );

  test(
    'enforces decoded byte and entry limits without invalidating viewers',
    () async {
      final cache = SeekPreviewCache(maximumBytes: 128, maximumEntries: 2);
      final a = _image();
      final b = _image();
      final c = _image();
      final aView = (await cache.load('a', () async => a))!;
      (await cache.load('b', () async => b))!.dispose();
      cache.lookup('a')!.dispose(); // a is most recent
      (await cache.load('c', () async => c))!.dispose();
      expect(cache.cachedEntries, 2);
      expect(cache.cachedBytes, 128);
      expect(cache.lookup('b'), isNull);
      expect(b.debugDisposed, isTrue);
      final large = _image(8);
      final largeView = (await cache.load('large', () async => large))!;
      expect(cache.lookup('large'), isNull);
      expect(large.debugDisposed, isTrue);
      expect(largeView.debugDisposed, isFalse);
      cache.clear();
      expect(aView.debugDisposed, isFalse);
      aView.dispose();
      largeView.dispose();
    },
  );

  test(
    'clear invalidates stale in-flight decodes even for the same URL',
    () async {
      final cache = SeekPreviewCache();
      final oldDecode = Completer<ui.Image?>();
      final old = cache.load('same', () => oldDecode.future);
      cache.clear();
      expect(await old, isNull);
      final fresh = _image(8);
      final freshView = (await cache.load('same', () async => fresh))!;
      final stale = _image();
      oldDecode.complete(stale);
      await Future<void>.delayed(Duration.zero);
      expect(stale.debugDisposed, isTrue);
      final cached = cache.lookup('same')!;
      expect(cached.isCloneOf(freshView), isTrue);
      cache.clear();
      cached.dispose();
      freshView.dispose();
    },
  );

  test('failed decode allows the next request to retry', () async {
    final cache = SeekPreviewCache();
    expect(
      await cache.load('retry', () async => throw StateError('decode failed')),
      isNull,
    );
    final image = _image();
    final view = (await cache.load('retry', () async => image))!;
    expect(view.isCloneOf(image), isTrue);
    cache.clear();
    view.dispose();
  });

  testWidgets('rendering holds a separate atlas handle after cache eviction', (
    tester,
  ) async {
    final cache = SeekPreviewCache(maximumEntries: 1);
    final original = _image();
    final view = (await cache.load('a', () async => original))!;
    const area = Rect.fromLTWH(0, 0, 4, 4);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: CroppedImage(
            size: const Size(4, 4),
            image: view,
            srcRect: area,
            dstRect: area,
            rrect: RRect.fromRectAndRadius(area, Radius.zero),
            imgPaint: Paint(),
            borderPaint: Paint(),
          ),
        ),
      ),
    );
    final render = tester.renderObject<RenderCroppedImage>(
      find.byType(CroppedImage),
    );
    expect(render.image.isCloneOf(view), isTrue);
    cache.clear();
    view.dispose();
    expect(render.image.debugDisposed, isFalse);
    render.markNeedsPaint();
    await tester.pump();
    expect(tester.takeException(), isNull);
    final handle = render.image;
    await tester.pumpWidget(const SizedBox.shrink());
    expect(handle.debugDisposed, isTrue);
  });
}
