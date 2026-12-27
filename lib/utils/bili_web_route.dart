/// Pure URI rules for routing Bilibili web destinations through the built-in
/// browser. This does not grant an origin access to login credentials.
abstract final class BiliWebRoute {
  static bool isBiliHost(String host) {
    final value = host.toLowerCase();
    return (value == 'bilibili.com' || value.endsWith('.bilibili.com')) &&
        value.split('.').every((label) => label.isNotEmpty);
  }

  static bool isHttpWebUri(Uri? uri) =>
      uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;

  static bool isOfficialWebUri(Uri uri) =>
      isHttpWebUri(uri) &&
      isBiliHost(uri.host) &&
      uri.port == (uri.scheme == 'https' ? 443 : 80);

  static bool isShortLink(Uri uri) =>
      isHttpWebUri(uri) &&
      uri.port == (uri.scheme == 'https' ? 443 : 80) &&
      (uri.host == 'b23.tv' || uri.host == 'bili2233.cn');

  /// Keep the entire Toy path, including its optional index.html, query and
  /// fragment, rather than interpreting slug digits as a video ID.
  static bool isToy(Uri uri) =>
      isOfficialWebUri(uri) &&
      const {
        'www.bilibili.com',
        'bilibili.com',
        'm.bilibili.com',
      }.contains(uri.host) &&
      uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'toy' &&
      uri.pathSegments[1].isNotEmpty;

  /// Toy's official SDK supports its normal desktop web login flow, but
  /// marks login-dependent capabilities unsupported in mobile browsers.
  /// Use the existing desktop browser mode for a trusted Toy entry only.
  /// This does not identify us as the native Bilibili App or grant credentials.
  static String? webViewUaType(Uri? uri, String? explicitType) {
    if (explicitType == 'pc' || explicitType == 'mob') return explicitType;
    return uri != null && uri.scheme == 'https' && isToy(uri) ? 'pc' : null;
  }

  static bool isCreatorWeb(Uri uri) =>
      isOfficialWebUri(uri) && uri.host == 'member.bilibili.com';

  static bool preferWebView(Uri uri) => isToy(uri) || isCreatorWeb(uri);

  /// Accept only actual web URLs. The general browser deep link format already
  /// exists in BiliFox; official host/path links are mapped to the same HTTPS
  /// web resource without inventing a native endpoint or action.
  static Uri? webUriFromAppLink(Uri uri, {bool allowOfficialHostPath = false}) {
    if (uri.scheme != 'bilibili' || uri.userInfo.isNotEmpty || uri.hasPort) {
      return null;
    }
    if (uri.host == 'browser' && (uri.path.isEmpty || uri.path == '/')) {
      final url = uri.queryParameters['url'];
      final target = url == null ? null : Uri.tryParse(url);
      return isHttpWebUri(target) ? target : null;
    }
    // Public Toy destinations observed in the official Android client's
    // route registry. Preview, bind-video and redirect are deliberately not
    // translated to a public page: they have different contracts.
    if (uri.host == 'toy') {
      final segments = uri.pathSegments;
      if (segments.length != 2 ||
          !const {'detail', 'fullscreen', 'halfscreen'}.contains(segments[0]) ||
          !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(segments[1])) {
        return null;
      }
      return uri.replace(
        scheme: 'https',
        host: 'www.bilibili.com',
        pathSegments: ['toy', segments[1], 'index.html'],
      );
    }
    if (!isBiliHost(uri.host)) return null;
    final target = uri.replace(scheme: 'https');
    return (preferWebView(target) ||
            (allowOfficialHostPath && isOfficialWebUri(target)))
        ? target
        : null;
  }

  /// Resolve short-link response locations without allowing non-web schemes or
  /// embedded user info to reach the browser. Keep query/fragment verbatim.
  static Uri? redirectedWebUri(Uri source, String? location) {
    if (!isShortLink(source) || location == null || location.isEmpty) {
      return null;
    }
    final locationUri = Uri.tryParse(location);
    if (locationUri == null) return null;
    final target = source.resolveUri(locationUri);
    return isHttpWebUri(target) ? target : null;
  }
}
