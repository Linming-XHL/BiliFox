import 'dart:io' show Cookie;

enum BiliWebAuthDecision { allow, deny, confirm }

/// Shared rules for WebView authentication. Never copy a credential into a
/// URL, JavaScript bridge, user script, request header or third-party origin.
abstract final class BiliWebAuthPolicy {
  static bool isBiliHost(String host) {
    final normalized = host.toLowerCase();
    return RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)*bilibili\.com$')
        .hasMatch(normalized);
  }

  static bool isTrustedHttps(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      uri.port == 443 &&
      isBiliHost(uri.host);

  static bool isToy(Uri uri) =>
      isTrustedHttps(uri) &&
      (uri.path == '/toy' || uri.path.startsWith('/toy/'));

  /// The documented Bilibili Open Platform web authorization page:
  /// https://bilibili.apifox.cn/doc-885676
  static bool isOAuth(Uri uri) =>
      isTrustedHttps(uri) &&
      uri.host == 'account.bilibili.com' &&
      uri.path == '/pc/account-pc/auth/oauth';

  static bool isLoginPage(Uri uri) =>
      isTrustedHttps(uri) &&
      (uri.host == 'passport.bilibili.com' ||
          uri.host == 'account.bilibili.com' ||
          uri.host == 'open.bilibili.com' ||
          uri.path.toLowerCase().contains('/oauth') ||
          uri.path.toLowerCase().contains('/login'));

  static Uri? oauthCallback(Uri uri) {
    if (!isOAuth(uri)) return null;
    if ([
      'client_id',
      'state',
      'gourl',
    ].any((name) => uri.queryParametersAll[name]?.length != 1)) {
      return null;
    }
    final client = uri.queryParameters['client_id'];
    final state = uri.queryParameters['state'];
    final callback = Uri.tryParse(uri.queryParameters['gourl'] ?? '');
    if (client == null ||
        client.isEmpty ||
        state == null ||
        state.isEmpty ||
        callback == null ||
        callback.scheme != 'https' ||
        callback.host.isEmpty ||
        callback.userInfo.isNotEmpty) {
      return null;
    }
    // The official page verifies the registered callback and permissions.
    return callback;
  }

  static BiliWebAuthDecision navigationDecision(
    Uri uri, {
    required bool mainFrame,
    required bool externalContext,
    required bool thirdPartyEnabled,
    Uri? approvedOAuth,
  }) {
    if (!mainFrame && (isOAuth(uri) || (externalContext && isLoginPage(uri)))) {
      return BiliWebAuthDecision.deny;
    }
    if (isOAuth(uri)) {
      if (!thirdPartyEnabled || oauthCallback(uri) == null) {
        return BiliWebAuthDecision.deny;
      }
      return approvedOAuth == uri
          ? BiliWebAuthDecision.allow
          : BiliWebAuthDecision.confirm;
    }
    if (externalContext &&
        isLoginPage(uri) &&
        (!thirdPartyEnabled || approvedOAuth == null)) {
      return BiliWebAuthDecision.deny;
    }
    return BiliWebAuthDecision.allow;
  }

  static const _authCookieNames = {
    'SESSDATA',
    'DedeUserID',
    'DedeUserID__ckMd5',
    'bili_jct',
    'sid',
    'bili_ticket',
    'bili_ticket_expires',
    'access_key',
    'access_token',
    'refresh_token',
  };

  static bool isAuthCookie(String name) => _authCookieNames.contains(name);

  /// The app's cookie jar only supplies .bilibili.com root cookies. Keep the
  /// original domain restriction; all synchronized cookies are Secure/Lax.
  /// SESSDATA must be inaccessible to scripts even for legacy imported jars.
  static List<Cookie> selectCookies(
    Iterable<Cookie> source, {
    required bool loggedIn,
  }) {
    return source
        .where((cookie) {
          final domain = cookie.domain?.toLowerCase();
          return (domain == 'bilibili.com' || domain == '.bilibili.com') &&
              (cookie.path == null || cookie.path == '/') &&
              cookie.value.isNotEmpty &&
              !const {
                'access_key',
                'access_token',
                'refresh_token',
              }.contains(cookie.name.toLowerCase()) &&
              (cookie.expires == null ||
                  cookie.expires!.isAfter(DateTime.now())) &&
              (loggedIn || !isAuthCookie(cookie.name));
        })
        .map((cookie) {
          return Cookie(cookie.name, cookie.value)
            ..domain = '.bilibili.com'
            ..path = '/'
            ..expires = cookie.expires
            ..secure = true
            ..httpOnly = cookie.httpOnly || cookie.name == 'SESSDATA';
        })
        .toList(growable: false);
  }
}
