import 'dart:async';
import 'dart:io';

import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/refresh.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/accounts/account.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

LoginAccount _account({
  int? expiresIn,
  String? accessKey = 'access-key',
  String? refresh = 'refresh-token',
}) => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '123',
    'bili_jct': 'csrf',
    'SESSDATA': 'old-session',
  }),
  accessKey: accessKey,
  refresh: refresh,
  expiresIn: expiresIn,
  buvid: 'test-buvid',
);

Map<String, dynamic> _refreshPayload({String mid = '123'}) => {
  'status': 0,
  'token_info': {
    'access_token': 'new-access-key',
    'refresh_token': 'new-refresh-token',
    'expires_in': Duration(days: 30).inSeconds,
  },
  'cookie_info': {
    'cookies': [
      {'name': 'DedeUserID', 'value': mid},
      {'name': 'bili_jct', 'value': 'new-csrf'},
      {'name': 'SESSDATA', 'value': 'new-session'},
    ],
  },
};

class _FakeRefresh implements AccountRefreshClient {
  int infoCalls = 0;
  int refreshCalls = 0;
  int confirmationCalls = 0;

  int expiresInSeconds = Duration(days: 20).inSeconds;
  bool confirmSuccess = true;
  Map<String, dynamic> payload = _refreshPayload();
  Completer<LoadingState<Map>>? pendingRefresh;

  @override
  Future<LoadingState<Map>> oauthInfo(LoginAccount account) async {
    infoCalls++;
    return Success({'expires_in': expiresInSeconds});
  }

  @override
  Future<LoadingState<Map>> refreshToken(LoginAccount account) async {
    refreshCalls++;
    final pending = pendingRefresh;
    return pending != null ? await pending.future : Success(payload);
  }

  @override
  Future<LoadingState<void>> confirmRefresh(
    LoginAccount account, {
    required String session,
  }) async {
    expect(account.accessKey, 'access-key');
    expect(account.csrf, 'csrf');
    expect(session, 'new-session');
    confirmationCalls++;
    return confirmSuccess ? const Success(null) : const Error('reject');
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('bilifox-account-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.setting = await Hive.openBox('setting');
    await GStorage.setting.put(SettingBoxKey.buvid, 'test-buvid');
    Accounts.account = await Hive.openBox<LoginAccount>('account');
  });

  setUp(() => Accounts.account.clear());

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('late account changes cannot recreate a deleted account', () async {
    final account = _account();
    await account.onChange();
    expect(Accounts.account.containsKey('123'), isTrue);

    final lateResponse = Completer<void>();
    final persistLateResponse = lateResponse.future.then((_) {
      account.cookieJar.saveFromResponse(
        Uri.parse('https://www.bilibili.com'),
        [Cookie('SESSDATA', 'late-cookie')..setBiliDomain()],
      );
      return account.onChange();
    });

    await account.delete();
    lateResponse.complete();
    await persistLateResponse;

    expect(Accounts.account.containsKey('123'), isFalse);
  });

  test(
    'delete tombstone is active before asynchronous deletion completes',
    () async {
      final account = _account();
      await account.onChange();

      final deletion = account.delete();
      await account.onChange();
      await deletion;

      expect(Accounts.account.containsKey('123'), isFalse);
    },
  );

  test('valid app token is not refreshed before threshold', () async {
    final account = _account(
      expiresIn: _now + const Duration(days: 6).inSeconds,
    );
    await account.onChange();
    final fake = _FakeRefresh();
    await account.refreshTokenIfNeeded(client: fake);
    expect(fake.infoCalls, 0);
    expect(fake.refreshCalls, 0);
    expect(account.accessKey, 'access-key');
  });

  test('cookie-only login never calls app token endpoint', () async {
    final account = _account(accessKey: null, refresh: null);
    await account.onChange();
    final fake = _FakeRefresh();
    await account.refreshTokenIfNeeded(client: fake);
    expect(fake.infoCalls, 0);
    expect(fake.refreshCalls, 0);
  });

  test(
    'discover and persist unknown expiry without unnecessary rotation',
    () async {
      final account = _account();
      await account.onChange();
      final fake = _FakeRefresh();
      await account.refreshTokenIfNeeded(client: fake);
      expect(fake.infoCalls, 1);
      expect(fake.refreshCalls, 0);
      expect(account.expiresIn, greaterThan(_now));
      expect(
        LoginAccount.fromJson(account.toJson()).expiresIn,
        account.expiresIn,
      );
    },
  );

  test('successful rotation updates cookies, CSRF, gRPC and expiry', () async {
    final account = _account(
      expiresIn: _now + const Duration(days: 1).inSeconds,
    );
    await account.onChange();
    expect(account.grpcHeaders['authorization'], 'identify_v1 access-key');
    final fake = _FakeRefresh();
    await account.refreshTokenIfNeeded(client: fake);
    expect(fake.refreshCalls, 1);
    expect(fake.confirmationCalls, 1);
    expect(account.accessKey, 'new-access-key');
    expect(account.refresh, 'new-refresh-token');
    expect(account.csrf, 'new-csrf');
    expect(account.cookieJar.toJson()['SESSDATA'], 'new-session');
    expect(account.grpcHeaders['authorization'], 'identify_v1 new-access-key');
    expect(
      account.expiresIn,
      greaterThan(_now + const Duration(days: 29).inSeconds),
    );
    expect(Accounts.account.get('123')!.accessKey, 'new-access-key');
  });

  test('failed confirmation preserves old credentials', () async {
    final expiry = _now + 60;
    final account = _account(expiresIn: expiry);
    await account.onChange();
    final fake = _FakeRefresh()..confirmSuccess = false;
    await account.refreshTokenIfNeeded(client: fake);
    expect(fake.confirmationCalls, 1);
    expect(account.accessKey, 'access-key');
    expect(account.csrf, 'csrf');
    expect(account.expiresIn, expiry);
  });

  test('invalid response for another account is never confirmed', () async {
    final account = _account(expiresIn: _now + 60);
    await account.onChange();
    final fake = _FakeRefresh()..payload = _refreshPayload(mid: '999');
    await account.refreshTokenIfNeeded(client: fake);
    expect(fake.confirmationCalls, 0);
    expect(account.accessKey, 'access-key');
  });

  test('concurrent requests are deduplicated and logout wins', () async {
    final account = _account(expiresIn: _now + 60);
    await account.onChange();
    final fake = _FakeRefresh()..pendingRefresh = Completer();
    final first = account.refreshTokenIfNeeded(client: fake);
    await account.refreshTokenIfNeeded(client: fake);
    expect(fake.refreshCalls, 1);
    await account.delete();
    fake.pendingRefresh!.complete(Success(_refreshPayload()));
    await first;
    expect(fake.confirmationCalls, 0);
    expect(Accounts.account.containsKey('123'), isFalse);
  });

  test('relogin supersedes the old pending refresh', () async {
    final account = _account(expiresIn: _now + 60);
    await account.onChange();
    final fake = _FakeRefresh()..pendingRefresh = Completer();
    final pending = account.refreshTokenIfNeeded(client: fake);
    final replacement = _account(accessKey: 'replacement');
    await replacement.onChange();
    fake.pendingRefresh!.complete(Success(_refreshPayload()));
    await pending;
    expect(fake.confirmationCalls, 0);
    expect(Accounts.account.get('123')!.accessKey, 'replacement');
  });
}
