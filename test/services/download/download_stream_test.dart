import 'dart:async';
import 'dart:io';

import 'package:bilifox/services/download/download_stream.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('preserves bytes, resume offset and total when appending', () async {
    final dir = await Directory.systemTemp.createTemp('bf-download-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/part');
    await file.writeAsBytes([7, 8]);
    final sink = file.openWrite(mode: FileMode.append);
    final reports = <(int, int)>[];
    try {
      await writeDownloadStream(
        Stream.fromIterable([
          [9, 10],
          [11],
          [],
          [12],
        ]),
        sink,
        initialBytes: 2,
        totalBytes: 6,
        onProgress: (n, total) => reports.add((n, total)),
      );
    } finally {
      await sink.close();
    }
    expect(await file.readAsBytes(), [7, 8, 9, 10, 11, 12]);
    expect(reports.first, (4, 6));
    expect(reports.every((r) => r.$1 <= 6 && r.$2 == 6), isTrue);
  });

  for (final reportProgress in [false, true]) {
    test(
      'a blocked write pauses the source; progress=$reportProgress',
      () async {
        final firstWrite = Completer<void>();
        final releaseWrite = Completer<void>();
        var produced = 0;
        Stream<List<int>> response() async* {
          for (var i = 0; i < 64; i++) {
            produced++;
            yield [i];
          }
        }

        final sink = _Consumer((body) async {
          var expected = 0;
          await for (final bytes in body) {
            if (expected == 0) {
              firstWrite.complete();
              await releaseWrite.future;
            }
            expect(bytes.single, expected++);
          }
          expect(expected, 64);
        });
        final writing = writeDownloadStream(
          response(),
          sink,
          initialBytes: 0,
          totalBytes: 64,
          onProgress: reportProgress ? (_, _) {} : null,
        );
        await firstWrite.future;
        // Let any already queued producer events run with the writer still stalled.
        await Future<void>.delayed(Duration.zero);
        final producedWhileBlocked = produced;
        releaseWrite.complete();
        await writing;
        expect(producedWhileBlocked, 1);
      },
    );
  }

  test('disk failure cancels the producer and propagates the error', () async {
    final canceled = Completer<void>();
    Stream<List<int>> response() async* {
      try {
        while (true) {
          yield [1];
        }
      } finally {
        canceled.complete();
      }
    }

    final error = StateError('disk full');
    final sink = _Consumer((input) async {
      await for (final _ in input) {
        throw error;
      }
    });
    await expectLater(
      writeDownloadStream(response(), sink, initialBytes: 0, totalBytes: -1),
      throwsA(same(error)),
    );
    await canceled.future;
  });

  test(
    'a failed or cancelled network stream does not complete as success',
    () async {
      final error = StateError('request cancelled');
      final seen = <int>[];
      Stream<List<int>> response() async* {
        yield [42];
        throw error;
      }

      final sink = _Consumer((body) => body.forEach(seen.addAll));
      await expectLater(
        writeDownloadStream(
          response(),
          sink,
          initialBytes: 0,
          totalBytes: -1,
          onProgress: (_, _) {},
        ),
        throwsA(same(error)),
      );
      expect(seen, [42]);
    },
  );
}

class _Consumer implements StreamConsumer<List<int>> {
  _Consumer(this.consume);
  final Future<void> Function(Stream<List<int>>) consume;

  @override
  Future<void> addStream(Stream<List<int>> stream) => consume(stream);

  @override
  Future<void> close() async {}
}
