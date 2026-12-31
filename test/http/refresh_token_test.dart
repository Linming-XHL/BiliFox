import 'dart:io' show Directory;

import 'package:bilifox/http/init.dart';
import 'package:bilifox/http/refresh.dart';
import 'package:bilifox/http/request_options.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

LoginAccount _account() => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '123',
    'bili_jct': 'csrf',
  }),
  accessKey: 'access-key',
  refresh: 'refresh-token',
);

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-account-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.setting = await Hive.openBox('setting');
    await GStorage.setting.put(SettingBoxKey.buvid, 'test-buvid');
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    Request();
  });

  setUp(() => Accounts.account.clear());

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('pass account', () async {
    final account = _account();
    final interceptor = _Interceptor();
    Request.dio.interceptors
      ..clear()
      ..add(interceptor);
    const client = RefreshHttp();

    final res1 = await client.oauthInfo(account);
    final option1 = res1.data['options'] as RequestOptions;
    expect(option1.extra['account'], account);
    expect(option1.queryParameters['access_key'], account.accessKey);

    final res2 = await client.refreshToken(account);
    final option2 = res2.data['options'] as RequestOptions;
    expect(option2.extra['account'], account);
    expect(option2.queryParameters['access_key'], account.accessKey);
    expect(option2.queryParameters['refresh_token'], account.refresh);

    const session = 'session';
    final res3 = await client.confirmRefresh(account, session: session);
    expect(res3.isSuccess, isTrue);
    final option3 = interceptor.requests.singleWhere((request) => request.queryParameters['session'] == session);
    expect(option3.extra['account'], account);
    expect(option3.queryParameters['access_key'], account.accessKey);
    expect(option3.queryParameters['refresh_token'], account.refresh);
    expect(option3.queryParameters['mid'], account.mid);
    expect(option3.queryParameters['session'], session);
    expect(interceptor.requests, hasLength(3));
    expect([option1.method, option2.method, option3.method], ['GET', 'POST', 'POST']);
    for (final option in interceptor.requests) {
      expect(option.extra[sensitiveRequestExtraKey], isTrue);
      expect(option.followRedirects, isFalse);
      expect(option.maxRedirects, 0);
    }
  });
}

class _Interceptor extends Interceptor {
  _Interceptor();

  final requests = <RequestOptions>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    requests.add(options);
    return handler.resolve(
      Response(
        data: {
          'code': 0,
          'data': {'options': options},
        },
        statusCode: 200,
        requestOptions: options,
      ),
    );
  }
}
