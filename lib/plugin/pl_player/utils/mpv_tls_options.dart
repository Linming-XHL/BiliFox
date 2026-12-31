import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

/// mpv 0.42 enables TLS verification by default. The Android FFmpeg mbedTLS
/// backend needs an explicit CA file; use the Android trust manager's roots,
/// never a disabled verification flag or a hard-coded CA list.
abstract final class MpvTlsOptions {
  static const _channel = MethodChannel(
    'io.github.linming_xhl.bilifox/mpv_trust',
  );

  static Future<Map<String, String>> load() async =>
      Platform.isAndroid ? androidOptions() : const {};

  static Future<Map<String, String>> androidOptions() async {
    try {
      final path = await _channel.invokeMethod<String>('exportTrustStore');
      if (path != null && path.isNotEmpty) {
        return {'tls-verify': 'yes', 'tls-ca-file': path};
      }
    } catch (error) {
      debugPrint('mpv Android trust bundle unavailable: ${error.runtimeType}');
    }
    // Fail closed for HTTPS if the trust bundle cannot be exported, while
    // leaving local playback usable. Never weaken certificate verification.
    return const {'tls-verify': 'yes'};
  }
}
