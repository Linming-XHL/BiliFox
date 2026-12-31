import 'package:bilifox/utils/bili_web_route.dart';

/// Public Toy page identity. Unlike video IDs, a Toy slug is not a comment oid.
/// Queries and fragments are presentation state, not resource identity.
final class ToyWebIdentity {
  const ToyWebIdentity._(this.page);

  final Uri page;

  static ToyWebIdentity? fromUri(Uri? uri) {
    if (uri == null || uri.scheme != 'https' || !BiliWebRoute.isToy(uri)) {
      return null;
    }
    final segments = [...uri.pathSegments];
    if (segments.last.isEmpty) segments.removeLast();
    if (segments.length < 2 ||
        segments.length > 3 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(segments[1])) {
      return null;
    }
    if (segments.length == 2) {
      segments.add('index.html');
    } else if (!RegExp(r'^[A-Za-z0-9_-]+\.html$').hasMatch(segments[2])) {
      return null;
    }
    return ToyWebIdentity._(
      Uri(scheme: 'https', host: 'www.bilibili.com', pathSegments: segments),
    );
  }

  static String? pageKey(Uri? uri) {
    final identity = fromUri(uri);
    if (identity == null) return null;
    return identity.page
        .replace(
          pathSegments: ['toy', identity.page.pathSegments[1], 'index.html'],
        )
        .toString();
  }

  /// The official public HTML (including the login-gate document) publishes
  /// window.__TOY_META__ with toy_id. Do not accept a query parameter, a
  /// guessed numeric slug, any iframe message, or an unrelated numeric ID.
  /// The returned API detail is separately checked against this page.
  static int? extractToyId(String html) {
    final assignments = RegExp(
      r'window\.__TOY_META__\s*=\s*\{([^{}]{0,4096})\}',
    ).allMatches(html);
    int? id;
    for (final assignment in assignments) {
      final entries = RegExp(
        r'''(?:^|,)\s*(?:"toy_id"|'toy_id'|toy_id)\s*:\s*(\d{1,19})(?=\s*(?:,|$))''',
      ).allMatches(assignment.group(1)!);
      if (entries.length != 1) return null;
      final value = _positiveInt(entries.single.group(1));
      if (value == null || (id != null && id != value)) return null;
      id = value;
    }
    return id;
  }

  static int? _positiveInt(Object? value) {
    final number = switch (value) {
      int n => n,
      String s => int.tryParse(s),
      _ => null,
    };
    return number != null && number > 0 ? number : null;
  }

  bool matches(Uri? uri) => pageKey(uri) == pageKey(page);
}

/// Verified public author identity and account-specific follow state.
final class ToyAuthor {
  const ToyAuthor({
    required this.mid,
    required this.name,
    required this.followed,
  });

  final int mid;
  final String name;
  final bool followed;

  ToyAuthor withFollow(bool value) =>
      ToyAuthor(mid: mid, name: name, followed: value);

  static ToyAuthor? fromResponse(Object? value, Object? follow) {
    if (value is! Map || follow is! bool) return null;
    final mid = ToyWebIdentity._positiveInt(value['mid']);
    final name = value['name'];
    if (mid == null || name is! String || name.trim().isEmpty) return null;
    return ToyAuthor(mid: mid, name: name, followed: follow);
  }
}

/// The fields of the official /x/toy/detail response used by native controls.
final class ToyDetail {
  const ToyDetail._({
    required this.id,
    required this.replyOid,
    required this.title,
    required this.page,
    required this.likes,
    required this.favorites,
    required this.comments,
    required this.liked,
    required this.favorited,
    required this.author,
  });

  static const replyType = 11;

  final int id;
  final int replyOid;
  final String title;
  final Uri page;
  final int likes;
  final int favorites;
  final int comments;
  final bool liked;
  final bool favorited;
  final ToyAuthor? author;

  /// A single locally requested action. Reapplying the same selection is
  /// idempotent, and counters cannot become negative.
  ToyDetail withActions({bool? liked, bool? favorited, bool? followed}) {
    final nextLike = liked ?? this.liked;
    final nextFavorite = favorited ?? this.favorited;
    int adjust(int count, bool before, bool after) => before == after
        ? count
        : after
        ? count + 1
        : count > 0
        ? count - 1
        : 0;
    return ToyDetail._(
      id: id,
      replyOid: replyOid,
      title: title,
      page: page,
      likes: adjust(likes, this.liked, nextLike),
      favorites: adjust(favorites, this.favorited, nextFavorite),
      comments: comments,
      liked: nextLike,
      favorited: nextFavorite,
      author: followed == null ? author : author?.withFollow(followed),
    );
  }

  /// Validate the server's ID and canonical URL before creating controls.
  /// The community reply oid is the independent rid field, not toy_id,
  /// dynamic id or associated video aid. Missing data leaves the web UI intact.
  static ToyDetail? fromResponse(
    Object? response, {
    required int expectedId,
    required ToyWebIdentity identity,
  }) {
    if (response is! Map || response['code'] != 0) return null;
    final data = response['data'];
    if (data is! Map || ToyWebIdentity._positiveInt(data['id']) != expectedId) {
      return null;
    }
    final url = data['url'];
    final title = data['title'];
    final rid = ToyWebIdentity._positiveInt(data['rid']);
    final stat = data['dyn_stat'];
    final action = data['user_action'];
    if (url is! String ||
        !identity.matches(Uri.tryParse(url)) ||
        title is! String ||
        title.trim().isEmpty ||
        rid == null ||
        stat is! Map ||
        action is! Map ||
        action['like'] is! bool ||
        action['favorite'] is! bool) {
      return null;
    }
    int? count(String key) {
      final value = stat[key];
      return value is int && value >= 0 ? value : null;
    }

    final likes = count('like');
    final favorites = count('favorite');
    final comments = count('comment');
    if (likes == null || favorites == null || comments == null) return null;
    return ToyDetail._(
      id: expectedId,
      replyOid: rid,
      title: title,
      page: ToyWebIdentity.fromUri(Uri.tryParse(url))!.page,
      likes: likes,
      favorites: favorites,
      comments: comments,
      liked: action['like'] as bool,
      favorited: action['favorite'] as bool,
      author: ToyAuthor.fromResponse(data['user_info'], action['follow']),
    );
  }
}

/// Read-after-write can return stale cached state. Only a successful mutation
/// creates a pending confirmation; later reads may reconcile it once the
/// server observes that state. One instance is scoped to a page and account.
final class ToyActionConfirmation {
  ToyActionConfirmation({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  static const _grace = Duration(seconds: 10);
  ({bool value, int count, DateTime until})? _like;
  ({bool value, int count, DateTime until})? _favorite;
  ({int mid, bool value, DateTime until})? _follow;

  void confirm({required bool favorite, required ToyDetail displayed}) {
    final until = _now().add(_grace);
    if (favorite) {
      _favorite = (
        value: displayed.favorited,
        count: displayed.favorites,
        until: until,
      );
    } else {
      _like = (value: displayed.liked, count: displayed.likes, until: until);
    }
  }

  void confirmFollow(ToyAuthor author) {
    _follow = (
      mid: author.mid,
      value: author.followed,
      until: _now().add(_grace),
    );
  }

  void clear() {
    _follow = null;
    _like = null;
    _favorite = null;
  }

  ToyDetail reconcile(ToyDetail server) {
    final now = _now();
    if (_like case final pending?) {
      if (server.liked == pending.value || !now.isBefore(pending.until)) {
        _like = null;
      }
    }
    if (_favorite case final pending?) {
      if (server.favorited == pending.value || !now.isBefore(pending.until)) {
        _favorite = null;
      }
    }
    final author = server.author;
    if (_follow case final pending?) {
      if (author == null ||
          author.mid != pending.mid ||
          author.followed == pending.value ||
          !now.isBefore(pending.until)) {
        _follow = null;
      }
    }
    // A stale counter might already include our mutation even when its
    // selected flag is stale. Preserve the displayed count, not a second +1.
    return ToyDetail._(
      id: server.id,
      replyOid: server.replyOid,
      title: server.title,
      page: server.page,
      likes: _like?.count ?? server.likes,
      favorites: _favorite?.count ?? server.favorites,
      comments: server.comments,
      liked: _like?.value ?? server.liked,
      favorited: _favorite?.value ?? server.favorited,
      author: _follow == null ? author : author?.withFollow(_follow!.value),
    );
  }
}
