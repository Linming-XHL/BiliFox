import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart' show Box;

enum FishMode {
  mark('只标记'),
  fold('折叠高分评论'),
  quiet('静默隐藏高分评论');

  const FishMode(this.label);
  final String label;
}

abstract final class DafeiyuPrefs {
  static const _mode = 'dafeiyu.mode';
  static const _threshold = 'dafeiyu.threshold';
  static const _hideMentions = 'dafeiyu.hideMentions';
  static const _lists = 'dafeiyu.lists';
  static const _history = 'dafeiyu.history';
  static const _maxEntries = 6000;

  static final revision = ValueNotifier(0);
  static Box<dynamic>? _settings;
  static late Box<dynamic> _cache;
  static String Function()? _selfId;

  static void bind({
    required Box<dynamic> settings,
    required Box<dynamic> localCache,
    required String Function() selfId,
  }) {
    _settings = settings;
    _cache = localCache;
    _selfId = selfId;
  }

  static String get selfId => _selfId?.call() ?? '0';

  // Session-only; deliberately excluded from Hive, settings export and WebDAV.
  static String apiKey = '';

  static bool get enabled =>
      _settings?.get(
        SettingBoxKey.enableDafeiyu,
        defaultValue: false,
      ) ==
      true;
  static FishMode get mode {
    final stored = _settings?.get(_mode);
    return FishMode.values.firstWhere(
      (mode) => mode.name == stored,
      orElse: () => FishMode.mark,
    );
  }

  static int get threshold {
    final stored = _settings?.get(_threshold);
    return stored is int ? stored.clamp(35, 95) : 60;
  }

  static bool get hideMentions => _settings?.get(_hideMentions) == true;

  static void toggle(bool _) => revision.value++;
  static Future<void> setMode(FishMode mode) => _set(_mode, mode.name);
  static Future<void> setThreshold(int value) => _set(_threshold, value);
  static Future<void> setHideMentions(bool value) => _set(_hideMentions, value);

  static Future<void> _set(String key, Object value) async {
    await _settings!.put(key, value);
    revision.value++;
  }

  static Map<String, Map<String, String>> get lists {
    final raw = _cache.get(_lists);
    return {
      for (final key in ['hidden', 'allowed'])
        key: {
          if (raw is Map && raw[key] is Map)
            for (final MapEntry(:key, :value) in (raw[key] as Map).entries)
              if (key is String && value is String) key: value,
        },
    };
  }

  static Future<void> setList(
    Map<String, String> entries, {
    required bool allow,
  }) async {
    final state = lists;
    final target = state[allow ? 'allowed' : 'hidden']!;
    final other = state[allow ? 'hidden' : 'allowed']!;
    for (final MapEntry(key: id, :value) in entries.entries) {
      if (id.isEmpty || id == '0') continue;
      other.remove(id);
      target
        ..remove(id)
        ..[id] = value;
    }
    while (target.length > _maxEntries) {
      target.remove(target.keys.first);
    }
    await _cache.put(_lists, state);
    revision.value++;
  }

  static Future<void> removeEntries(
    Iterable<String> ids, {
    required bool allow,
  }) async {
    final state = lists;
    final target = state[allow ? 'allowed' : 'hidden']!;
    ids.forEach(target.remove);
    await _cache.put(_lists, state);
    revision.value++;
  }

  static Map<String, List<String>> get history {
    final value = _cache.get(_history);
    if (value is! Map) return {};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: (entry.value as List)
              .whereType<String>()
              .toList(),
    };
  }

  static Future<void> recordPage(String page, Iterable<String> accounts) async {
    final history = DafeiyuPrefs.history;
    var changed = false;
    for (final id in accounts) {
      final pages = history[id] ?? const [];
      if (pages.contains(page)) continue;
      history
        ..remove(id)
        ..[id] = [page, ...pages.take(5)];
      changed = true;
    }
    if (!changed) return;
    while (history.length > _maxEntries) {
      history.remove(history.keys.first);
    }
    // History never updates the currently open page's state via a notification.
    await _cache.put(_history, history);
  }

  static Future<void> clearHistory() async {
    await _cache.delete(_history);
    revision.value++;
  }
}
