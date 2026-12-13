import 'dart:collection';

/// In-app text track for secondary CC. The primary still uses media_kit.
class CcSubtitleTimeline {
  const CcSubtitleTimeline._(this._changes);

  final List<({int time, String text})> _changes;

  static final _timing = RegExp(
    r'^\s*((?:\d+:)?\d{2}:\d{2}[.,]\d{3})\s+-->\s+'
    r'((?:\d+:)?\d{2}:\d{2}[.,]\d{3})(?:\s.*)?$',
  );
  static final _tagOrEntity = RegExp(r'<[^>]*>|&(?:amp|lt|gt|nbsp|lrm|rlm);');
  static const _entities = {
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&nbsp;': '\u00a0',
    '&lrm;': '\u200e',
    '&rlm;': '\u200f',
  };

  static int _millis(String time) {
    final parts = time.split(RegExp('[:.,]')).map(int.parse).toList();
    final ms = parts.removeLast();
    return parts.fold(0, (int acc, int value) => acc * 60 + value) * 1000 + ms;
  }

  /// Reads the app's generated WebVTT and imported .vtt/.srt files.
  static CcSubtitleTimeline parse(String data) {
    final events = <({int time, bool start, int id, String text})>[];
    final blocks = data
        .replaceFirst('\ufeff', '')
        .replaceAll('\r\n', '\n')
        .split(RegExp(r'\n[ \t]*\n'));
    var id = 0;
    for (final block in blocks) {
      final lines = block.split('\n');
      if (lines.first.startsWith('NOTE ') || lines.first == 'NOTE') continue;
      for (var i = 0; i < lines.length - 1; i++) {
        final match = _timing.firstMatch(lines[i]);
        if (match == null) continue;
        final start = _millis(match[1]!);
        final end = _millis(match[2]!);
        final text = lines
            .skip(i + 1)
            .join('\n')
            .replaceAllMapped(_tagOrEntity, (m) => _entities[m[0]] ?? '')
            .trim();
        if (start < end && text.isNotEmpty) {
          events
            ..add((time: start, start: true, id: id, text: text))
            ..add((time: end, start: false, id: id, text: ''));
          id++;
        }
        break;
      }
    }
    events.sort((a, b) => a.time.compareTo(b.time));
    final active = SplayTreeMap<int, String>();
    final changes = <({int time, String text})>[];
    for (var i = 0; i < events.length;) {
      final time = events[i].time;
      do {
        final event = events[i++];
        if (event.start) {
          active[event.id] = event.text;
        } else {
          active.remove(event.id);
        }
      } while (i < events.length && events[i].time == time);
      final text = active.values.join('\n');
      if (text != (changes.lastOrNull?.text ?? '')) {
        changes.add((time: time, text: text));
      }
    }
    return CcSubtitleTimeline._(changes);
  }

  bool get isEmpty => _changes.isEmpty;

  String textAt(Duration position) {
    final ms = position.inMilliseconds;
    var lo = 0;
    var hi = _changes.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_changes[mid].time <= ms) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo > 0 ? _changes[lo - 1].text : '';
  }
}
