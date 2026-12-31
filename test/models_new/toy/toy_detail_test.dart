import 'package:bilifox/models_new/toy/toy_detail.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = 68579537990656;
  const rid = 419706119;
  const page = 'https://www.bilibili.com/toy/ff55Ygn1nRs4YGLo/index.html';
  final identity = ToyWebIdentity.fromUri(Uri.parse(page))!;

  Map<String, Object?> detail({
    int toyId = id,
    Object? replyOid = '$rid',
    String url = page,
    Object? stats = const {'like': 4700, 'favorite': 4998, 'comment': 132},
    Object? actions = const {'like': false, 'favorite': true},
    Object? author,
  }) => {
    'code': 0,
    'data': {
      'id': toyId,
      'rid': replyOid,
      // Do not mistake an associated video or dynamic for a Toy reply oid.
      'video_aid': 117825213570793,
      'dyn_id': '1284323765600124935',
      'url': url,
      'title': '全球模拟飞行',
      'dyn_stat': stats,
      'user_action': actions,
      'user_info': author,
    },
  };

  group('public Toy identity', () {
    test('only trusted https and path determines identity', () {
      for (final url in [
        'https://www.bilibili.com/toy/ff55Ygn1nRs4YGLo',
        'https://m.bilibili.com/toy/ff55Ygn1nRs4YGLo/',
        'https://www.bilibili.com/toy/ff55Ygn1nRs4YGLo/play.html?foo=1#bar',
        '$page?toy_id=1#comment',
      ]) {
        expect(ToyWebIdentity.pageKey(Uri.parse(url)), page);
      }
      for (final url in [
        'http://www.bilibili.com/toy/ff55Ygn1nRs4YGLo/index.html',
        'https://www.bilibili.com.evil.invalid/toy/ff55Ygn1nRs4YGLo/index.html',
        'https://bilibili.com:444/toy/ff55Ygn1nRs4YGLo/index.html',
        'https://attacker@www.bilibili.com/toy/ff55Ygn1nRs4YGLo/index.html',
        'https://account.bilibili.com/toy/ff55Ygn1nRs4YGLo/index.html',
        'https://www.bilibili.com/toy/',
        'https://www.bilibili.com/toy/abc%2Fdef/index.html',
        'https://www.bilibili.com/toy/a/b/c.html',
        'https://www.bilibili.com/toy/a/assets.js',
      ]) {
        expect(ToyWebIdentity.fromUri(Uri.parse(url)), isNull, reason: url);
      }
    });

    test('extracts exact published metadata and refuses ambiguous IDs', () {
      expect(
        ToyWebIdentity.extractToyId(
          '<script>window.__TOY_META__={toy_id:$id,author_mid:42};</script>',
        ),
        id,
      );
      expect(
        ToyWebIdentity.extractToyId(
          '<script>window.__TOY_META__={"author_mid":42,"toy_id":$id};</script>',
        ),
        id,
      );
      for (final html in [
        '<script>window.__TOY_EXTRA__={toy_id:$id};</script>',
        '<script>window.__TOY_META__={toy_id:1,toy_id:2};</script>',
        '<script>window.__TOY_META__={toy_id:1};window.__TOY_META__={toy_id:2};</script>',
        '<script>window.__TOY_META__={toy_id:0};</script>',
        '<script>window.__TOY_META__={author_mid:$id};</script>',
        '<script>window.__TOY_META__={toy_id:1.5};</script>',
        '<script>window.__TOY_META__={toy_id:1+2};</script>',
      ]) {
        expect(ToyWebIdentity.extractToyId(html), isNull, reason: html);
      }
    });
  });
  group('Toy interaction detail', () {
    test('valid source supplies actual community type, rid and counters', () {
      final result = ToyDetail.fromResponse(
        detail(),
        expectedId: id,
        identity: identity,
      )!;
      expect(result.id, id);
      expect(result.replyOid, rid);
      expect(ToyDetail.replyType, 11);
      expect(result.title, '全球模拟飞行');
      expect(result.likes, 4700);
      expect(result.favorites, 4998);
      expect(result.comments, 132);
      expect(result.liked, false);
      expect(result.favorited, true);
    });

    test('alternate public shell path maps to canonical Toy share URL', () {
      final alternate = ToyWebIdentity.fromUri(
        Uri.parse('https://www.bilibili.com/toy/ff55Ygn1nRs4YGLo/bili.html'),
      )!;
      expect(alternate.page.path, '/toy/ff55Ygn1nRs4YGLo/bili.html');
      final result = ToyDetail.fromResponse(
        detail(),
        expectedId: id,
        identity: alternate,
      )!;
      expect(result.page.toString(), page);
    });

    test('local action updates immediately and does not double count', () {
      final before = ToyDetail.fromResponse(
        detail(),
        expectedId: id,
        identity: identity,
      )!;
      final after = before.withActions(liked: true);
      expect(after.liked, isTrue);
      expect(after.likes, before.likes + 1);
      expect(after.favorites, before.favorites);
      expect(after.comments, before.comments);
      expect(after.withActions(liked: true).likes, after.likes);
      expect(after.withActions(liked: false).likes, before.likes);
      expect(
        after.withActions(favorited: false).favorites,
        before.favorites - 1,
      );
      final zero = ToyDetail.fromResponse(
        detail(
          stats: const {'like': 0, 'favorite': 0, 'comment': 0},
          actions: const {'like': true, 'favorite': true},
        ),
        expectedId: id,
        identity: identity,
      )!;
      expect(zero.withActions(liked: false, favorited: false).likes, 0);
      expect(zero.withActions(liked: false, favorited: false).favorites, 0);
    });

    test('confirmed mutation survives stale reads until acknowledged', () {
      final before = ToyDetail.fromResponse(
        detail(),
        expectedId: id,
        identity: identity,
      )!;
      final confirmation = ToyActionConfirmation();
      final liked = before.withActions(liked: true);
      confirmation.confirm(favorite: false, displayed: liked);
      final stale = ToyDetail.fromResponse(
        detail(stats: const {'like': 4701, 'favorite': 5000, 'comment': 133}),
        expectedId: id,
        identity: identity,
      )!;
      expect(confirmation.reconcile(stale).liked, isTrue);
      expect(confirmation.reconcile(stale).likes, 4701);
      expect(confirmation.reconcile(stale).favorites, 5000);
      expect(confirmation.reconcile(stale).comments, 133);
      final confirmed = ToyDetail.fromResponse(
        detail(
          stats: const {'like': 4702, 'favorite': 5000, 'comment': 133},
          actions: const {'like': true, 'favorite': true},
        ),
        expectedId: id,
        identity: identity,
      )!;
      expect(confirmation.reconcile(confirmed).likes, 4702);
      expect(confirmation.reconcile(before).liked, isFalse);
    });

    test('page/account reset and bounded grace restore server authority', () {
      var clock = DateTime(2026, 12, 31);
      final before = ToyDetail.fromResponse(
        detail(),
        expectedId: id,
        identity: identity,
      )!;
      final confirmation = ToyActionConfirmation(now: () => clock);
      confirmation.confirm(
        favorite: false,
        displayed: before.withActions(liked: true),
      );
      confirmation.confirm(
        favorite: true,
        displayed: before.withActions(favorited: false),
      );
      expect(confirmation.reconcile(before).liked, isTrue);
      expect(confirmation.reconcile(before).favorited, isFalse);
      clock = clock.add(const Duration(seconds: 11));
      expect(confirmation.reconcile(before).liked, isFalse);
      expect(confirmation.reconcile(before).favorited, isTrue);
      confirmation.confirm(
        favorite: false,
        displayed: before.withActions(liked: true),
      );
      confirmation.clear();
      expect(confirmation.reconcile(before).liked, isFalse);
    });

    test('full rail needs verified author and follow state', () {
      final value = ToyDetail.fromResponse(
        detail(
          author: const {'mid': 13450091, 'name': '作者'},
          actions: const {'like': false, 'favorite': true, 'follow': false},
        ),
        expectedId: id,
        identity: identity,
      )!;
      expect(value.author?.mid, 13450091);
      expect(value.author?.name, '作者');
      expect(value.author?.followed, isFalse);
      final confirmation = ToyActionConfirmation();
      confirmation.confirmFollow(value.author!.withFollow(true));
      expect(confirmation.reconcile(value).author?.followed, isTrue);
      final missing = ToyDetail.fromResponse(
        detail(),
        expectedId: id,
        identity: identity,
      )!;
      expect(confirmation.reconcile(missing).author, isNull);
      expect(confirmation.reconcile(value).author?.followed, isFalse);
    });

    test('missing or mismatched fields do not enable native interactions', () {
      for (final response in [
        detail(toyId: 23),
        detail(replyOid: null),
        detail(replyOid: 0),
        detail(url: 'https://www.bilibili.com/toy/different/index.html'),
        detail(url: 'https://evil.invalid/toy/ff55Ygn1nRs4YGLo/index.html'),
        detail(stats: const {'like': -1, 'favorite': 1, 'comment': 2}),
        detail(stats: const {'like': 1, 'comment': 1}),
        detail(actions: const {'like': true}),
        detail(actions: const {'like': 1, 'favorite': true}),
        {'code': -101},
      ]) {
        expect(
          ToyDetail.fromResponse(response, expectedId: id, identity: identity),
          isNull,
          reason: response.toString(),
        );
      }
    });
  });
}
