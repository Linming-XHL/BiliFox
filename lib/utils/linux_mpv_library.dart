// The native renderer must use the same libmpv as the Dart bindings. Keep this
// resolver Linux-only; other platforms retain media-kit's existing setup.
import 'dart:ffi';
import 'dart:io';

abstract final class LinuxMpvLibrary {
  static const _loaderNames = ['libmpv.so', 'libmpv.so.2', 'libmpv.so.1'];
  static final _name = RegExp(r'^libmpv\.so(?:\.\d+)*$');
  static final _multiarch = RegExp(
    r'^[a-zA-Z0-9_]+-linux-(?:gnu|musl)(?:eabi(?:hf)?)?$',
  );
  static const _systemDirectories = [
    '/usr/lib',
    '/usr/lib64',
    '/lib',
    '/lib64',
    '/usr/local/lib',
    '/usr/local/lib64',
  ];

  // ABI-major 2 is the interface used by our generated Dart bindings and
  // current renderer headers. Probe all functions the C++ renderer needs
  // before admitting a library, not just the filename.
  static const _requiredSymbols = [
    'mpv_create',
    'mpv_initialize',
    'mpv_terminate_destroy',
    'mpv_wait_event',
    'mpv_set_wakeup_callback',
    'mpv_get_property',
    'mpv_free_node_contents',
    'mpv_set_option_string',
    'mpv_render_context_create',
    'mpv_render_context_free',
    'mpv_render_context_render',
    'mpv_render_context_set_update_callback',
    'mpv_render_context_update',
  ];

  // Keep the selected library loaded for the process lifetime. MediaKit and
  // the C++ renderer open the same name; the latter verifies symbol identity.
  static DynamicLibrary? _selected;
  static String? _selectedPath;

  static String resolve({
    Map<String, String>? environment,
    Iterable<String>? loaderNames,
    Iterable<String>? cachedPaths,
    Iterable<String>? systemDirectories,
  }) {
    if (_selected != null && _selectedPath != null) return _selectedPath!;
    final failures = <String>[];
    final tried = <String>{};

    String? tryPaths(Iterable<String> candidates) {
      for (final candidate in candidates) {
        if (candidate.isEmpty || !tried.add(candidate)) continue;
        DynamicLibrary? library;
        try {
          library = DynamicLibrary.open(candidate);
          final version = library
              .lookupFunction<UnsignedLong Function(), int Function()>(
                'mpv_client_api_version',
              )();
          if (version >> 16 != 2) {
            throw StateError('incompatible client API major ${version >> 16}');
          }
          for (final symbol in _requiredSymbols) {
            if (!library.providesSymbol(symbol)) {
              throw StateError('missing API symbol $symbol');
            }
          }
          _selected = library;
          return _selectedPath = candidate;
        } catch (error) {
          library?.close();
          failures.add('$candidate: $error');
        }
      }
      return null;
    }

    // Preserve media-kit's precedence: explicit user override, then standard
    // loader names. This respects the system loader's own configuration.
    final override =
        (environment ?? Platform.environment)['LIBMPV_LIBRARY_PATH'];
    final explicit = override == null ? null : tryPaths([override]);
    if (explicit != null) return explicit;
    final standard = tryPaths(loaderNames ?? _loaderNames);
    if (standard != null) return standard;
    // The system's own loader cache may list fully versioned names that do not
    // have a conventional symlink. No shell, PATH lookup or global disk scan.
    final cached = tryPaths(cachedPaths ?? _cachedPaths());
    if (cached != null) return cached;
    final installed = tryPaths(
      installedPaths(systemDirectories ?? _systemDirectories),
    );
    if (installed != null) return installed;
    throw StateError(
      'Cannot find a compatible system libmpv (client API major 2). '
      'Install your distribution\'s libmpv package or set '
      'LIBMPV_LIBRARY_PATH to an ABI-compatible shared library.\n'
      '${failures.join('\n')}',
    );
  }

  static Iterable<String> _cachedPaths() sync* {
    for (final ldconfig in ['/sbin/ldconfig', '/usr/sbin/ldconfig']) {
      try {
        final result = Process.runSync(ldconfig, ['-p']);
        if (result.exitCode != 0 || result.stdout is! String) continue;
        yield* parseLoaderCache(result.stdout as String);
        return;
      } catch (_) {
        // musl systems or restricted environments may not provide ldconfig.
      }
    }
  }

  static Iterable<String> parseLoaderCache(String output) sync* {
    final linePattern = RegExp(
      r'^\s*(libmpv\.so(?:\.\d+)*)\s+\([^)]*\)\s+=>\s+(/[^\r\n]+?)\s*$',
    );
    for (final line in output.split('\n')) {
      final match = linePattern.firstMatch(line);
      if (match == null) continue;
      final path = match.group(2)!;
      if (_name.hasMatch(path.split('/').last)) yield path;
    }
  }

  static Iterable<String> installedPaths(Iterable<String> roots) sync* {
    for (final root in roots) {
      final directories = [root];
      // Only conventional one-level multiarch directories. Never inspect a
      // working directory, home directory or untrusted recursive search.
      try {
        directories.addAll(
          Directory(root)
              .listSync(followLinks: false)
              .whereType<Directory>()
              .map((entry) => entry.path)
              .where((path) => _multiarch.hasMatch(path.split('/').last)),
        );
      } on FileSystemException {
        continue;
      }
      for (final directory in directories) {
        try {
          final candidates =
              Directory(directory)
                  .listSync(followLinks: false)
                  .map((entry) => entry.path)
                  .where((path) => _name.hasMatch(path.split('/').last))
                  .toList()
                ..sort(_compareVersions);
          yield* candidates;
        } on FileSystemException {
          continue;
        }
      }
    }
  }

  static int _compareVersions(String left, String right) {
    List<int> version(String path) => path
        .split('/')
        .last
        .split('.')
        .skip(2)
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
    final a = version(left);
    final b = version(right);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final diff = (i < b.length ? b[i] : 0) - (i < a.length ? a[i] : 0);
      if (diff != 0) return diff;
    }
    return left.compareTo(right);
  }
}
