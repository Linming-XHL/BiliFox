import 'dart:async' show StreamController;
import 'dart:io' show Platform;

import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/user.dart';
import 'package:bilifox/main.dart' show webViewEnvironment;
import 'package:bilifox/services/account_service.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:bilifox/utils/bili_web_auth_policy.dart';
import 'package:bilifox/utils/linux_cookie_manager.dart';
import 'package:bilifox/utils/request_utils.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:bilifox/utils/utils.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart' show Digest;
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

abstract final class LoginUtils {
  static Future<void> _cookieQueue = Future<void>.value();
  static Account? _syncedWebAccount;
  static Set<String> _syncedAuthNames = {};
  static final _webAuthChanges = StreamController<bool>.broadcast();
  static Stream<bool> get webAuthChanges => _webAuthChanges.stream;

  static final _cookieUrls = [
    for (final host in [
      'bilibili.com',
      'www.bilibili.com',
      'member.bilibili.com',
      'account.bilibili.com',
      'passport.bilibili.com',
      'api.bilibili.com',
      'message.bilibili.com',
      'live.bilibili.com',
      't.bilibili.com',
      'space.bilibili.com',
      'm.bilibili.com',
      'open.bilibili.com',
    ])
      Uri.https(host, '/'),
  ];

  /// Serialize native cookie-store writes. A refresh for a deselected
  /// account cannot overwrite the newly selected main account.
  /// Returns false when synchronization could not be safely completed.
  static Future<bool> setWebCookie([Account? _]) {
    final operation = _cookieQueue.then((_) => _syncWebCookies());
    _cookieQueue = operation.then<void>((_) {});
    return operation;
  }

  static Future<bool> _syncWebCookies() async {
    var changed = false;
    try {
      while (true) {
        final account = Accounts.main;
        final cookies = BiliWebAuthPolicy.selectCookies(
          account.cookieJar.toList(),
          loggedIn: account.isLogin,
        );
        final authNames = cookies
            .where((cookie) => BiliWebAuthPolicy.isAuthCookie(cookie.name))
            .map((cookie) => cookie.name)
            .toSet();
        final invalidLogin =
            account.isLogin &&
            (!authNames.contains('SESSDATA') ||
                !authNames.contains('DedeUserID'));
        final identityChanged = !identical(_syncedWebAccount, account);
        final removedAuth = !_syncedAuthNames.every(authNames.contains);
        changed |= identityChanged || removedAuth || invalidLogin;
        if (identityChanged ||
            removedAuth ||
            !account.isLogin ||
            invalidLogin) {
          await _clearWebAuthCookies();
        }
        // A new account selected while native cleanup ran must not load
        // a superseded account's cookies.
        if (!identical(account, Accounts.main)) continue;
        if (invalidLogin) {
          // A partial/expired app login must not leave the previous WebView
          // session active, nor copy only half of an authentication pair.
          _syncedWebAccount = null;
          _syncedAuthNames = {};
          _webAuthChanges.add(false);
          return false;
        }

        if (Platform.isLinux) {
          await LinuxCookieManager.setCookies(cookies);
        } else {
          final manager = web.CookieManager.instance(
            webViewEnvironment: webViewEnvironment,
          );
          for (final cookie in cookies) {
            final ok = await manager.setCookie(
              url: web.WebUri('https://bilibili.com/'),
              name: cookie.name,
              value: cookie.value,
              path: cookie.path!,
              domain: cookie.domain!,
              isSecure: true,
              isHttpOnly: cookie.httpOnly,
              expiresDate: cookie.expires?.millisecondsSinceEpoch,
              maxAge: cookie.maxAge,
              sameSite: web.HTTPCookieSameSitePolicy.LAX,
            );
            if (!ok) throw StateError('网页认证状态设置失败');
          }
        }
        _syncedWebAccount = account;
        _syncedAuthNames = authNames;
        if (!identical(account, Accounts.main)) continue;
        if (changed) _webAuthChanges.add(true);
        return true;
      }
    } catch (error) {
      // Don't report native cookie contents or URLs with sensitive parameters.
      if (kDebugMode)
        debugPrint('WebView cookie sync failed: ${error.runtimeType}');
      _syncedWebAccount = null;
      _syncedAuthNames = {};
      if (changed) _webAuthChanges.add(false);
      return false;
    }
  }

  static Future<void> _clearWebAuthCookies() async {
    if (Platform.isLinux) {
      await LinuxCookieManager.deleteAuthCookies(_cookieUrls);
      return;
    }
    final manager = web.CookieManager.instance(
      webViewEnvironment: webViewEnvironment,
    );
    for (final uri in _cookieUrls) {
      final url = web.WebUri.uri(uri);
      for (final cookie in await manager.getCookies(url: url)) {
        if (!BiliWebAuthPolicy.isAuthCookie(cookie.name)) continue;
        final domain = cookie.domain;
        if (domain != null &&
            !BiliWebAuthPolicy.isBiliHost(
              domain.replaceFirst(RegExp(r'^\.'), ''),
            )) {
          continue;
        }
        // Some Android versions return only name/value; in that case clear
        // both the root cookie and any host-only instance that was visible.
        if (domain == null) {
          if (!await manager.deleteCookie(
            url: url,
            name: cookie.name,
            path: cookie.path ?? '/',
            domain: '.bilibili.com',
          )) {
            throw StateError('网页认证状态清理失败');
          }
        }
        if (!await manager.deleteCookie(
          url: url,
          name: cookie.name,
          path: cookie.path ?? '/',
          domain: domain,
        )) {
          throw StateError('网页认证状态清理失败');
        }
      }
    }
  }

  static Future<void> onLoginMain() async {
    final account = Accounts.main;
    await setWebCookie(account);
    final res = await UserHttp.userInfo();
    if (res case Success(:final response)) {
      RequestUtils.syncHistoryStatus();
      if (response.isLogin == true) {
        final accountService = Get.find<AccountService>()
          ..face.value = response.face!;

        if (accountService.isLogin.value) {
          accountService.isLogin.refresh();
        } else {
          accountService.isLogin.value = true;
        }

        SmartDialog.showToast('main登录成功');
        if (response != Pref.userInfoCache) {
          await GStorage.userInfo.put('userInfoCache', response);
        }
      }
    } else {
      // 获取用户信息失败
      final errMsg = res.toString();
      if (errMsg == '账号未登录') {
        await Accounts.deleteAll({account});
        SmartDialog.showNotify(
          msg: '登录失败，请检查cookie是否正确，$errMsg',
          notifyType: .warning,
        );
      } else {
        SmartDialog.showToast(errMsg);
      }
    }
  }

  static Future<void> onLogoutMain() {
    Get.find<AccountService>()
      ..face.value = ''
      ..isLogin.value = false;

    return Future.wait([
      setWebCookie().then<void>((_) {}),
      GStorage.userInfo.delete('userInfoCache'),
    ]);
  }

  static String generateBuvid() {
    final md5Str = Digest(List.generate(16, (_) => Utils.random.nextInt(256)))
        .toString()
        .toUpperCase();
    return 'XY${md5Str[2]}${md5Str[12]}${md5Str[22]}$md5Str';
  }

  // static String getUUID() {
  //   return const Uuid().v4().replaceAll('-', '');
  // }

  // static String generateBuvid() {
  //   String uuid = getUUID() + getUUID();
  //   return 'XY${uuid.substring(0, 35).toUpperCase()}';
  // }

  static String genDeviceId() {
    // https://github.com/bilive/bilive_client/blob/2873de0532c54832f5464a4c57325ad9af8b8698/bilive/lib/app_client.ts#L62
    final time = DateTime.now();

    final List<int> bytes = [
      ...Iterable.generate(16, (_) => Utils.random.nextInt(256)),
      _dec2bcd(time.year ~/ 100),
      _dec2bcd(time.year % 100),
      _dec2bcd(time.month),
      _dec2bcd(time.day),
      _dec2bcd(time.hour),
      _dec2bcd(time.minute),
      _dec2bcd(time.second),
      ...Iterable.generate(8, (_) => Utils.random.nextInt(256)),
    ];
    final check = (bytes.sum & 0xFF).toRadixString(16).padLeft(2, '0');

    return Digest(bytes).toString() + check;
  }

  static int _dec2bcd(int dec) {
    assert(0 <= dec && dec < 100);
    return ((dec ~/ 10) << 4) | (dec % 10);
  }
}
