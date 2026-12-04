abstract final class BuildConfig {
  static const int versionCode = int.fromEnvironment(
    'bilifox.code',
    defaultValue: 1,
  );
  static const String versionName = String.fromEnvironment(
    'bilifox.name',
    defaultValue: 'SNAPSHOT',
  );

  static const int buildTime = int.fromEnvironment('bilifox.time');
  static const String commitHash = String.fromEnvironment(
    'bilifox.hash',
    defaultValue: 'N/A',
  );
}
