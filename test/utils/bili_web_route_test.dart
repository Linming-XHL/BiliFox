import 'package:bilifox/utils/bili_web_route.dart';
import 'package:bilifox/utils/sys_msg_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Toy uses supported desktop web mode, never native identity', () {
    final toy = Uri.parse('https://www.bilibili.com/toy/sim/index.html');
    expect(BiliWebRoute.webViewUaType(toy, null), 'pc');
    expect(BiliWebRoute.webViewUaType(toy, 'mob'), 'mob');
    expect(BiliWebRoute.webViewUaType(toy, 'pc'), 'pc');
    for (final url in [
      'https://www.bilibili.com/video/BV1xx411c7mD',
      'https://www.bilibili.com.evil.test/toy/sim',
      'https://www.bilibili.com:8080/toy/sim',
      'http://www.bilibili.com/toy/sim',
      'https://evil.test/toy/sim',
    ]) {
      expect(BiliWebRoute.webViewUaType(Uri.parse(url), null), isNull);
    }
    expect(BiliWebRoute.webViewUaType(null, null), isNull);
  });

  test(
    'verified Toy native public routes resolve without losing URL state',
    () {
      for (final kind in ['detail', 'fullscreen', 'halfscreen']) {
        final uri = Uri.parse('bilibili://toy/$kind/abc-123?x=2#level');
        expect(
          BiliWebRoute.webUriFromAppLink(uri).toString(),
          'https://www.bilibili.com/toy/abc-123/index.html?x=2#level',
        );
      }
      for (final path in [
        '/halfscreen/preview/abc',
        '/preview_detail',
        '/bind-video',
        '/redirect',
        '/detail/a%2Fb',
        '/detail/abc/other',
      ]) {
        expect(
          BiliWebRoute.webUriFromAppLink(Uri.parse('bilibili://toy$path')),
          isNull,
        );
      }
    },
  );

  test('Toy links preserve slug, index.html, query and fragment', () {
    for (final url in [
      'https://www.bilibili.com/toy/example',
      'https://www.bilibili.com/toy/example/index.html?copy=2#level-1',
      'https://m.bilibili.com/toy/example',
    ]) {
      final uri = Uri.parse(url);
      expect(BiliWebRoute.isToy(uri), isTrue);
      expect(BiliWebRoute.preferWebView(uri), isTrue);
      final wrapped = Uri(
        scheme: 'bilibili',
        host: 'browser',
        path: '/',
        queryParameters: {'url': url},
      );
      expect(BiliWebRoute.webUriFromAppLink(wrapped), uri);
    }
    expect(
      BiliWebRoute.webUriFromAppLink(
        Uri.parse(
          'bilibili://www.bilibili.com/toy/example/index.html?copy=2#level-1',
        ),
      )?.toString(),
      'https://www.bilibili.com/toy/example/index.html?copy=2#level-1',
    );
    expect(
      BiliWebRoute.isToy(Uri.parse('https://www.bilibili.com/toy')),
      isFalse,
    );
  });

  test(
    'creator link from system notice retains confirmation page and query',
    () {
      // Synthetic URI: preserve the server-provided destination, not a guessed
      // submission acceptance endpoint.
      const url =
          'https://member.bilibili.com/platform/notice?invite=example#detail';
      final uri = Uri.parse(url);
      expect(BiliWebRoute.isCreatorWeb(uri), isTrue);
      expect(BiliWebRoute.preferWebView(uri), isTrue);
      expect(
        BiliWebRoute.webUriFromAppLink(
          Uri.parse(
            'bilibili://member.bilibili.com/platform/notice?invite=example#detail',
          ),
        ),
        uri,
      );
    },
  );

  test(
    'short links resolve to exact web URLs but only real short-link hosts',
    () {
      final shortUri = Uri.parse('https://b23.tv/example');
      const url =
          'https://www.bilibili.com/toy/example/index.html?from=share#level-2';
      final resolved = BiliWebRoute.redirectedWebUri(shortUri, url);
      expect(resolved.toString(), url);
      expect(BiliWebRoute.isToy(resolved!), isTrue);
      expect(
        BiliWebRoute.redirectedWebUri(shortUri, 'https://bili2233.cn/next'),
        Uri.parse('https://bili2233.cn/next'),
      );
      expect(
        BiliWebRoute.redirectedWebUri(shortUri, 'javascript:alert(1)'),
        isNull,
      );
      expect(
        BiliWebRoute.redirectedWebUri(shortUri, 'file:///etc/passwd'),
        isNull,
      );
      expect(
        BiliWebRoute.redirectedWebUri(
          shortUri,
          'https://name@www.bilibili.com/',
        ),
        isNull,
      );
      expect(
        BiliWebRoute.redirectedWebUri(
          Uri.parse('https://b23.tv.evil.test/link'),
          url,
        ),
        isNull,
      );
    },
  );

  test(
    'deceptive host names and invalid browser wrappers are not official',
    () {
      for (final url in [
        'https://www.bilibili.com.evil.test/toy/example',
        'https://fakebilibili.com/toy/example',
        'https://www.bilibili.com@evil.test/toy/example',
        'https://www.bilibili.com:8080/toy/example',
        'https://user@www.bilibili.com/toy/example',
      ]) {
        final uri = Uri.parse(url);
        expect(BiliWebRoute.isOfficialWebUri(uri), isFalse);
        expect(BiliWebRoute.isToy(uri), isFalse);
      }
      for (final url in [
        'file:///etc/passwd',
        'javascript:alert(1)',
        'about:blank',
      ]) {
        final wrapped = Uri(
          scheme: 'bilibili',
          host: 'browser',
          path: '/',
          queryParameters: {'url': url},
        );
        expect(BiliWebRoute.webUriFromAppLink(wrapped), isNull);
      }
      expect(
        BiliWebRoute.webUriFromAppLink(Uri.parse('bilibili://unknown/example')),
        isNull,
      );
    },
  );

  test(
    'collaboration context accepts only actual official host-path app links',
    () {
      final supplied = Uri.parse(
        'bilibili://www.bilibili.com/h5/notice?invite=sample',
      );
      expect(BiliWebRoute.webUriFromAppLink(supplied), isNull);
      expect(
        BiliWebRoute.webUriFromAppLink(supplied, allowOfficialHostPath: true),
        Uri.parse('https://www.bilibili.com/h5/notice?invite=sample'),
      );
      expect(
        BiliWebRoute.webUriFromAppLink(
          Uri.parse('bilibili://www.bilibili.com.evil.test/h5/notice'),
          allowOfficialHostPath: true,
        ),
        isNull,
      );
    },
  );

  test('collaboration notice directs only matched context to web', () {
    expect(SysMsgLink.isCollaborationNotice('联合投稿邀请', null), isTrue);
    expect(SysMsgLink.isCollaborationNotice('系统通知', '收到多人合作申请'), isTrue);
    expect(SysMsgLink.isCollaborationNotice('系统通知', '视频审核通过'), isFalse);
  });

  test('system notice parser supports raw app links and labelled links', () {
    final appUri = Uri(
      scheme: 'bilibili',
      host: 'browser',
      path: '/',
      queryParameters: {
        'url': 'https://member.bilibili.com/platform/notice?invite=example',
      },
    );
    final raw = SysMsgLink.pattern.firstMatch('收到联合投稿邀请，请访问$appUri。');
    expect(raw?.group(0), appUri.toString());
    final labeled = SysMsgLink.pattern.firstMatch('请#{确认申请}{"$appUri"}');
    expect(labeled?.group(1), '确认申请');
    expect(SysMsgLink.unwrap(labeled!.group(2)!), appUri.toString());
    final video = SysMsgLink.pattern.firstMatch('【BV1xx411c7mD】');
    expect(video?.group(3), 'BV1xx411c7mD');
    final dynamic = SysMsgLink.pattern.firstMatch('（123456）');
    expect(dynamic?.group(4), '123456');
  });
}
