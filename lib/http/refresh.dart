import 'package:bilifox/http/api.dart';
import 'package:bilifox/http/init.dart';
import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/request_options.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:bilifox/utils/app_sign.dart';
import 'package:dio/dio.dart';

/// The token refresh protocol is injectable for offline lifecycle tests.
abstract interface class AccountRefreshClient {
  Future<LoadingState<Map>> oauthInfo(LoginAccount account);
  Future<LoadingState<Map>> refreshToken(LoginAccount account);
  Future<LoadingState<void>> confirmRefresh(
    LoginAccount account, {
    required String session,
  });
}

final class RefreshHttp implements AccountRefreshClient {
  const RefreshHttp();

  static Future<LoadingState<Map>> _request(
    LoginAccount account,
    String url,
    Map<String, dynamic> params, {
    required String method,
    bool expectData = true,
  }) async {
    AppSign.appSign(params);
    try {
      // Bind the intended account explicitly, including confirmation, rather
      // than accidentally sending the currently selected account's cookies.
      final res = await Request.dio.request(
        url,
        queryParameters: params,
        options: Options(
          method: method,
          extra: {'account': account, sensitiveRequestExtraKey: true},
          followRedirects: false,
          maxRedirects: 0,
        ),
      );
      if (res.data case {'code': 0, 'data': final Map data}) {
        return Success(data);
      }
      if (!expectData && res.data is Map && res.data['code'] == 0) {
        return const Success({});
      }
      return const Error('Token refresh request rejected');
    } on DioException {
      return const Error('Token refresh request failed');
    }
  }

  @override
  Future<LoadingState<Map>> oauthInfo(LoginAccount account) => _request(
    account,
    Api.oauthInfo,
    {'access_key': account.accessKey},
    method: 'GET',
  );

  @override
  Future<LoadingState<Map>> refreshToken(LoginAccount account) => _request(
    account,
    Api.refreshToken,
    {'access_key': account.accessKey, 'refresh_token': account.refresh},
    method: 'POST',
  );

  @override
  Future<LoadingState<void>> confirmRefresh(
    LoginAccount account, {
    required String session,
  }) async {
    final result = await _request(
      account,
      Api.confirmRefresh,
      {
        'access_key': account.accessKey,
        'refresh_token': account.refresh,
        'mid': account.mid,
        'session': session,
      },
      method: 'POST',
      expectData: false,
    );
    return result.isSuccess
        ? const Success(null)
        : const Error('Token refresh confirmation failed');
  }
}
