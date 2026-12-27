import 'dart:async';
import 'dart:io' show Platform;

import 'package:bilifox/common/widgets/route_aware_mixin.dart'
    show routeObserver;
import 'package:bilifox/common/widgets/selection_text.dart';
import 'package:bilifox/http/browser_ua.dart';
import 'package:bilifox/main.dart' show webViewEnvironment;
import 'package:bilifox/models/common/webview_menu_type.dart';
import 'package:bilifox/plugin/linux_webview.dart';
import 'package:bilifox/utils/app_scheme.dart';
import 'package:bilifox/utils/bili_web_auth_policy.dart';
import 'package:bilifox/utils/bili_web_route.dart';
import 'package:bilifox/utils/extension/num_ext.dart';
import 'package:bilifox/utils/extension/string_ext.dart';
import 'package:bilifox/utils/linux_cookie_manager.dart';
import 'package:bilifox/utils/login_utils.dart';
import 'package:bilifox/utils/page_utils.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:bilifox/utils/utils.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart'
    hide WebResourceResponse;

final _prefixRegex = RegExp(r'^(?!(https?://))\S+://', caseSensitive: false);

class WebviewPage extends StatefulWidget {
  const WebviewPage({super.key, this.url, this.oid, this.title});

  // note
  final int? oid;
  final String? title;
  final String? url;

  @override
  State<WebviewPage> createState() => _WebviewPageState();
}

class _WebviewPageState extends State<WebviewPage> with RouteAware {
  late String _currentUrl;
  late String _pendingUrl;
  late final String userAgent;
  late final RxString _title;
  final RxDouble _progress = 1.0.obs;
  bool _inApp = false;
  bool _off = false;
  static const _appearanceChannel = MethodChannel(
    'io.github.linming_xhl.bilifox/webview_appearance',
  );
  Future<bool>? _initialization;
  StreamSubscription<bool>? _authSubscription;
  bool _isDark = false;
  bool _externalContext = false;
  Uri? _approvedOAuth;
  bool _authorizing = false;
  bool _authError = false;

  bool get _oauthAllowed =>
      Pref.allowThirdPartyWebAuth && _approvedOAuth != null;
  bool get _isOfficialNote {
    final uri = Uri.tryParse(_currentUrl);
    return uri != null &&
        BiliWebAuthPolicy.isTrustedHttps(uri) &&
        uri.host == 'www.bilibili.com' &&
        uri.path == '/h5/note-app';
  }

  InAppWebViewController? _webViewController;
  LinuxWebViewController? _linuxController;

  @override
  void initState() {
    super.initState();
    final parameters = Get.parameters;
    _currentUrl = (widget.url ?? parameters['url']!).http2https;
    _title = _currentUrl.obs;
    final initialUri = Uri.tryParse(_currentUrl);
    _externalContext =
        parameters['webAuthExternal'] == 'true' ||
        initialUri == null ||
        !BiliWebAuthPolicy.isTrustedHttps(initialUri);
    _authSubscription = LoginUtils.webAuthChanges.listen((success) {
      if (!mounted) return;
      if (_webViewController == null && _linuxController == null) return;
      _approvedOAuth = null;
      final uri = Uri.tryParse(_currentUrl);
      if (uri == null || !BiliWebAuthPolicy.isTrustedHttps(uri)) return;
      if (!success) {
        setState(() {
          _authError = true;
          _webViewController = null;
          _linuxController = null;
        });
        return;
      }
      if (_webViewController != null || _linuxController != null) {
        // Do not reload an in-flight authorization after an account change.
        if (BiliWebAuthPolicy.isOAuth(uri)) {
          setState(() {
            _authError = true;
            _webViewController = null;
            _linuxController = null;
          });
        } else if (Platform.isLinux) {
          unawaited(_linuxController?.reload());
        } else {
          unawaited(_webViewController?.reload());
        }
      }
    });
    userAgent = switch (BiliWebRoute.webViewUaType(
      initialUri,
      parameters['uaType'],
    )) {
      'pc' => BrowserUa.pc,
      'mob' => BrowserUa.mob,
      _ => BrowserUa.platform,
    };
    if (Get.arguments case final Map map) {
      _inApp = map['inApp'] ?? false;
      _off = map['off'] ?? false;
    }

    if (Platform.isAndroid) {
      routeObserver.subscribe(this, Get.routing.route as GetPageRoute);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_initialization == null) {
      _isDark = dark;
      _initialization = _initialize();
    } else if (_isDark != dark) {
      _isDark = dark;
      unawaited(_applyAppearance());
    }
  }

  InAppWebViewSettings get _webSettings => InAppWebViewSettings(
    clearCache: false,
    javaScriptEnabled: true,
    forceDark: _isDark ? ForceDark.ON : ForceDark.OFF,
    forceDarkStrategy: ForceDarkStrategy.WEB_THEME_DARKENING_ONLY,
    useHybridComposition: true,
    algorithmicDarkeningAllowed: false,
    thirdPartyCookiesEnabled: false,
    useShouldOverrideUrlLoading: true,
    userAgent: userAgent,
    mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
  );

  Future<void> _applyAppearance([InAppWebViewController? controller]) async {
    try {
      if (Platform.isWindows) {
        // WebView2 implements the browser's media-query override through CDP.
        await (controller ?? _webViewController)?.callDevToolsProtocolMethod(
          methodName: 'Emulation.setEmulatedMedia',
          parameters: {
            'features': [
              {
                'name': 'prefers-color-scheme',
                'value': _isDark ? 'dark' : 'light',
              },
            ],
          },
        );
      } else {
        await _appearanceChannel.invokeMethod<void>('setDark', _isDark);
        if (Platform.isAndroid) {
          await (controller ?? _webViewController)?.setSettings(
            settings: _webSettings,
          );
        }
      }
    } catch (error) {
      // Unsupported engines continue using their own system theme.
      if (kDebugMode)
        debugPrint('WebView appearance unavailable: ${error.runtimeType}');
    }
  }

  Future<bool> _initialize() async {
    await _applyAppearance();
    final uri = Uri.tryParse(_currentUrl);
    if (!mounted || uri == null) return false;
    _pendingUrl = uri.toString();
    // Initial authorization can open a modal; wait until the first frame
    // rather than attempting to push a route while building this page.
    if (BiliWebAuthPolicy.isOAuth(uri)) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return false;
    }
    return _allowNavigation(uri, initial: true);
  }

  Future<bool> _allowNavigation(
    Uri uri, {
    bool initial = false,
    bool mainFrame = true,
  }) async {
    final trusted = BiliWebAuthPolicy.isTrustedHttps(uri);
    final decision = BiliWebAuthPolicy.navigationDecision(
      uri,
      mainFrame: mainFrame,
      externalContext: _externalContext,
      thirdPartyEnabled: Pref.allowThirdPartyWebAuth,
      approvedOAuth: _approvedOAuth,
    );
    if (decision == BiliWebAuthDecision.deny) {
      if (mainFrame) SmartDialog.showToast('第三方网页登录联动已关闭或授权链接无效');
      return false;
    }
    if (!mainFrame) return true;

    if (decision == BiliWebAuthDecision.confirm) {
      if (_authorizing) return false;
      final callback = BiliWebAuthPolicy.oauthCallback(uri)!;
      _authorizing = true;
      try {
        if (!mounted) return false;
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('第三方网页登录授权'),
            content: Text(
              '允许打开 B 站官方授权页面？授权完成后将返回 ${callback.host}。请在官方页面核对所请求的权限；BiliFox 不会向第三方网站提供账号凭证。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('打开授权页'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted || !Pref.allowThirdPartyWebAuth) {
          return false;
        }
        if (!await LoginUtils.setWebCookie()) {
          _approvedOAuth = null;
          SmartDialog.showToast('网页登录状态同步失败');
          return false;
        }
        if (!mounted || !Pref.allowThirdPartyWebAuth) return false;
        _approvedOAuth = uri;
      } finally {
        _authorizing = false;
      }
    }
    if (trusted && (initial || _externalContext)) {
      if (!await LoginUtils.setWebCookie()) {
        SmartDialog.showToast('网页登录状态同步失败，请重试');
        return false;
      }
    }
    if (!trusted &&
        uri.scheme != 'bilibili' &&
        uri.toString() != 'about:blank') {
      _externalContext = true;
      _approvedOAuth = null;
    }
    return mounted;
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    if (Platform.isAndroid) routeObserver.unsubscribe(this);
    _linuxController = null;
    _webViewController = null;
    super.dispose();
  }

  bool _isPop = false;
  @override
  void didPop() {
    setState(() {
      _webViewController = null;
      _isPop = true;
    });
    super.didPop();
  }

  List<Widget> get _actions {
    return [
      PopupMenuButton<WebviewMenuItem>(
        onSelected: _handleMenuItem,
        itemBuilder: (context) => <PopupMenuEntry<WebviewMenuItem>>[
          ...WebviewMenuItem.values
              .take(WebviewMenuItem.values.length - 1)
              .map(
                (item) => PopupMenuItem(value: item, child: Text(item.title)),
              ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: WebviewMenuItem.goBack,
            child: Text(
              WebviewMenuItem.goBack.title,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> get _linuxActions => [
    _LinuxContextMenuButton(onSelected: _handleMenuItem),
  ];

  Future<void> _handleMenuItem(WebviewMenuItem item) async {
    switch (item) {
      case WebviewMenuItem.refresh:
        if (Platform.isLinux) {
          _linuxController?.reload();
        } else {
          _webViewController?.reload();
        }
        break;
      case WebviewMenuItem.copy:
        if (Platform.isLinux) {
          Utils.copyText(_currentUrl);
        } else {
          WebUri? uri = await _webViewController?.getUrl();
          if (uri != null) {
            Utils.copyText(uri.toString());
          }
        }
        break;
      case WebviewMenuItem.openInBrowser:
        if (Platform.isLinux) {
          PageUtils.launchURL(_currentUrl);
        } else {
          WebUri? uri = await _webViewController?.getUrl();
          if (uri != null) {
            PageUtils.launchURL(uri.toString());
          }
        }
        break;
      case WebviewMenuItem.clearCache:
        try {
          if (Platform.isLinux) {
            await LinuxCookieManager.clearAllWebsiteData();
            _linuxController?.reload();
            SmartDialog.showToast('已清理缓存并刷新', alignment: Alignment.topCenter);
          } else {
            await InAppWebViewController.clearAllCache();
            await _webViewController?.clearHistory();
            SmartDialog.showToast('已清理');
          }
        } catch (e) {
          SmartDialog.showToast(e.toString());
        }
        break;
      case WebviewMenuItem.goBack:
        if (Platform.isLinux) {
          if (await _linuxController?.canGoBack() == true) {
            await _linuxController?.goBack();
          } else {
            Get.back();
          }
        } else {
          if (await _webViewController?.canGoBack() == true) {
            _webViewController?.goBack();
          } else {
            Get.back();
          }
        }
        break;
      case WebviewMenuItem.resetCookie:
        final uri = Uri.tryParse(_currentUrl);
        if (uri == null || !BiliWebAuthPolicy.isTrustedHttps(uri)) {
          SmartDialog.showToast('仅 B 站官方网页支持同步登录状态');
          break;
        }
        if (_externalContext &&
            BiliWebAuthPolicy.isLoginPage(uri) &&
            !_oauthAllowed) {
          SmartDialog.showToast('请通过 B 站官方授权页面登录');
          break;
        }
        if (!await LoginUtils.setWebCookie()) {
          SmartDialog.showToast('网页登录状态同步失败');
          break;
        }
        if (Platform.isLinux) {
          await _linuxController?.reload();
        } else {
          await _webViewController?.reload();
        }
        SmartDialog.showToast('已同步登录状态，正在刷新网页');
        break;
    }
  }

  List<WebViewUserScript> _getLinuxUserScripts() {
    return [
      if (_isOfficialNote)
        const WebViewUserScript(
          source: """
if (location.origin === 'https://www.bilibili.com' && location.pathname === '/h5/note-app') {
document.addEventListener('click', function(e) {
  var finishBtn = e.target && e.target.closest ? e.target.closest('.finish-btn') : null;
  if (finishBtn) {
    window.BiliFox.postMessage('finishButtonClicked');
    return;
  }
  var infoBar = e.target && e.target.closest ? e.target.closest('.info-bar') : null;
  if (infoBar) {
    window.BiliFox.postMessage('infoBarClicked');
    return;
  }
}, true);
}
""",
          forMainFrameOnly: true,
        ),
      if (_currentUrl.startsWith('https://live.bilibili.com'))
        const WebViewUserScript(
          source: """
(function() {
  if (location.origin !== 'https://live.bilibili.com') return;
  function injectStyle() {
    if (document.getElementById('pili-live-style')) return;
    var s = document.createElement('style');
    s.id = 'pili-live-style';
    s.textContent = 'div.open-app-btn.bili-btn-warp {display:none !important;} #app__display-area > div.control-panel {display:none !important;}';
    (document.head || document.documentElement).appendChild(s);
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', injectStyle);
  } else {
    injectStyle();
  }
})();
""",
          forMainFrameOnly: true,
        ),
    ];
  }

  Widget _webBody(Widget Function() buildWeb) => FutureBuilder<bool>(
    future: _initialization,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.data != true || _authError) {
        return Center(
          child: FilledButton(
            onPressed: () => setState(() {
              _authError = false;
              _initialization = _initialize();
            }),
            child: const Text('重新尝试打开网页'),
          ),
        );
      }
      return buildWeb();
    },
  );

  Widget _buildLinuxView(BuildContext context) {
    return Scaffold(
      appBar: widget.url != null
          ? null
          : AppBar(
              title: Obx(
                () => Text(
                  _title.value.isNotEmpty ? _title.value : _currentUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: Size.zero,
                child: Obx(
                  () => _progress.value < 1
                      ? LinearProgressIndicator(value: _progress.value)
                      : const SizedBox.shrink(),
                ),
              ),
              actions: _linuxActions,
            ),
      body: _webBody(
        () => LinuxWebview(
          initialUrl: _pendingUrl,
          userAgent: userAgent,
          userScripts: _getLinuxUserScripts(),
          onWebViewCreated: (ctr) {
            _linuxController = ctr;
          },
          onUrlChanged: (u) {
            final previousUrl = _currentUrl;
            if (u == 'about:blank') return;
            _currentUrl = u;
            final uri = Uri.tryParse(u);
            if (uri != null &&
                (uri.scheme == 'http' || uri.scheme == 'https') &&
                !BiliWebAuthPolicy.isTrustedHttps(uri)) {
              _externalContext = true;
              _approvedOAuth = null;
            }
            if (_title.value.isEmpty || _title.value == previousUrl) {
              _title.value = u;
            }
          },
          onTitleChanged: (t) {
            _title.value = t;
          },
          onProgress: (p) {
            _progress.value = p;
          },
          onWebMessageReceived: (msg) {
            if (!_isOfficialNote) return;
            final msgStr = msg.toString();
            if (msgStr == 'finishButtonClicked') {
              if (mounted) Get.back();
            } else if (msgStr == 'infoBarClicked') {
              final uri = Uri.tryParse(_currentUrl);
              final targetOid =
                  uri?.queryParameters['oid'] ?? widget.oid?.toString();
              if (targetOid != null) {
                BiliFoxScheme.videoPush(int.parse(targetOid), null);
              }
            }
          },
          onNavigationRequest: (request) async {
            final url = request.url;
            final uri = Uri.tryParse(url);
            if (uri == null) return NavigationDecision.prevent;
            if (!await _allowNavigation(uri, mainFrame: request.isMainFrame)) {
              return NavigationDecision.prevent;
            }
            if (!request.isMainFrame ||
                const {
                  'http',
                  'https',
                  'about',
                  'data',
                  'blob',
                }.contains(uri.scheme)) {
              return NavigationDecision.navigate;
            }
            if (!_inApp) {
              final handled = await BiliFoxScheme.routePush(
                uri,
                selfHandle: true,
                off: _off,
                parameters: _externalContext
                    ? {'webAuthExternal': 'true'}
                    : null,
              );
              if (handled) return NavigationDecision.prevent;
            }
            if (mounted) PageUtils.launchURL(url);
            return NavigationDecision.prevent;
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isLinux) {
      return _buildLinuxView(context);
    }
    return Scaffold(
      appBar: widget.url != null
          ? null
          : AppBar(
              title: Obx(
                () => Text(
                  _title.value.isNotEmpty ? _title.value : _currentUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: Size.zero,
                child: Obx(
                  () => _progress.value < 1
                      ? LinearProgressIndicator(value: _progress.value)
                      : const SizedBox.shrink(),
                ),
              ),
              actions: _isPop ? null : _actions,
            ),
      body: _isPop
          ? null
          : _webBody(
              () => SafeArea(
                child: InAppWebView(
                  webViewEnvironment: webViewEnvironment,
                  initialSettings: _webSettings,
                  onWebViewCreated: (InAppWebViewController controller) async {
                    _webViewController = controller
                      ..addJavaScriptHandler(
                        handlerName: 'finishButtonClicked',
                        callback: (args) {
                          if (mounted && _isOfficialNote) Get.back();
                        },
                      )
                      ..addJavaScriptHandler(
                        handlerName: 'infoBarClicked',
                        callback: (args) async {
                          if (!_isOfficialNote) return;
                          WebUri? uri = await controller.getUrl();
                          if (uri != null) {
                            String? oid = uri.queryParameters['oid'];
                            if (oid != null) {
                              BiliFoxScheme.videoPush(int.parse(oid), null);
                            }
                          }
                        },
                      );
                    await _applyAppearance(controller);
                    if (!mounted) return;
                    await controller.loadUrl(
                      urlRequest: URLRequest(url: WebUri(_pendingUrl)),
                    );
                  },
                  onProgressChanged: (controller, progress) {
                    _progress.value = progress / 100;
                  },
                  onTitleChanged: (controller, title) {
                    _title.value = title ?? '';
                  },
                  onCloseWindow: (controller) => Get.back(),
                  onLoadStart: (controller, uri) {
                    if (uri != null && uri.toString() != 'about:blank') {
                      _currentUrl = uri.toString();
                      final target = uri.uriValue;
                      if ((target.scheme == 'http' ||
                              target.scheme == 'https') &&
                          !BiliWebAuthPolicy.isTrustedHttps(target)) {
                        _externalContext = true;
                        _approvedOAuth = null;
                      }
                    }
                  },
                  onLoadStop: (controller, uri) {
                    final url = uri?.toString() ?? _currentUrl;
                    if (url == 'about:blank') return;
                    _currentUrl = url;
                    if (_isOfficialNote) {
                      controller
                        ..evaluateJavascript(
                          source: """
document.querySelector('.finish-btn').addEventListener('click', function() {
    window.flutter_inappwebview.callHandler('finishButtonClicked');
});
""",
                        )
                        ..evaluateJavascript(
                          source: """
document.querySelector('.info-bar').addEventListener('click', function() {
    window.flutter_inappwebview.callHandler('infoBarClicked');
});
""",
                        );
                    } else if (url.startsWith('https://live.bilibili.com')) {
                      controller.evaluateJavascript(
                        source: '''
document.styleSheets[0].insertRule('div.open-app-btn.bili-btn-warp {display:none;}', 0);
document.styleSheets[0].insertRule('#app__display-area > div.control-panel {display:none;}', 0);
                  ''',
                      );
                    }
                    // _webViewController?.evaluateJavascript(
                    //   source: '''
                    //     document.querySelector('#internationalHeader').remove();
                    //     document.querySelector('#message-navbar').remove();
                    //   ''',
                    // );
                  },
                  onDownloadStartRequest: Platform.isAndroid
                      ? (controller, request) {
                          showDialog(
                            context: context,
                            builder: (context) {
                              String suggestedFilename = request
                                  .suggestedFilename
                                  .toString();
                              final fileSize = request.contentLength.formatSize;
                              try {
                                suggestedFilename = Uri.decodeComponent(
                                  suggestedFilename,
                                );
                              } catch (e) {
                                if (kDebugMode) debugPrint(e.toString());
                              }
                              final url = request.url.toString();
                              return AlertDialog(
                                title: Text(
                                  '下载文件: $suggestedFilename ?',
                                  style: const TextStyle(fontSize: 18),
                                ),
                                content: SelectionText(url),
                                actions: [
                                  TextButton(
                                    onPressed: Get.back,
                                    child: Text(
                                      '取消',
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outline,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      Get.back();
                                      PageUtils.launchURL(url);
                                    },
                                    child: Text('确定 ($fileSize)'),
                                  ),
                                ],
                              );
                            },
                          );
                          _progress.value = 1;
                        }
                      : null,
                  shouldInterceptAjaxRequest: (controller, ajaxRequest) async {
                    String url = ajaxRequest.url.toString();
                    if (url.startsWith('//api.bilibili.com/x/note/add') &&
                        widget.title != null) {
                      return ajaxRequest
                        ..data = ajaxRequest.data.toString().replaceFirst(
                          '&title=--&',
                          '&title=${widget.title}&',
                        );
                    }
                    return null;
                  },
                  shouldInterceptRequest: (controller, request) async {
                    String url = request.url.toString();
                    final uri = Uri.tryParse(url);
                    if (_externalContext &&
                        !_oauthAllowed &&
                        uri != null &&
                        BiliWebAuthPolicy.isLoginPage(uri)) {
                      _progress.value = 1;
                      return WebResourceResponse();
                    }
                    return null;
                  },
                  shouldOverrideUrlLoading:
                      (controller, navigationAction) async {
                        final uri = navigationAction.request.url?.uriValue;
                        if (uri == null ||
                            !await _allowNavigation(
                              uri,
                              mainFrame: navigationAction.isForMainFrame,
                            )) {
                          return .CANCEL;
                        }
                        if (!navigationAction.isForMainFrame) return .ALLOW;
                        if (!_inApp) {
                          final hasMatch = await BiliFoxScheme.routePush(
                            navigationAction.request.url?.uriValue ?? Uri(),
                            selfHandle: true,
                            off: _off,
                            parameters: _externalContext
                                ? {'webAuthExternal': 'true'}
                                : null,
                          );
                          // if (kDebugMode) debugPrint('webview: [$url], [$hasMatch]');
                          if (hasMatch) {
                            _progress.value = 1;
                            return .CANCEL;
                          }
                        }
                        final url = navigationAction.request.url.toString();
                        if (_prefixRegex.hasMatch(url)) {
                          if (context.mounted) {
                            final snackBar = SnackBar(
                              persist: false,
                              showCloseIcon: true,
                              content: const Text('当前网页将要打开外部链接，是否打开'),
                              action: SnackBarAction(
                                label: '打开',
                                onPressed: () => PageUtils.launchURL(url),
                              ),
                            );
                            ScaffoldMessenger.of(context)
                                .showSnackBar(snackBar);
                          }
                          _progress.value = 1;
                          return .CANCEL;
                        }

                        return .ALLOW;
                      },
                ),
              ),
            ),
    );
  }
}

/// Opens a GTK menu above the native WebView.
class _LinuxContextMenuButton extends StatefulWidget {
  const _LinuxContextMenuButton({required this.onSelected});

  final ValueChanged<WebviewMenuItem> onSelected;

  @override
  State<_LinuxContextMenuButton> createState() =>
      _LinuxContextMenuButtonState();
}

class _LinuxContextMenuButtonState extends State<_LinuxContextMenuButton> {
  static const _channel = MethodChannel(
    'io.github.linming_xhl.bilifox/linux_context_menu',
  );
  static int _nextRequestId = 0;
  int? _requestId;

  Future<void> _show() async {
    if (_requestId != null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    RenderObject? ancestor = box;
    while (ancestor != null && ancestor is! RenderView) {
      ancestor = ancestor.parent;
    }
    if (ancestor is! RenderView || ancestor.child == null) return;

    // Include the app's UI scaling, excluding the display's device pixel ratio.
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(ancestor.child),
      Offset.zero & box.size,
    );
    final scale =
        ancestor.configuration.devicePixelRatio /
        ancestor.flutterView.devicePixelRatio;
    final entries = <WebviewMenuItem?>[
      ...WebviewMenuItem.values.take(WebviewMenuItem.values.length - 1),
      null,
      WebviewMenuItem.goBack,
    ];
    final requestId = ++_nextRequestId;
    _requestId = requestId;
    final int? index;
    try {
      index = await _channel.invokeMethod<int>('show', {
        'requestId': requestId,
        'items': entries.map((entry) => entry?.title).toList(),
        'x': rect.left * scale,
        'y': rect.top * scale,
        'width': rect.width * scale,
        'height': rect.height * scale,
      });
    } catch (error) {
      debugPrint('LinuxContextMenu.show failed: $error');
      return;
    } finally {
      _requestId = null;
    }
    if (!mounted) return;
    final value = index != null && index >= 0 && index < entries.length
        ? entries[index]
        : null;
    if (value != null) widget.onSelected(value);
  }

  @override
  void dispose() {
    if (_requestId case final requestId?) {
      unawaited(
        _channel
            .invokeMethod<void>('dismiss', {'requestId': requestId})
            .catchError((Object error) {
              debugPrint('LinuxContextMenu dismiss failed: $error');
            }),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.more_vert),
    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
    onPressed: _show,
  );
}
