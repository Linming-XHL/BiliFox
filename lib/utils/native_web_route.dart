import 'bili_web_route.dart';

enum NativeWebRouteKind {
  home('B站首页'),
  video('视频'),
  member('个人空间'),
  live('直播间'),
  bangumi('番剧'),
  course('课程'),
  dynamic('动态'),
  article('专栏'),
  search('搜索'),
  follow('关注列表'),
  fans('粉丝列表'),
  followed('共同关注'),
  favorite('收藏'),
  mediaList('收藏夹／播放列表'),
  collection('合集'),
  articleList('专栏文集'),
  audio('音频'),
  topic('话题'),
  rank('排行榜'),
  history('历史记录'),
  download('下载管理'),
  login('登录'),
  liveHome('直播首页'),
  music('音乐'),
  bubble('圈子'),
  vote('投票');

  const NativeWebRouteKind(this.label);
  final String label;
}

/// A side-effect-free allowlist of web and app links that BiliFox can open
/// natively. The original URL is never passed to native routing: only the
/// validated resource identifier and relevant navigation options are kept.
final class NativeWebRoute {
  const NativeWebRoute._(this.kind, this.id, this.uri);

  final NativeWebRouteKind kind;
  final String id;
  final Uri uri;

  String get fallbackTitle => switch (kind) {
    .home => kind.label,
    .search when id.isNotEmpty => '搜索：$id',
    _ when uri.queryParameters.containsKey('comment_root_id') =>
      '${kind.label}评论 · $id',
    _ => id.isEmpty ? kind.label : '${kind.label} · $id',
  };

  static final _digits = RegExp(r'^\d{1,19}$');
  static final _av = RegExp(r'^av(\d{1,16})$', caseSensitive: false);
  static final _bv = RegExp(
    r'^[Bb][Vv]1[FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf]{9}$',
  );
  static const _mainHosts = {
    'www.bilibili.com',
    'm.bilibili.com',
    'bilibili.com',
  };

  static bool _validId(String? value) =>
      value != null &&
      _digits.hasMatch(value) &&
      (int.tryParse(value) ?? 0) > 0;

  static bool _validAid(String value) =>
      _validId(value) && int.parse(value) < (1 << 51);

  static Map<String, String> _options(Uri source, {bool video = false}) {
    final query = source.queryParameters;
    final keep = <String, String>{};
    for (final key in {
      'start_progress',
      'dm_progress',
      if (video) 'p',
      if (video) 'cid',
      if (video) 'comment_root_id',
      if (video) 'comment_secondary_id',
    }) {
      if (_validId(query[key])) keep[key] = query[key]!;
    }
    final t = query['t'];
    if (t != null && RegExp(r'^\d{1,9}(\.\d{1,6})?$').hasMatch(t)) {
      keep['t'] = t;
    }
    return keep;
  }

  static Uri _web(String host, String path, [Map<String, String>? query]) =>
      Uri(
        scheme: 'https',
        host: host,
        path: path,
        queryParameters: query == null || query.isEmpty ? null : query,
      );

  static Uri _deep(
    String host, [
    String path = '',
    Map<String, String>? query,
  ]) => Uri(
    scheme: 'bilibili',
    host: host,
    path: path,
    queryParameters: query == null || query.isEmpty ? null : query,
  );

  static NativeWebRoute? _video(Uri source, String id, {bool deep = false}) {
    if (_bv.hasMatch(id)) {
      id = 'BV${id.substring(2)}';
    } else {
      final aid = _av.firstMatch(id)?.group(1) ?? (deep ? id : null);
      if (aid == null || !_validAid(aid)) return null;
      id = 'av${int.parse(aid)}';
    }

    final options = _options(source, video: true);
    // Web routing interprets 'p'; the app-link form interprets 'cid'.
    final target = deep && options.containsKey('cid')
        ? _deep(
            'video',
            '/${id.startsWith('av') ? id.substring(2) : id}',
            options,
          )
        : _web('www.bilibili.com', '/video/$id', options);
    return NativeWebRoute._(.video, id, target);
  }

  static NativeWebRoute? _playlist(Uri source, String value) {
    if (!value.startsWith('pl') || !_validId(value.substring(2))) return null;
    final bvid = source.queryParameters['bvid'];
    if (bvid == null || !_bv.hasMatch(bvid)) return null;
    final canonical = 'BV${bvid.substring(2)}';
    return _catalog(.video, canonical, 'www.bilibili.com', '/playlist/$value', {
      'bvid': canonical,
    });
  }

  static NativeWebRoute _member(String id) =>
      NativeWebRoute._(.member, id, _web('space.bilibili.com', '/$id'));

  static NativeWebRoute _live(String id) =>
      NativeWebRoute._(.live, id, _web('live.bilibili.com', '/$id'));

  static NativeWebRoute _dynamic(String id, Uri source) {
    final options = _options(source, video: true)
      ..removeWhere(
        (key, _) => key != 'comment_root_id' && key != 'comment_secondary_id',
      );
    if (source.queryParameters['type'] == '2') options['type'] = '2';
    return NativeWebRoute._(
      .dynamic,
      id,
      _web('t.bilibili.com', '/$id', options),
    );
  }

  static NativeWebRoute _article(String id) =>
      NativeWebRoute._(.article, id, _web('www.bilibili.com', '/read/cv$id'));

  static NativeWebRoute _pgc(Uri source, String id, {bool course = false}) =>
      NativeWebRoute._(
        course ? .course : .bangumi,
        id,
        _web(
          'www.bilibili.com',
          '/${course ? 'cheese' : 'bangumi'}/play/$id',
          _options(source),
        ),
      );

  static NativeWebRoute? _search(String? keyword) {
    if (keyword == null || keyword.trim().isEmpty || keyword.length > 500) {
      return null;
    }
    return NativeWebRoute._(
      .search,
      keyword,
      _web('search.bilibili.com', '/all', {'keyword': keyword}),
    );
  }

  static NativeWebRoute _homeRoute() =>
      NativeWebRoute._(.home, 'home', _deep('root'));

  static NativeWebRoute _simple(
    NativeWebRouteKind kind,
    String host, [
    String path = '',
    Map<String, String>? query,
    String? id,
  ]) => NativeWebRoute._(kind, id ?? '', _deep(host, path, query));

  static NativeWebRoute _catalog(
    NativeWebRouteKind kind,
    String id,
    String host,
    String path, [
    Map<String, String>? query,
  ]) => NativeWebRoute._(kind, id, _web(host, path, query));

  static NativeWebRoute? _relation(String? mid, String? type) {
    if (!_validId(mid)) return null;
    final kind = switch (type) {
      'follow' => NativeWebRouteKind.follow,
      'fans' => NativeWebRouteKind.fans,
      'followed' => NativeWebRouteKind.followed,
      _ => null,
    };
    if (kind == null) return null;
    return _catalog(kind, mid!, 'space.bilibili.com', '/$mid/relation/$type');
  }

  static NativeWebRoute _favorite(String? tab) {
    final knownTab = const {
      'video',
      'bangumi',
      'cinema',
      'article',
      'note',
      'topic',
      'cheese',
    }.contains(tab);
    return _simple(
      .favorite,
      'main',
      '/favorite',
      knownTab ? {'tab': tab!} : null,
    );
  }

  static NativeWebRoute? _topic(Uri source) {
    final id = source.queryParameters['topic_id'];
    if (!_validId(id)) return null;
    return _catalog(.topic, id!, 'www.bilibili.com', '/topic-detail', {
      'topic_id': id,
    });
  }

  static NativeWebRoute? _vote(Uri source) {
    final id = source.queryParameters['vote_id'];
    final dynamicId = source.queryParameters['dynamic_id'];
    if (!_validId(id)) return null;
    return _catalog(.vote, id!, 'www.bilibili.com', '/h5/vote', {
      'vote_id': id,
      if (_validId(dynamicId)) 'dynamic_id': dynamicId!,
    });
  }

  static NativeWebRoute? _comment(
    String? type,
    String? oid,
    String? root,
    String? secondary, {
    String? enterUri,
  }) {
    if (!_validId(oid) || !_validId(root)) return null;
    // For video and dynamic comments map to the existing validated native
    // content route with its comment anchor. Do not accept arbitrary enterUri.
    final comment = {
      'comment_root_id': root!,
      if (_validId(secondary)) 'comment_secondary_id': secondary!,
    };
    if (type == '1' && _validAid(oid!)) {
      return _catalog(
        .video,
        'av$oid',
        'www.bilibili.com',
        '/video/av$oid',
        comment,
      );
    }
    if (type == '17') {
      return _catalog(.dynamic, oid!, 't.bilibili.com', '/$oid', comment);
    }
    if (const {'11', '12'}.contains(type) && enterUri != null) {
      final parsed = Uri.tryParse(enterUri);
      final dynamic =
          parsed == null ||
              !(parsed.scheme == 'bilibili' &&
                      const {'following', 'opus'}.contains(parsed.host) ||
                  BiliWebRoute.isOfficialWebUri(parsed) &&
                      (parsed.host == 't.bilibili.com' ||
                          _mainHosts.contains(parsed.host) &&
                              parsed.pathSegments.isNotEmpty &&
                              const {
                                'opus',
                                'dynamic',
                              }.contains(parsed.pathSegments.first)))
          ? null
          : NativeWebRoute.parse(parsed);
      if (dynamic?.kind == NativeWebRouteKind.dynamic) {
        final id = dynamic!.id;
        return _catalog(.dynamic, id, 't.bilibili.com', '/$id', comment);
      }
    }
    return null;
  }

  /// Return null for unrecognized, malformed, untrusted, or web-only routes.
  /// Short links are resolved externally through a bounded anonymous HEAD
  /// chain and their final URI is then passed here.
  static NativeWebRoute? parse(Uri source) {
    try {
      return _parse(source);
    } on FormatException {
      return null;
    }
  }

  static NativeWebRoute? _parse(Uri source) {
    final segments = source.pathSegments.toList();
    if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
    if (segments.any((s) => s.isEmpty || s.contains('/') || s.contains('\\'))) {
      return null;
    }
    final host = source.host;
    if (source.scheme == 'bilibili') {
      if (source.userInfo.isNotEmpty || source.hasPort) return null;
      final web = BiliWebRoute.webUriFromAppLink(
        source,
        allowOfficialHostPath: true,
      );
      if (web != null) return parse(web);
      if (segments.isEmpty) {
        switch (host) {
          case 'history':
            return _simple(.history, 'history');
          case 'rank':
            return _simple(.rank, 'rank');
          case 'download':
            return _simple(.download, 'download');
          case 'login':
            return _simple(.login, 'login');
          case 'livearea':
            return _simple(.liveHome, 'livearea');
          case 'search' when !source.queryParameters.containsKey('keyword'):
            return _simple(.search, 'search');
        }
      }
      if (host == 'main' && segments.length == 1 && segments[0] == 'favorite') {
        return _favorite(source.queryParameters['tab']);
      }
      if (host == 'medialist' &&
          segments.length == 1 &&
          _validId(segments[0])) {
        return _simple(
          .mediaList,
          'medialist',
          '/${segments[0]}',
          null,
          segments[0],
        );
      }
      if (host == 'music' &&
          segments.length == 2 &&
          segments[0] == 'playlist' &&
          _validId(segments[1])) {
        return _simple(
          .mediaList,
          'music',
          '/playlist/${segments[1]}',
          null,
          segments[1],
        );
      }
      if (host == 'comment' &&
          segments.length >= 4 &&
          segments.length <= 5 &&
          const {'detail', 'msg_fold'}.contains(segments[0])) {
        return _comment(
          segments[1],
          segments[2],
          segments[3],
          source.queryParameters['anchor'],
          enterUri: source.queryParameters['enterUri'],
        );
      }
      if (host == 'following' &&
          segments.length == 2 &&
          segments[0] == 'detail' &&
          segments[1].startsWith('cv') &&
          _validId(segments[1].substring(2))) {
        return _article(segments[1].substring(2));
      }
      if (host == 'album' && segments.length == 1 && _validId(segments[0])) {
        final id = segments[0];
        return _catalog(.dynamic, id, 't.bilibili.com', '/$id', {'type': '2'});
      }
      if (host == 'root' && segments.isEmpty) return _homeRoute();
      if (host == 'video' && segments.length == 1) {
        return _video(source, segments[0], deep: true);
      }
      if (host == 'space' && segments.length == 1 && _validId(segments[0])) {
        return _member(segments[0]);
      }
      if (host == 'live' && segments.length == 1 && _validId(segments[0])) {
        return _live(segments[0]);
      }
      if (host == 'article' && segments.length == 1 && _validId(segments[0])) {
        return _article(segments[0]);
      }
      if ((host == 'opus' && segments.length == 1 && _validId(segments[0])) ||
          (host == 'following' &&
              segments.length == 2 &&
              segments[0] == 'detail' &&
              _validId(segments[1]))) {
        return _dynamic(segments.last, source);
      }
      if ((host == 'pgc' || host == 'bangumi' || host == 'cheese') &&
          segments.length >= 2 &&
          segments[0] == 'season' &&
          _validId(segments.last)) {
        if (segments.length == 2) {
          return _pgc(source, 'ss${segments.last}', course: host == 'cheese');
        }
        if (host == 'pgc' && segments.length == 3 && segments[1] == 'ep') {
          return _pgc(source, 'ep${segments.last}');
        }
      }
      if (host == 'search' && segments.isEmpty) {
        return _search(source.queryParameters['keyword']);
      }
      return null;
    }

    if (!BiliWebRoute.isOfficialWebUri(source) ||
        BiliWebRoute.preferWebView(source)) {
      return null;
    }
    if (host == 'space.bilibili.com') {
      if (segments.length == 2 &&
          segments[0] == 'h5' &&
          segments[1] == 'follow') {
        return _relation(
          source.queryParameters['mid'],
          source.queryParameters['type'],
        );
      }
      if (segments.length == 3 && segments[1] == 'relation') {
        return _relation(segments[0], segments[2]);
      }
      if (segments.isNotEmpty && _validId(segments.first)) {
        final mid = segments.first;
        final sid =
            source.queryParameters['sid'] ??
            (segments.length == 3 && segments[1] == 'lists'
                ? segments[2]
                : null);
        if (_validId(sid) &&
            ((segments.length == 2 && segments[1] == 'lists') ||
                (segments.length == 3 &&
                    (segments[1] == 'lists' ||
                        (segments[1] == 'channel' &&
                            segments[2] == 'collectiondetail'))))) {
          return _catalog(
            .collection,
            sid!,
            'space.bilibili.com',
            '/$mid/lists',
            {'sid': sid},
          );
        }
      }
    }
    if (host == 'live.bilibili.com' && segments.isEmpty)
      return _simple(.liveHome, 'livearea');
    if (host == 't.bilibili.com' &&
        segments.length == 3 &&
        segments[0] == 'vote' &&
        segments[1] == 'h5' &&
        segments[2] == 'index')
      return _vote(source);
    if (host == 'music.bilibili.com' &&
        (segments.length == 1 && segments[0] == 'h5-music-detail' ||
            segments.length == 2 &&
                segments[0] == 'pc' &&
                segments[1] == 'music-detail')) {
      final id = source.queryParameters['music_id'];
      if (id != null && RegExp(r'^MA[A-Za-z0-9]{1,40}$').hasMatch(id)) {
        return _catalog(.music, id, 'music.bilibili.com', '/pc/music-detail', {
          'music_id': id,
        });
      }
    }
    if (host == 'space.bilibili.com' &&
        segments.isNotEmpty &&
        _validId(segments.first) &&
        !source.queryParameters.containsKey('sid')) {
      // These are ordinary profile tabs, all represented by the native
      // profile screen. Other actions (e.g., collection or relation links)
      // retain their existing web experience rather than open the wrong page.
      if (segments.length == 1 ||
          (segments.length == 2 &&
              const {
                'dynamic',
                'video',
                'article',
                'favlist',
                'bangumi',
                'audio',
              }.contains(segments[1]))) {
        return _member(segments.first);
      }
      return null;
    }
    if (host == 'live.bilibili.com' &&
        segments.length == 1 &&
        _validId(segments[0])) {
      return _live(segments[0]);
    }
    if (host == 't.bilibili.com' &&
        segments.length == 1 &&
        _validId(segments[0])) {
      return _dynamic(segments[0], source);
    }
    if (host == 'search.bilibili.com' &&
        (segments.isEmpty ||
            (segments.length == 1 &&
                const {'all', 'video'}.contains(segments[0])))) {
      return _search(source.queryParameters['keyword']);
    }
    if (!_mainHosts.contains(host)) return null;
    if (segments.isEmpty ||
        (segments.length == 1 && segments[0] == 'index.html')) {
      return _homeRoute();
    }
    if (segments.length == 1) {
      switch (segments[0]) {
        case 'history':
          return _simple(.history, 'history');
        case 'topic' || 'topic-detail':
          return _topic(source);
        default:
          return _video(source, segments[0]);
      }
    }
    if (segments.length >= 3 &&
        segments[0] == 'v' &&
        segments[1] == 'popular' &&
        segments[2] == 'rank' &&
        (segments.length == 3 ||
            segments.length == 4 && segments[3] == 'all')) {
      return _simple(.rank, 'rank');
    }
    if (segments.length == 2 && segments[0] == 'h5') {
      if (segments[1] == 'topic-detail' || segments[1] == 'topic')
        return _topic(source);
      if (segments[1] == 'vote') return _vote(source);
    }
    if (segments.length == 3 &&
        segments[0] == 'h5' &&
        segments[1] == 'comment' &&
        segments[2] == 'sub') {
      final query = source.queryParameters;
      return _comment(
        query['pageType'],
        query['oid'],
        query['root'],
        query['comment_secondary_id'],
      );
    }
    if (segments.length == 3 &&
        const {'mobile', 'h5', 'v'}.contains(segments[0]) &&
        segments[1] == 'video') {
      return _video(source, segments[2]);
    }
    if (segments.length == 3) {
      final id = segments[2];
      if (segments[0] == 'medialist' &&
          segments[1] == 'detail' &&
          id.startsWith('ml') &&
          _validId(id.substring(2))) {
        return _catalog(
          .mediaList,
          id.substring(2),
          'www.bilibili.com',
          '/medialist/detail/$id',
        );
      }
      if (segments[0] == 'read' &&
          segments[1] == 'readlist' &&
          id.startsWith('rl') &&
          _validId(id.substring(2))) {
        return _catalog(
          .articleList,
          id.substring(2),
          'www.bilibili.com',
          '/read/readlist/$id',
        );
      }
      if (const {'bubble', 'tribee'}.contains(segments[0]) &&
          segments[1] == 'home' &&
          _validId(id)) {
        return _catalog(.bubble, id, 'www.bilibili.com', '/bubble/home/$id');
      }
    }
    if (segments.length == 2) {
      switch (segments[0]) {
        case 'video':
          return _video(source, segments[1]);
        case 'playlist':
          return _playlist(source, segments[1]);
        case 'space':
          return _validId(segments[1]) ? _member(segments[1]) : null;
        case 'opus' || 'dynamic':
          return _validId(segments[1]) ? _dynamic(segments[1], source) : null;
        case 'audio':
          final value = segments[1];
          if (value.startsWith('au') && _validId(value.substring(2))) {
            return _catalog(
              .audio,
              value.substring(2),
              'www.bilibili.com',
              '/audio/$value',
            );
          }
        case 'read':
          final value = segments[1];
          if (value.startsWith('cv') && _validId(value.substring(2))) {
            return _article(value.substring(2));
          }
      }
    }
    if (segments.length == 3 &&
        (segments[0] == 'bangumi' || segments[0] == 'cheese') &&
        (segments[1] == 'play' || segments[1] == 'media')) {
      final id = segments[2];
      if (id.length > 2 &&
          const {'ss', 'ep'}.contains(id.substring(0, 2)) &&
          _validId(id.substring(2))) {
        return _pgc(source, id, course: segments[0] == 'cheese');
      }
    }
    return null;
  }
}
