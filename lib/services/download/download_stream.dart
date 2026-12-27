import 'dart:async';

/// Writes with backpressure: a slow disk can pause the network subscription
/// instead of accumulating the remaining response in the sink's event queue.
/// The caller owns the sink and closes it on either success or failure.
Future<void> writeDownloadStream(
  Stream<List<int>> body,
  StreamConsumer<List<int>> sink, {
  required int initialBytes,
  required int totalBytes,
  void Function(int, int)? onProgress,
}) {
  if (onProgress == null) return sink.addStream(body);

  var received = initialBytes;
  int? lastSecond;
  return sink.addStream(
    body.map((chunk) {
      received += chunk.length;
      final second = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (lastSecond != second) {
        lastSecond = second;
        onProgress(received, totalBytes);
      }
      return chunk;
    }),
  );
}
