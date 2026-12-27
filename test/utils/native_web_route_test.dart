import 'package:bilifox/utils/native_web_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  NativeWebRoute? parse(String value) => NativeWebRoute.parse(Uri.parse(value));

  test('known Bilibili web pages resolve only to supported native targets', () {
    const examples = {
      'https://www.bilibili.com/': (NativeWebRouteKind.home, 'home'),
      'https://m.bilibili.com/index.html': (NativeWebRouteKind.home, 'home'),
      'https://www.bilibili.com/video/BV1xx411c7mD': (
        NativeWebRouteKind.video,
        'BV1xx411c7mD',
      ),
      'http://m.bilibili.com/video/av170001/': (
        NativeWebRouteKind.video,
        'av170001',
      ),
      'https://space.bilibili.com/123456/dynamic': (
        NativeWebRouteKind.member,
        '123456',
      ),
      'https://www.bilibili.com/space/123456': (
        NativeWebRouteKind.member,
        '123456',
      ),
      'https://live.bilibili.com/7654321': (NativeWebRouteKind.live, '7654321'),
      'https://www.bilibili.com/bangumi/play/ep54321': (
        NativeWebRouteKind.bangumi,
        'ep54321',
      ),
      'https://www.bilibili.com/cheese/play/ss12345': (
        NativeWebRouteKind.course,
        'ss12345',
      ),
      'https://www.bilibili.com/read/cv12345': (
        NativeWebRouteKind.article,
        '12345',
      ),
      'https://www.bilibili.com/opus/82953638054532': (
        NativeWebRouteKind.dynamic,
        '82953638054532',
      ),
      'https://t.bilibili.com/82953638054532': (
        NativeWebRouteKind.dynamic,
        '82953638054532',
      ),
      'https://search.bilibili.com/all?keyword=hello': (
        NativeWebRouteKind.search,
        'hello',
      ),
    };
    for (final MapEntry(key: url, value: expected) in examples.entries) {
      final route = parse(url);
      expect(route, isNotNull, reason: url);
      expect((route!.kind, route.id), expected, reason: url);
      expect(route.uri.userInfo, isEmpty);
    }
  });

  test(
    'video path is canonical and retains only validated navigation options',
    () {
      final route = parse(
        'https://m.bilibili.com/video/bv1xx411c7mD?p=2&t=12.5&dm_progress=12300'
        '&comment_root_id=42&comment_secondary_id=55&start_progress=bogus'
        '&cid=abc&redirect=https://evil.test&access_key=secret#unused',
      )!;
      expect(route.uri.host, 'www.bilibili.com');
      expect(route.uri.path, '/video/BV1xx411c7mD');
      expect(route.uri.queryParameters, {
        'dm_progress': '12300',
        'p': '2',
        'comment_root_id': '42',
        'comment_secondary_id': '55',
        't': '12.5',
      });
    },
  );

  test(
    'safe app links and browser wrappers use same destination allowlist',
    () {
      for (final (source, target) in [
        (
          'bilibili://video/170001?page=1&cid=87654',
          'bilibili://video/170001?cid=87654',
        ),
        ('bilibili://space/123', 'https://space.bilibili.com/123'),
        ('bilibili://live/4321', 'https://live.bilibili.com/4321'),
        ('bilibili://article/123', 'https://www.bilibili.com/read/cv123'),
        ('bilibili://following/detail/123', 'https://t.bilibili.com/123'),
        (
          'bilibili://pgc/season/ep/123',
          'https://www.bilibili.com/bangumi/play/ep123',
        ),
        (
          'bilibili://bangumi/season/123',
          'https://www.bilibili.com/bangumi/play/ss123',
        ),
        ('bilibili://root', 'bilibili://root'),
        (
          'bilibili://www.bilibili.com/video/av170001',
          'https://www.bilibili.com/video/av170001',
        ),
      ]) {
        expect(parse(source)?.uri.toString(), target, reason: source);
      }
      final wrapper = Uri(
        scheme: 'bilibili',
        host: 'browser',
        queryParameters: {'url': 'https://www.bilibili.com/video/av170001'},
      );
      expect(NativeWebRoute.parse(wrapper)?.id, 'av170001');
    },
  );

  test(
    'existing native controls and list routes are available after confirmation',
    () {
      for (final (source, kind, expected) in [
        (
          'bilibili://history',
          NativeWebRouteKind.history,
          'bilibili://history',
        ),
        ('bilibili://rank', NativeWebRouteKind.rank, 'bilibili://rank'),
        (
          'bilibili://download',
          NativeWebRouteKind.download,
          'bilibili://download',
        ),
        ('bilibili://login', NativeWebRouteKind.login, 'bilibili://login'),
        ('bilibili://search', NativeWebRouteKind.search, 'bilibili://search'),
        (
          'bilibili://livearea',
          NativeWebRouteKind.liveHome,
          'bilibili://livearea',
        ),
        (
          'https://www.bilibili.com/history',
          NativeWebRouteKind.history,
          'bilibili://history',
        ),
        (
          'https://www.bilibili.com/v/popular/rank/all',
          NativeWebRouteKind.rank,
          'bilibili://rank',
        ),
        (
          'bilibili://main/favorite?tab=article',
          NativeWebRouteKind.favorite,
          'bilibili://main/favorite?tab=article',
        ),
        (
          'bilibili://medialist/123',
          NativeWebRouteKind.mediaList,
          'bilibili://medialist/123',
        ),
        (
          'bilibili://music/playlist/123',
          NativeWebRouteKind.mediaList,
          'bilibili://music/playlist/123',
        ),
        (
          'https://space.bilibili.com/123/relation/follow',
          NativeWebRouteKind.follow,
          'https://space.bilibili.com/123/relation/follow',
        ),
        (
          'https://space.bilibili.com/h5/follow?mid=123&type=fans',
          NativeWebRouteKind.fans,
          'https://space.bilibili.com/123/relation/fans',
        ),
        (
          'https://space.bilibili.com/123/lists/456',
          NativeWebRouteKind.collection,
          'https://space.bilibili.com/123/lists?sid=456',
        ),
        (
          'https://space.bilibili.com/123/channel/collectiondetail?sid=456',
          NativeWebRouteKind.collection,
          'https://space.bilibili.com/123/lists?sid=456',
        ),
        (
          'https://www.bilibili.com/medialist/detail/ml123',
          NativeWebRouteKind.mediaList,
          'https://www.bilibili.com/medialist/detail/ml123',
        ),
        (
          'https://www.bilibili.com/read/readlist/rl123',
          NativeWebRouteKind.articleList,
          'https://www.bilibili.com/read/readlist/rl123',
        ),
        (
          'https://www.bilibili.com/audio/au123',
          NativeWebRouteKind.audio,
          'https://www.bilibili.com/audio/au123',
        ),
        (
          'bilibili://m.bilibili.com/topic-detail?topic_id=123',
          NativeWebRouteKind.topic,
          'https://www.bilibili.com/topic-detail?topic_id=123',
        ),
        (
          'https://www.bilibili.com/bubble/home/123',
          NativeWebRouteKind.bubble,
          'https://www.bilibili.com/bubble/home/123',
        ),
        (
          'https://music.bilibili.com/h5-music-detail?music_id=MA123',
          NativeWebRouteKind.music,
          'https://music.bilibili.com/pc/music-detail?music_id=MA123',
        ),
        (
          'https://t.bilibili.com/vote/h5/index?vote_id=123',
          NativeWebRouteKind.vote,
          'https://www.bilibili.com/h5/vote?vote_id=123',
        ),
        (
          'https://www.bilibili.com/playlist/pl123?bvid=BV1xx411c7mD',
          NativeWebRouteKind.video,
          'https://www.bilibili.com/playlist/pl123?bvid=BV1xx411c7mD',
        ),
        (
          'https://m.bilibili.com/mobile/video/av170001',
          NativeWebRouteKind.video,
          'https://www.bilibili.com/video/av170001',
        ),
        (
          'https://www.bilibili.com/BV1xx411c7mD',
          NativeWebRouteKind.video,
          'https://www.bilibili.com/video/BV1xx411c7mD',
        ),
        (
          'bilibili://following/detail/cv123',
          NativeWebRouteKind.article,
          'https://www.bilibili.com/read/cv123',
        ),
        (
          'bilibili://album/123',
          NativeWebRouteKind.dynamic,
          'https://t.bilibili.com/123?type=2',
        ),
      ]) {
        final route = parse(source);
        expect(route?.kind, kind, reason: source);
        expect(route?.uri.toString(), expected, reason: source);
      }
    },
  );

  test('comment links keep verified target and anchors, not arbitrary enterUri', () {
    final video = parse(
      'https://www.bilibili.com/h5/comment/sub?oid=170001&pageType=1&root=123&comment_secondary_id=456',
    )!;
    expect(
      video.uri.toString(),
      'https://www.bilibili.com/video/av170001?comment_root_id=123&comment_secondary_id=456',
    );
    final dyn = parse('bilibili://comment/detail/17/123/456?anchor=789')!;
    expect(
      dyn.uri.toString(),
      'https://t.bilibili.com/123?comment_root_id=456&comment_secondary_id=789',
    );
    final validRedirect = Uri(
      scheme: 'bilibili',
      host: 'comment',
      path: '/detail/12/123/456',
      queryParameters: {'enterUri': 'bilibili://following/detail/321'},
    );
    expect(
      NativeWebRoute.parse(validRedirect)?.uri.toString(),
      'https://t.bilibili.com/321?comment_root_id=456',
    );
    final invalidRedirect = validRedirect.replace(
      queryParameters: {'enterUri': 'https://evil.test/opus/321'},
    );
    expect(NativeWebRoute.parse(invalidRedirect), isNull);
  });

  test(
    'untrusted lookalikes, embedded user info and unknown schemes never route',
    () {
      for (final url in [
        'https://example.com/video/BV1xx411c7mD',
        'https://www.bilibili.com.evil.test/video/BV1xx411c7mD',
        'https://evilbilibili.com/video/BV1xx411c7mD',
        'https://www.bilibili.com:8443/video/BV1xx411c7mD',
        'https://user@www.bilibili.com/video/BV1xx411c7mD',
        'https://www.bilibili.com@evil.test/video/BV1xx411c7mD',
        'file://www.bilibili.com/video/BV1xx411c7mD',
        'javascript:alert(1)',
        'custom://www.bilibili.com/video/BV1xx411c7mD',
        'bilibili://user@video/170001',
        'bilibili://video:123/170001',
        'bilibili://browser?url=https%3A%2F%2Fevil.test%2Fvideo%2Fav170001',
        'bilibili://browser?url=javascript%3Aalert%281%29',
      ]) {
        expect(parse(url), isNull, reason: url);
      }
    },
  );

  test(
    'web-only, short, ambiguous and malformed targets are not native guesses',
    () {
      for (final url in [
        'https://www.bilibili.com/toy/abc/index.html',
        'https://member.bilibili.com/platform/notice?aid=170001',
        'https://passport.bilibili.com/login',
        'https://api.bilibili.com/video/av170001',
        'https://www.bilibili.com/video/prefixav170001',
        'https://www.bilibili.com/video/av0',
        'https://www.bilibili.com/video/av9999999999999999',
        'https://www.bilibili.com/video/av170001/other',
        'https://www.bilibili.com/video/av170001%2Fx',
        'https://www.bilibili.com/video/BV1000000000',
        'https://space.bilibili.com/0',
        'https://space.bilibili.com/123/lists/not-a-number',
        'https://space.bilibili.com/123?sid=456',
        'https://www.bilibili.com/bangumi/play/md123',
        'https://b23.tv/abc',
        'https://t.bilibili.com/vote/h5/index?vote_id=abc',
        'bilibili://toy/detail/everyday',
        'bilibili://space/realname/123',
        'bilibili://comment/detail/11/123/456',
        'https://search.bilibili.com/all?keyword=',
      ]) {
        expect(parse(url), isNull, reason: url);
      }
    },
  );
}
