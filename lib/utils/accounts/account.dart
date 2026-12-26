import 'package:bilifox/common/constants.dart';
import 'package:bilifox/http/init.dart';
import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/refresh.dart';
import 'package:bilifox/models/common/account_type.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/accounts/grpc_headers.dart';
import 'package:bilifox/utils/id_utils.dart';
import 'package:bilifox/utils/login_utils.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart' show Options;
import 'package:hive_ce/hive.dart';

sealed class Account {
  Map<String, dynamic>? toJson() => null;

  Future<void>? onChange() => null;

  Set<AccountType> get type => const {};

  bool get activated => false;

  set activated(bool value) => throw UnimplementedError();

  String? get accessKey => throw UnimplementedError();

  DefaultCookieJar get cookieJar => throw UnimplementedError();

  String get csrf => throw UnimplementedError();

  Future<void> delete() => throw UnimplementedError();

  Map<String, String> get headers => throw UnimplementedError();

  Map<String, String> get grpcHeaders => throw UnimplementedError();

  bool get isLogin => throw UnimplementedError();

  int get mid => throw UnimplementedError();

  String? get refresh => throw UnimplementedError();

  set buvid(String value) => throw UnimplementedError();
  String get buvid => throw UnimplementedError();

  int? get expiresIn => null;

  const Account();
}

@HiveType(typeId: 9)
class LoginAccount extends Account {
  @override
  final bool isLogin = true;
  @override
  @HiveField(0)
  final DefaultCookieJar cookieJar;
  String? _accessKey;
  @override
  @HiveField(1)
  String? get accessKey => _accessKey;
  String? _refresh;
  @override
  @HiveField(2)
  String? get refresh => _refresh;
  @override
  @HiveField(3)
  final Set<AccountType> type;

  late String _buvid = AnonymousAccount()._buvid;
  @override
  @HiveField(4)
  String get buvid => _buvid;
  @override
  set buvid(String value) {
    if (_buvid == value) return;
    _buvid = value;
    grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
    onChange();
  }

  int? _expiresIn;

  @override
  @HiveField(5)
  int? get expiresIn => _expiresIn;

  @override
  bool activated = false;

  @override
  late final int mid = int.parse(_midStr);

  @override
  late final Map<String, String> headers = {
    ...Constants.baseHeaders,
    'x-bili-mid': _midStr,
    'x-bili-aurora-eid': IdUtils.genAuroraEid(mid),
  };

  @override
  late final Map<String, String> grpcHeaders = GrpcHeaders.newHeaders(this);

  @override
  String get csrf =>
      cookieJar.domainCookies['bilibili.com']!['/']!['bili_jct']!.cookie.value;

  bool _hasDelete = false;

  @override
  Future<void> delete() {
    _hasDelete = true;
    return Future.wait([cookieJar.deleteAll(), _box.delete(_midStr)]);
  }

  @override
  Future<void>? onChange() {
    if (_hasDelete) return null;
    return _box.put(_midStr, this);
  }

  @override
  Map<String, dynamic> toJson() => {
    'cookies': cookieJar.toJson(),
    'accessKey': accessKey,
    'refresh': refresh,
    'buvid': buvid,
    'type': type.map((i) => i.index).toList(),
    'expires_in': ?expiresIn,
  };

  late final String _midStr = cookieJar
      .domainCookies['bilibili.com']!['/']!['DedeUserID']!
      .cookie
      .value;

  late final Box<LoginAccount> _box = Accounts.account;

  LoginAccount({
    required this.cookieJar,
    this._accessKey,
    this._refresh,
    Set<AccountType>? type,
    String? buvid,
    this._expiresIn,
  }) : type = type ?? {} {
    if (buvid != null) _buvid = buvid;
    cookieJar.setBuvid3();
  }

  factory LoginAccount.fromJson(Map json) => LoginAccount(
    cookieJar: BiliCookieJar.fromJson(json['cookies']),
    accessKey: json['accessKey'],
    refresh: json['refresh'],
    type: (json['type'] as Iterable?)
        ?.map((i) => AccountType.values[i])
        .toSet(),
    buvid: json['buvid'],
    expiresIn: json['expires_in'],
  );

  static int get _nowInSeconds => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  bool _refreshing = false;

  // An old in-flight refresh must not overwrite a replacement login or restore
  // an account removed while a request was pending.
  bool get _isCurrent => !_hasDelete && identical(_box.get(_midStr), this);

  static const _refreshThreshold = Duration(days: 5);

  Future<void> refreshTokenIfNeeded({
    AccountRefreshClient client = const RefreshHttp(),
  }) async {
    if (_refreshing ||
        _accessKey?.isNotEmpty != true ||
        _refresh?.isNotEmpty != true ||
        !_isCurrent) {
      return;
    }
    _refreshing = true;
    try {
      var expiresIn = _expiresIn;
      if (expiresIn == null) {
        final info = await client.oauthInfo(this);
        if (!_isCurrent) return;
        if (info case Success(:final response)) {
          final lifetime = response['expires_in'];
          if (lifetime is int && lifetime > 0) {
            _expiresIn = expiresIn = _nowInSeconds + lifetime;
            await onChange();
          }
        }
      }
      if (expiresIn == null ||
          expiresIn - _nowInSeconds >= _refreshThreshold.inSeconds ||
          !_isCurrent) {
        return;
      }

      final refreshed = await client.refreshToken(this);
      if (!_isCurrent) return;
      if (refreshed case Success(:final response)) {
        if (response['status'] != 0) return;
        if (response['token_info']
            case {
              'access_token': final String newAccessKey,
              'refresh_token': final String newRefreshToken,
              'expires_in': final int lifetime,
            }
            when newAccessKey.isNotEmpty &&
                newRefreshToken.isNotEmpty &&
                lifetime > 0) {
          if (response['cookie_info'] case {'cookies': final List cookies}) {
            final newCookies = <String, String>{};
            const allowedCookies = {
              'SESSDATA',
              'bili_jct',
              'DedeUserID',
              'DedeUserID__ckMd5',
              'sid',
            };
            for (final item in cookies) {
              if (item
                  case {'name': final String name, 'value': final String value}
                  when allowedCookies.contains(name)) {
                newCookies[name] = value;
              }
            }
            final session = newCookies['SESSDATA'];
            if (session == null ||
                session.isEmpty ||
                newCookies['bili_jct']?.isNotEmpty != true ||
                newCookies['DedeUserID'] != _midStr) {
              return;
            }

            // Validate the complete response before confirming/inactivating the
            // old credentials, then switch the in-memory account atomically.
            final confirmed = await client.confirmRefresh(
              this,
              session: session,
            );
            if (!confirmed.isSuccess || !_isCurrent) return;
            final now = _nowInSeconds;
            _accessKey = newAccessKey;
            _refresh = newRefreshToken;
            _expiresIn = now + lifetime;
            newCookies['b_nut'] = now.toString();
            final domainCookies = (cookieJar.domainCookies['bilibili.com'] ??= {
              '/': {},
            })['/']!;
            for (final entry in newCookies.entries) {
              domainCookies[entry.key] = SerializableCookie(
                Cookie(entry.key, entry.value)..setBiliDomain(),
              );
            }
            // Both the CSRF accessor and cached gRPC metadata must use the
            // newly installed credentials.
            grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
            await onChange();

            if (_isCurrent &&
                type.contains(AccountType.main) &&
                identical(Accounts.main, this)) {
              await LoginUtils.setWebCookie(this);
            }
          }
        }
      }
    } catch (_) {
      // Refresh is best-effort. Keep the existing login on unsupported or
      // failed requests; never print or copy raw token responses.
    } finally {
      _refreshing = false;
    }
  }

  @override
  int get hashCode => mid.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is LoginAccount && mid == other.mid);
}

class AnonymousAccount extends Account {
  @override
  final bool isLogin = false;
  @override
  final DefaultCookieJar cookieJar = DefaultCookieJar();
  @override
  final String? accessKey = null;
  @override
  final String? refresh = null;
  @override
  final Set<AccountType> type = {};
  @override
  final int mid = 0;
  @override
  final String csrf = '';
  @override
  final Map<String, String> headers = Constants.baseHeaders;

  @override
  late final Map<String, String> grpcHeaders = GrpcHeaders.newHeaders(this);

  @override
  bool activated = true;

  late String _buvid = Pref.buvid;
  @override
  String get buvid => _buvid;
  @override
  set buvid(String value) {
    if (_buvid == value) return;
    _buvid = value;
    grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
    GStorage.setting.put(SettingBoxKey.buvid, value);
  }

  @override
  Future<void> delete() {
    grpcHeaders['x-bili-fawkes-req-bin'] = GrpcHeaders.fawkes;
    return cookieJar.deleteAll().whenComplete(_getBuvid);
  }

  static final _instance = AnonymousAccount._();

  AnonymousAccount._() {
    _getBuvid();
  }

  Future<void> _getBuvid() async {
    try {
      final res = await Request().get(
        '/x/frontend/finger/spi',
        options: Options(extra: {'account': const NoAccount()}),
      );
      final resData = res.data;
      if (resData['code'] == 0) {
        final data = resData['data'];
        final String b3 = data['b_3'];
        final String b4 = data['b_4'];
        final bnut = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
        (cookieJar.domainCookies['bilibili.com'] ??= {'/': {}})['/']!
          ..['buvid3'] = SerializableCookie(
            Cookie('buvid3', b3)..setBiliDomain(),
          )
          ..['b_nut'] = SerializableCookie(
            Cookie('b_nut', bnut)..setBiliDomain(),
          )
          ..['buvid4'] = SerializableCookie(
            Cookie('buvid4', b4)..setBiliDomain(),
          );
      } else {
        throw resData;
      }
    } catch (_) {
      cookieJar.setBuvid3();
    }
  }

  factory AnonymousAccount() => _instance;

  @override
  int get hashCode => cookieJar.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AnonymousAccount && cookieJar == other.cookieJar);
}

extension BiliCookie on Cookie {
  void setBiliDomain([String domain = '.bilibili.com']) {
    this.domain = domain;
    httpOnly = false;
    path = '/';
  }
}

extension BiliCookieJar on DefaultCookieJar {
  Map<String, String> toJson() {
    final cookies = domainCookies['bilibili.com']?['/'] ?? const {};
    return {for (final i in cookies.values) i.cookie.name: i.cookie.value};
  }

  List<Cookie> toList() =>
      domainCookies['bilibili.com']?['/']?.entries
          .map((i) => i.value.cookie)
          .toList() ??
      [];

  void setBuvid3() {
    (domainCookies['bilibili.com'] ??= {
      '/': {},
    })['/']!['buvid3'] ??= SerializableCookie(
      Cookie('buvid3', IdUtils.genBuvid3())..setBiliDomain(),
    );
  }

  static DefaultCookieJar fromJson(Map json) =>
      DefaultCookieJar(ignoreExpires: true)
        ..domainCookies['bilibili.com'] = {
          '/': {
            for (final i in json.entries)
              i.key: SerializableCookie(
                Cookie(i.key, i.value)..setBiliDomain(),
              ),
          },
        };

  static DefaultCookieJar fromList(List cookies) =>
      DefaultCookieJar(ignoreExpires: true)
        ..domainCookies['bilibili.com'] = {
          '/': {
            for (final i in cookies)
              i['name']!: SerializableCookie(
                Cookie(i['name']!, i['value']!)..setBiliDomain(),
              ),
          },
        };
}

final class NoAccount extends Account {
  const NoAccount();
}
