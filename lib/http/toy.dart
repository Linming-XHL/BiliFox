import 'package:bilifox/http/browser_ua.dart';
import 'package:bilifox/http/constants.dart';
import 'package:bilifox/http/init.dart';
import 'package:bilifox/http/request_options.dart';
import 'package:bilifox/models_new/toy/toy_detail.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:dio/dio.dart';

/// Toy's public web control API. Keep all requests on the official hosts and
/// explicitly bind state to the current native account. No WebView credentials
/// are read, transferred or exposed through a JavaScript bridge.
abstract final class ToyHttp {
  static const _detail = '${HttpString.apiBaseUrl}/x/toy/detail';
  static const _like = '${HttpString.apiBaseUrl}/x/toy/like';
  static const _favorite = '${HttpString.apiBaseUrl}/x/toy/favorite';

  static Options _options(
    Account account, {
    ResponseType? responseType,
    bool write = false,
  }) => Options(
    extra: {'account': account, sensitiveRequestExtraKey: true},
    headers: {
      'Referer': HttpString.baseUrl,
      if (write) 'Origin': HttpString.baseUrl,
      'User-Agent': BrowserUa.pc,
    },
    responseType: responseType,
    contentType: write ? Headers.formUrlEncodedContentType : null,
    // Never redirect or retry authenticated operations; let the server's
    // exact response decide the result, then reload state separately.
    followRedirects: false,
  );

  static Future<ToyDetail?> detail(
    ToyWebIdentity identity,
    Account account, {
    CancelToken? cancelToken,
  }) async {
    try {
      // Resolve the opaque slug from public page metadata without login.
      final shell = await Request().get<String>(
        identity.page.toString(),
        options: _options(const NoAccount(), responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      if (shell.statusCode != 200 || shell.data is! String) return null;
      final id = ToyWebIdentity.extractToyId(shell.data as String);
      if (id == null ||
          cancelToken?.isCancelled == true ||
          !identical(account, Accounts.main)) {
        return null;
      }
      return await detailById(identity, id, account, cancelToken: cancelToken);
    } catch (_) {
      return null;
    }
  }

  static Future<ToyDetail?> detailById(
    ToyWebIdentity identity,
    int id,
    Account account, {
    CancelToken? cancelToken,
  }) async {
    try {
      if (!identical(account, Accounts.main) || id <= 0) return null;
      final response = await Request().get(
        _detail,
        queryParameters: {'id': id},
        options: _options(account)..headers!['Cache-Control'] = 'no-cache',
        cancelToken: cancelToken,
      );
      if (response.statusCode != 200 || !identical(account, Accounts.main)) {
        return null;
      }
      return ToyDetail.fromResponse(
        response.data,
        expectedId: id,
        identity: identity,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setLike(
    ToyDetail detail,
    Account account, {
    required bool liked,
  }) => _write(account, _like, {
    'toy_id': detail.id,
    'action': liked ? 'like' : 'cancel',
  });

  static Future<bool> setFavorite(
    ToyDetail detail,
    Account account, {
    required bool favorited,
  }) => _write(account, '$_favorite/${favorited ? 'add' : 'del'}', {
    'toy_id': detail.id,
  });

  /// Same public user-relation endpoint as VideoHttp.relationMod, scoped
  /// explicitly to the account and author confirmed by the Toy detail.
  static Future<bool> setFollow(
    ToyAuthor author,
    Account account, {
    required bool followed,
  }) {
    if (author.mid == account.mid) return Future.value(false);
    return _write(account, '${HttpString.apiBaseUrl}/x/relation/modify', {
      'fid': author.mid,
      'act': followed ? 1 : 2,
      're_src': 14,
      'statistics': '{"appId":100,"platform":5}',
    });
  }

  static Future<bool> _write(
    Account account,
    String url,
    Map<String, Object> data,
  ) async {
    try {
      if (!identical(account, Accounts.main) || !account.isLogin) return false;
      final csrf = account.csrf;
      if (csrf.isEmpty) return false;
      final response = await Request().request(
        url,
        data: {...data, 'csrf': csrf},
        options: _options(account, write: true)..method = 'POST',
      );
      return response.statusCode == 200 &&
          response.data is Map &&
          response.data['code'] == 0;
    } catch (_) {
      return false;
    }
  }
}
