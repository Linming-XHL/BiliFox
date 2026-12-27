import 'dart:io';

import 'package:bilifox/utils/bili_web_auth_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final oauth = Uri.https('account.bilibili.com', '/pc/account-pc/auth/oauth', {
    'client_id': 'example-client',
    'state': 'example-state',
    'gourl': 'https://example.org/callback',
  });

  test('trusted hosts require exact HTTPS Bilibili origin', () {
    for (final link in [
      'https://bilibili.com/',
      'https://www.bilibili.com/toy/example/index.html',
      'https://member.bilibili.com/example',
    ]) {
      expect(BiliWebAuthPolicy.isTrustedHttps(Uri.parse(link)), isTrue);
    }
    for (final link in [
      'http://www.bilibili.com/',
      'https://bilibili.com.example.org/',
      'https://notbilibili.com/',
      'https://www.bilibili.com@evil.example/',
      'https://www.bilibili.com:8443/',
      'https://evil..bilibili.com/',
      'https://evil.example@www.bilibili.com/',
    ]) {
      expect(BiliWebAuthPolicy.isTrustedHttps(Uri.parse(link)), isFalse);
    }
  });

  test('Toy page path requires the official domain', () {
    expect(
      BiliWebAuthPolicy.isToy(Uri.parse('https://www.bilibili.com/toy/test')),
      isTrue,
    );
    expect(
      BiliWebAuthPolicy.isToy(
        Uri.parse('https://bilibili.com.example.org/toy/test'),
      ),
      isFalse,
    );
  });

  test('official OAuth needs a unique secure callback and state', () {
    expect(BiliWebAuthPolicy.oauthCallback(oauth)?.host, 'example.org');
    for (final uri in [
      oauth.replace(host: 'account.bilibili.com.example.org'),
      oauth.replace(
        queryParameters: {'client_id': 'id', 'gourl': 'https://example.org'},
      ),
      oauth.replace(
        queryParameters: {
          'client_id': 'id',
          'state': 'state',
          'gourl': 'http://example.org',
        },
      ),
      Uri.parse('$oauth&gourl=https%3A%2F%2Fother.example'),
    ]) {
      expect(BiliWebAuthPolicy.oauthCallback(uri), isNull);
    }
  });

  test('third-party switch denies auth by default and consent is exact', () {
    expect(
      BiliWebAuthPolicy.navigationDecision(
        oauth,
        mainFrame: true,
        externalContext: true,
        thirdPartyEnabled: false,
      ),
      BiliWebAuthDecision.deny,
    );
    expect(
      BiliWebAuthPolicy.navigationDecision(
        oauth,
        mainFrame: true,
        externalContext: true,
        thirdPartyEnabled: true,
      ),
      BiliWebAuthDecision.confirm,
    );
    expect(
      BiliWebAuthPolicy.navigationDecision(
        oauth,
        mainFrame: true,
        externalContext: true,
        thirdPartyEnabled: true,
        approvedOAuth: oauth,
      ),
      BiliWebAuthDecision.allow,
    );
    expect(
      BiliWebAuthPolicy.navigationDecision(
        oauth,
        mainFrame: true,
        externalContext: true,
        thirdPartyEnabled: false,
        approvedOAuth: oauth,
      ),
      BiliWebAuthDecision.deny,
    );
    expect(
      BiliWebAuthPolicy.navigationDecision(
        oauth,
        mainFrame: false,
        externalContext: true,
        thirdPartyEnabled: true,
        approvedOAuth: oauth,
      ),
      BiliWebAuthDecision.deny,
    );
  });

  test(
    'ordinary first-party invitation/Toy works without third-party switch',
    () {
      for (final url in [
        'https://member.bilibili.com/example',
        'https://www.bilibili.com/toy/example',
      ]) {
        expect(
          BiliWebAuthPolicy.navigationDecision(
            Uri.parse(url),
            mainFrame: true,
            externalContext: false,
            thirdPartyEnabled: false,
          ),
          BiliWebAuthDecision.allow,
        );
      }
      expect(
        BiliWebAuthPolicy.navigationDecision(
          Uri.parse('https://passport.bilibili.com/login'),
          mainFrame: true,
          externalContext: true,
          thirdPartyEnabled: true,
        ),
        BiliWebAuthDecision.deny,
      );
    },
  );

  test('cookie sync is limited to secure Bili cookies without app tokens', () {
    Cookie cookie(String name, String domain) =>
        Cookie(name, 'test-value')..domain = domain;
    final source = [
      cookie('SESSDATA', '.bilibili.com'),
      cookie('bili_jct', 'bilibili.com'),
      cookie('buvid3', '.bilibili.com'),
      cookie('SESSDATA', 'evil.example'),
      cookie('access_token', '.bilibili.com'),
      cookie('scope', 'www.bilibili.com'),
      cookie('expired', '.bilibili.com')..expires = DateTime(2000),
    ];
    final synced = BiliWebAuthPolicy.selectCookies(source, loggedIn: true);
    expect(synced.map((c) => c.name), ['SESSDATA', 'bili_jct', 'buvid3']);
    expect(
      synced.every((c) => c.secure && c.domain == '.bilibili.com'),
      isTrue,
    );
    expect(synced.first.httpOnly, isTrue);
    expect(source.first.secure, isFalse); // No mutation of app account data.
    expect(
      BiliWebAuthPolicy.selectCookies(
        source,
        loggedIn: false,
      ).map((c) => c.name),
      ['buvid3'],
    );
  });
}
