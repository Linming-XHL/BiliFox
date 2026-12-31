import 'dart:convert';

import 'package:bilifox/models_new/toy/toy_detail.dart';

/// The known public Toy shell controls, not arbitrary page commands.
enum ToyShellAction { details, install }

String _scope(Uri uri) =>
    '''
  if (window !== window.top || location.origin !== ${jsonEncode(uri.origin)} ||
      location.pathname.split('/')[1] !== 'toy' ||
      location.pathname.split('/')[2] !== ${jsonEncode(uri.pathSegments[1])}) return;
''';

/// Keep the original (cross-origin) Toy iframe and its full interaction area.
/// Move the known sidebar to a bottom details panel, while only suppressing
/// buttons that BiliFox actually replaced. Unknown shells retain their rail.
String toyShellStyle(Uri uri, {required bool ready, bool fullRail = false}) {
  if (ToyWebIdentity.fromUri(uri) == null) return '';
  return '''
(function() {
  ${_scope(uri)}
  var id = 'bilifox-native-toy-actions';
  var marker = 'data-bilifox-bottom';
  var existing = document.getElementById(id);
  if (existing) existing.remove();
  if (window.__bilifoxToySidebarObserver) {
    window.__bilifoxToySidebarObserver.disconnect();
    delete window.__bilifoxToySidebarObserver;
  }
  document.getElementById('toy-shell-sidebar')?.removeAttribute(marker);
  document.querySelectorAll('#toy-shell-sidebar [data-bilifox-replaced]').forEach(function(el) { el.removeAttribute('data-bilifox-replaced'); });
  if (!$ready) return;
  var style = document.createElement('style');
  style.id = id;
  style.textContent = '#toy-shell-sidebar button.toy-rail__action[aria-label="点赞"],' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="评论"],' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="收藏"],' +
      '#toy-shell-sidebar button.toy-rail__action[aria-label="分享"],' +
      '#toy-shell-sidebar .toy-comments-host,' +
      '#toy-shell-sidebar .toy-comments-widget,' +
      '#toy-shell-sidebar .toy-comments__sort,' +
      '#toy-shell-sidebar [data-bilifox-replaced]' +
      '{display:none!important;}' +
      '#toy-shell-sidebar[data-bilifox-bottom]{position:fixed!important;inset:auto 0 0!important;width:100%!important;height:0!important;overflow:visible!important;background:transparent!important;z-index:1000;pointer-events:none!important;}' +
      '#toy-shell-sidebar[data-bilifox-bottom] > .toy-sidebar-root{height:0!important;width:100%!important;background:transparent!important;overflow:visible!important;pointer-events:none!important;}' +
      '#toy-shell-sidebar[data-bilifox-bottom] .toy-rail,#toy-shell-sidebar[data-bilifox-bottom] .toy-rail__mine-menu{display:none!important;}' +
      '#toy-shell-sidebar[data-bilifox-bottom] .toy-panel{position:absolute!important;bottom:0!important;left:0!important;width:100%!important;height:min(72vh,720px)!important;border-radius:16px 16px 0 0;margin:0!important;flex:none!important;pointer-events:auto!important;}' +
      '#toy-shell-sidebar[data-bilifox-bottom] .toy-sheet{position:fixed!important;inset:0!important;pointer-events:auto!important;}';
  (document.head || document.documentElement).appendChild(style);
  var accepted = new Set(['展开详情','进入作者空间','关注','点赞','评论','收藏','分享','Toy广场','我收藏的','近期玩过','我创作的','我的','添加到桌面']);
  function reconcile() {
    if (location.origin !== ${jsonEncode(uri.origin)} ||
        location.pathname.split('/')[1] !== 'toy' ||
        location.pathname.split('/')[2] !== ${jsonEncode(uri.pathSegments[1])}) {
      style.remove();
      document.getElementById('toy-shell-sidebar')?.removeAttribute(marker);
      document.querySelectorAll('#toy-shell-sidebar [data-bilifox-replaced]').forEach(function(el) { el.removeAttribute('data-bilifox-replaced'); });
      window.__bilifoxToySidebarObserver?.disconnect();
      return;
    }
    var sidebar = document.getElementById('toy-shell-sidebar');
    if (!sidebar) return;
    var rail = sidebar.querySelector(':scope > .toy-sidebar-root > .toy-rail');
    var panel = sidebar.querySelector(':scope > .toy-sidebar-root > .toy-panel');
    var controls = rail ? Array.from(rail.querySelectorAll('button,a[href],[role="button"],[role="menuitem"]')) : [];
    var known = $fullRail && panel && controls.length > 0 &&
        !!rail.querySelector('button[aria-label="展开详情"]') &&
        controls.every(function(el) {
          if (accepted.has(el.getAttribute('aria-label'))) return true;
          return el.matches('button.toy-rail__mine-row[role=menuitem]') &&
              ['我收藏的','近期玩过','我创作的'].includes(el.textContent.trim());
        });
    if (known) {
      if (!sidebar.hasAttribute(marker)) sidebar.setAttribute(marker, '1');
    } else if (sidebar.hasAttribute(marker)) {
      sidebar.removeAttribute(marker);
    }
    // The current official panel action buttons have no semantic labels.
    // Mark only the observed public icon paths; an unknown icon stays visible.
    // Prefixes are extracted from the four official 24px SVG default paths.
    var iconPrefixes = ['M20.31867.25267L15.767657.25267',
        'M210.5C26.081725.581722.5', 'M10.430752.73405C11.072651.43337',
        'M10.253.82755C10.252.56388'];
    sidebar.querySelectorAll('.toy-panel .toy-actions > button.toy-actions__btn[type="button"]').forEach(function(button) {
      var paths = button.querySelectorAll('svg path');
      var d = paths.length === 1 ? (paths[0].getAttribute('d') || '').replaceAll(/[,\\s]/g,'') : '';
      if (iconPrefixes.some(function(prefix) { return d.startsWith(prefix); })) {
        button.setAttribute('data-bilifox-replaced','1');
      } else {
        button.removeAttribute('data-bilifox-replaced');
      }
    });
    if (known) {
      sidebar.querySelectorAll('.toy-panel .toy-author button.toy-btn').forEach(function(button) {
        var label = button.textContent.trim();
        if (label === '关注' || label === '已关注') button.setAttribute('data-bilifox-replaced','1');
      });
    } else {
      sidebar.querySelectorAll('.toy-panel .toy-author button.toy-btn[data-bilifox-replaced]').forEach(function(button) { button.removeAttribute('data-bilifox-replaced'); });
    }
    sidebar.querySelectorAll('.toy-tabs__item').forEach(function(tab) {
      if (tab.textContent.trim().startsWith('评论')) tab.setAttribute('data-bilifox-replaced','1');
      else tab.removeAttribute('data-bilifox-replaced');
    });
    var active = sidebar.querySelector('.toy-tabs__item.is-active');
    if (!active || !active.textContent.trim().startsWith('评论')) return;
    var related = Array.from(sidebar.querySelectorAll('.toy-tabs__item'))
      .find(function(item) { return item.textContent.trim() === '相关'; });
    if (related) related.click();
  }
  window.__bilifoxToySidebarObserver = new MutationObserver(reconcile);
  window.__bilifoxToySidebarObserver.observe(document.documentElement, {childList:true,subtree:true,attributes:true,attributeFilter:['class','aria-label','d']});
  reconcile();
})();
''';
}

/// Invoke only the exact, known top-level Toy controls after a native tap.
/// No user data or credentials are read and the iframe is never accessed.
String toyShellAction(Uri uri, ToyShellAction action) {
  if (ToyWebIdentity.fromUri(uri) == null) return '';
  final script = switch (action) {
    ToyShellAction.details =>
      '''
      var panel = sidebar.querySelector(':scope > .toy-sidebar-root > .toy-panel');
      var selector = panel && getComputedStyle(panel).display !== 'none'
        ? '.toy-panel .toy-panel__head button[aria-label="收起"]'
        : '.toy-rail button[aria-label="展开详情"]';
      var matches = sidebar.querySelectorAll(selector);
      if (matches.length === 1) matches[0].click();
''',
    ToyShellAction.install =>
      '''
      var matches = sidebar.querySelectorAll('.toy-rail button[aria-label="添加到桌面"]');
      if (matches.length === 1) matches[0].click();
''',
  };
  return '''
(function() {
  ${_scope(uri)}
  var sidebar = document.getElementById('toy-shell-sidebar');
  if (!sidebar) return;
  $script
})();
''';
}
