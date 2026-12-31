import 'package:bilifox/plugin/pl_player/utils/mpv_tls_options.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('io.github.linming_xhl.bilifox/mpv_trust');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'Android TLS uses platform trusted CA bundle with verification enabled',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'exportTrustStore');
        return '/private/cache/mpv-ca-abc.pem';
      });
      expect(await MpvTlsOptions.androidOptions(), {
        'tls-verify': 'yes',
        'tls-ca-file': '/private/cache/mpv-ca-abc.pem',
      });
    },
  );

  test('trust export failure never disables TLS verification', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'TRUST_STORE');
    });
    expect(await MpvTlsOptions.androidOptions(), {'tls-verify': 'yes'});
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await MpvTlsOptions.androidOptions(), {'tls-verify': 'yes'});
  });
}
