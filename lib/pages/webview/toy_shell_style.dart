import 'dart:convert';

import 'package:bilifox/utils/bili_web_route.dart';

/// Hide only the stock actions that the native bar replaces. The Toy iframe,
/// related items, author, follow, login and other sidebar features remain in
/// the official web shell. No data or credentials are read from the page.
String toyShellStyle(Uri uri, {required bool ready}) {
  if (uri.scheme != 'https' || !BiliWebRoute.isToy(uri)) return '';
  final origin = jsonEncode(uri.origin);
  final slug = jsonEncode(uri.pathSegments[1]);
  return '''
(function() {
  if (location.origin !== $origin || location.pathname.split('/')[1] !== 'toy' ||
      location.pathname.split('/')[2] !== $slug) return;
  var id = 'bilifox-native-toy-actions';
  var existing = document.getElementById(id);
  if (existing) existing.remove();
  if (window.__bilifoxToySidebarObserver) {
    window.__bilifoxToySidebarObserver.disconnect();
    delete window.__bilifoxToySidebarObserver;
  }
  if (!$ready) return;
  var style = document.createElement('style');
  style.id = id;
  style.textContent = '#toy-shell-sidebar .toy-actions,' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="点赞"],' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="评论"],' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="收藏"],' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="分享"],' +
      '#toy-shell-sidebar .toy-comments-host,' +
      '#toy-shell-sidebar .toy-comments-widget,' +
      '#toy-shell-sidebar .toy-comments__sort,' +
      '#toy-shell-sidebar .toy-tabs__item:has(.toy-tabs__count)' +
      '{display:none!important;}';
  (document.head || document.documentElement).appendChild(style);
  function keepRelatedVisible() {
    if (location.origin !== $origin || location.pathname.split('/')[2] !== $slug) {
      style.remove();
      window.__bilifoxToySidebarObserver?.disconnect();
      return;
    }
    var sidebar = document.getElementById('toy-shell-sidebar');
    if (!sidebar) return;
    var active = sidebar.querySelector('.toy-tabs__item.is-active');
    if (!active || !active.textContent.trim().startsWith('评论')) return;
    var related = Array.from(sidebar.querySelectorAll('.toy-tabs__item'))
      .find(function(item) { return item.textContent.trim() === '相关'; });
    if (related) related.click();
  }
  window.__bilifoxToySidebarObserver = new MutationObserver(keepRelatedVisible);
  window.__bilifoxToySidebarObserver.observe(document.documentElement, {childList:true,subtree:true,attributes:true,attributeFilter:['class']});
  keepRelatedVisible();
})();
''';
}
