import 'dart:convert';

import 'package:bilifox/models_new/toy/toy_detail.dart';
import 'package:bilifox/utils/bili_web_route.dart';

/// The official shell embeds user-authored content on these separate origins.
/// A message is only a request to show a confirmation, never authorization.
abstract final class ToyFrameNavigation {
  static const messagePrefix = 'bilifoxToyNavigate:';
  static const contentHosts = {'www.bilibilitoy.com', 'www.bebox.net'};

  static Uri? targetFromMessage(String message, {required Uri? shell}) {
    if (ToyWebIdentity.fromUri(shell) == null ||
        !message.startsWith(messagePrefix) ||
        message.length > 8192) {
      return null;
    }
    try {
      final data = jsonDecode(message.substring(messagePrefix.length));
      if (data is! Map ||
          data['source'] is! String ||
          data['target'] is! String) {
        return null;
      }
      final source = Uri.tryParse(data['source'] as String);
      if (source == null ||
          source.scheme != 'https' ||
          source.userInfo.isNotEmpty ||
          source.port != 443 ||
          !contentHosts.contains(source.host)) {
        return null;
      }
      final target = Uri.tryParse(data['target'] as String);
      if (target == null || target.userInfo.isNotEmpty) return null;
      if (BiliWebRoute.isHttpWebUri(target)) return target;
      if (target.scheme == 'bilibili' &&
          !target.hasPort &&
          target.host.isNotEmpty) {
        return target;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}

/// Keep the official iframe sandbox intact. Only a real click or a popup
/// request during a user activation is forwarded to the managed browser.
/// Ordinary same-frame HTML links and anchors keep their browser semantics.
/// No page credentials, account APIs, SDK emulation or sandbox changes.
const toyFrameNavigationScript = r'''
(function() {
  'use strict';
  var shellHosts = ['https://www.bilibili.com','https://bilibili.com','https://m.bilibili.com'];
  var contentOrigins = ['https://www.bilibilitoy.com','https://www.bebox.net'];
  var ns = 'bilifox-toy-navigation-v1';
  var prefix = 'bilifoxToyNavigate:';
  function isShell() {
    return shellHosts.includes(location.origin) &&
        /^\/toy\/[A-Za-z0-9_-]+(?:\/[A-Za-z0-9_-]+\.html|\/)?$/.test(location.pathname);
  }
  if (window === window.top) {
    if (!isShell()) return;
    if (window.__bilifoxToyNavigationShell) return;
    window.__bilifoxToyNavigationShell = true;
    window.addEventListener('message', function(event) {
      var d = event.data;
      if (!isShell() || !d || d.ns !== ns ||
          !contentOrigins.includes(event.origin)) return;
      var frame = document.querySelector('.toy-shell-stage > iframe');
      if (!frame || event.source !== frame.contentWindow) return;
      var src = new URL(frame.src, location.href);
      if (src.origin !== event.origin) return;
      if (d.type === 'ready') {
        event.source.postMessage({ns:ns,type:'enable'},event.origin);
        return;
      }
      if (d.type !== 'navigate' || typeof d.target !== 'string' ||
          d.target.length > 4096) return;
      var message = prefix + JSON.stringify({source:event.origin,target:d.target});
      if (window.BiliFox && typeof window.BiliFox.postMessage === 'function') {
        window.BiliFox.postMessage(message);
      } else if (window.flutter_inappwebview &&
          typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('toyFrameNavigate',message);
      }
    });
    return;
  }
  if (window.parent !== window.top || !contentOrigins.includes(location.origin) ||
      window.__bilifoxToyNavigationContent) return;
  // The native handler still checks the current top-level Toy page. A frame
  // outside a recognized shell cannot trigger any automatic navigation.
  window.__bilifoxToyNavigationContent = true;
  var shellOrigin = null;
  window.addEventListener('message',function(event) {
    if (event.source === window.parent && shellHosts.includes(event.origin) &&
        event.data && event.data.ns === ns && event.data.type === 'enable') {
      shellOrigin = event.origin;
    }
  });
  // A direct child of an ordinary web page must retain its original link
  // and window.open behavior. Activate only after the verified shell replies.
  for (var origin of shellHosts)
    window.parent.postMessage({ns:ns,type:'ready'},origin);
  function resolved(value) {
    try {
      if (typeof value !== 'string' || !value.trim() || value.length > 4096) return null;
      var u = new URL(value, document.baseURI);
      if (!['http:','https:','bilibili:'].includes(u.protocol) ||
          !u.hostname || u.username || u.password) return null;
      return u;
    } catch (_) { return null; }
  }
  function forward(u) {
    window.parent.postMessage({ns:ns,type:'navigate',target:u.href},shellOrigin);
  }
  function needsHandoff(u, target) {
    var name = (target || '_self').toLowerCase();
    return name !== '_self' || u.origin !== location.origin;
  }
  // Preserve same-origin _self links, hash routing, downloads and form
  // submissions. A genuine click to another site or a new target gets a
  // native confirmation rather than being blocked by the iframe sandbox.
  var lastTrustedActivation = -Infinity;
  window.addEventListener('click',function(e) {
    if (e.isTrusted) lastTrustedActivation = Date.now();
  },true);
  window.addEventListener('keydown',function(e) {
    if (e.isTrusted && (e.key === 'Enter' || e.key === ' '))
      lastTrustedActivation = Date.now();
  },true);
  window.addEventListener('click', function(e) {
    if (!shellOrigin || !e.isTrusted || e.defaultPrevented || e.button !== 0) return;
    var a = e.target && e.target.closest && e.target.closest('a[href],area[href]');
    if (!a || a.hasAttribute('download')) return;
    var u = resolved(a.getAttribute('href'));
    var base = document.querySelector('base[target]');
    var target = a.getAttribute('target') || (base && base.getAttribute('target'));
    if (!u || !needsHandoff(u,target)) return;
    e.preventDefault();
    forward(u);
  }, false);
  var originalOpen = window.open;
  window.open = function(url,target,features) {
    var u = resolved(url);
    var name = target || '_blank';
    var activated = navigator.userActivation ? navigator.userActivation.isActive
      : Date.now() - lastTrustedActivation < 1000;
    if (!shellOrigin || !u || !needsHandoff(u,name) || !activated) {
      return originalOpen.apply(this,arguments);
    }
    forward(u);
    // This is a confirmed-navigation request, not a scriptable popup. Return
    // a non-null opaque handle so a Toy that falls back to assigning the
    // iframe location on a blocked popup does not destroy its current page.
    return Object.freeze({closed:false});
  };
})();
''';
