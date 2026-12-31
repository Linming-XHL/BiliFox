import 'dart:ffi';

import '../../lib/utils/linux_mpv_library.dart';

void check(bool condition, String description) {
  if (!condition) throw StateError(description);
  print('PASS: $description');
}

void main(List<String> args) {
  final mode = args[0];
  final fixtures = args[1];
  final good = '$fixtures/libmpv.so.2.9.0';
  final bad = '$fixtures/libmpv.so.99.0';
  final missingApi = '$fixtures/libmpv.so.2.10.0';
  final custom = '$fixtures/libmpv-custom.so';

  String resolve({
    Map<String, String> environment = const {},
    List<String> names = const [],
    List<String> cache = const [],
    List<String> directories = const [],
  }) => LinuxMpvLibrary.resolve(
    environment: environment,
    loaderNames: names,
    cachedPaths: cache,
    systemDirectories: directories,
  );

  switch (mode) {
    case 'fallback':
      final paths = LinuxMpvLibrary.installedPaths([fixtures]).toList();
      check(
        paths.indexOf(missingApi) < paths.indexOf(good) &&
            !paths.contains(custom),
        'numeric version order and strict filename pattern',
      );
      check(
        resolve(directories: [fixtures]) == good,
        'fully versioned filename without symlink, reject incompatible/missing API',
      );
    case 'override':
      check(
        resolve(environment: {'LIBMPV_LIBRARY_PATH': custom}, names: [good]) ==
            custom,
        'explicit ABI-compatible path takes precedence',
      );
    case 'cache':
      final paths = LinuxMpvLibrary.parseLoaderCache('''
  libmpv.so.99 (libc6,x86-64) => $bad
  libunrelated.so (libc6,x86-64) => $good
  libmpv.so.2 (libc6,x86-64) => relative/libmpv.so.2
  libmpv.so.2 (libc6,x86-64) => $custom
  libmpv.so.2.9.0 (libc6,x86-64) => $good
''').toList();
      check(
        paths.length == 2 && paths.first == bad && paths.last == good,
        'ldconfig parser accepts only absolute libmpv filenames',
      );
      check(resolve(cache: paths) == good, 'loader cache fallback');
    case 'standard':
      check(
        resolve(names: ['libmpv.so.2'], directories: [fixtures]) ==
            'libmpv.so.2',
        'native loader name takes precedence over directory discovery',
      );
    case 'reject':
      var rejected = false;
      try {
        resolve(names: [bad, missingApi]);
      } on StateError catch (error) {
        rejected =
            error.toString().contains('client API major 99') &&
            error.toString().contains('mpv_render_context_update');
      }
      check(rejected, 'incompatible libraries rejected with useful diagnostic');
    default:
      throw ArgumentError(mode);
  }
  if (mode != 'reject') {
    final selected = LinuxMpvLibrary.resolve();
    final library = DynamicLibrary.open(selected);
    final version = library
        .lookupFunction<UnsignedLong Function(), int Function()>(
          'mpv_client_api_version',
        )();
    check(
      version >> 16 == 2,
      'selected libmpv is loaded and remains ABI major 2',
    );
  }
}
