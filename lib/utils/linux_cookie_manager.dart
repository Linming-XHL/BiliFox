import 'dart:io' show Cookie;

import 'package:bilifox/utils/bili_web_auth_policy.dart';
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart'
    show WebViewCookie, WebViewCookieSameSite;

abstract final class LinuxCookieManager {
  static final _manager = LinuxWebViewCookieManager(
    const LinuxWebViewCookieManagerCreationParams(),
  );

  static Future<void> setCookies(List<Cookie> cookies) async {
    for (final cookie in cookies) {
      await _manager.setCookie(
        WebViewCookie(
          name: cookie.name,
          value: cookie.value,
          domain: cookie.domain!,
          path: cookie.path ?? '/',
          expires: cookie.expires,
          isSecure: true,
          isHttpOnly: cookie.httpOnly,
          sameSite: WebViewCookieSameSite.lax,
        ),
      );
    }
  }

  static Future<void> deleteAuthCookies(Iterable<Uri> urls) async {
    final deleted = <(String, String, String)>{};
    for (final url in urls) {
      for (final cookie in await _manager.getCookies(url)) {
        if (!BiliWebAuthPolicy.isAuthCookie(cookie.name) ||
            !BiliWebAuthPolicy.isBiliHost(
              cookie.domain.replaceFirst(RegExp(r'^\.'), ''),
            )) {
          continue;
        }
        final identity = (cookie.name, cookie.domain, cookie.path);
        if (!deleted.add(identity)) continue;
        if (!await _manager.deleteCookie(
          name: cookie.name,
          domain: cookie.domain,
          path: cookie.path,
        )) {
          throw StateError('网页登录状态清理失败');
        }
      }
    }
  }

  /// Matches the original Linux cache action, which cleared all website data.
  /// Only run on an explicit user action; opening a page must not clear it.
  static Future<void> clearAllWebsiteData() async {
    final result = await LinuxWebViewDataManager(
      const LinuxWebViewDataManagerCreationParams(),
    ).clearAllWebsiteData();
    if (!result.isComplete) {
      final errors = result.failures.values.toSet().join('; ');
      throw StateError(errors.isEmpty ? '未能清理全部网站数据' : errors);
    }
  }
}
