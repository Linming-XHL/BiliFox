/// Builds the Play payload without downloading media or contacting a server.
Map<String, Object> nvaPlayPayload({
  required int aid,
  required int cid,
  required int episodeId,
  required int seasonId,
  required int quality,
  required int seekSeconds,
  required String title,
  required String sessionId,
  required String businessSessionId,
  String? authorizedAccessKey,
}) {
  final key = authorizedAccessKey ?? '';
  final episode = episodeId.toString();
  final season = seasonId.toString();
  return {
    'aid': aid.toString(),
    'cid': cid.toString(),
    'oid': (episodeId > 0 ? episodeId : aid).toString(),
    'epId': episode,
    'seasonId': season,
    'contentType': '0',
    'type': 0,
    'isOpen': 'true',
    'autoNext': 'false',
    'desc': 1,
    'roomId': '0',
    'title': title,
    'userDesireQn': quality,
    'userDesireSpeed': '1',
    'seekTs': seekSeconds < 0 ? 0 : seekSeconds,
    'danmakuSwitchSave': true,
    'accessKey': key,
    'accessCode': '',
    'startKey': '',
    'proj_type': '1',
    'biz_id': 0,
    'sessionId': sessionId,
    'biz_session_id': businessSessionId,
    // The older Android wire layout uses these names; its content marker
    // is a numeric 1, unlike the newer string-valued contentType.
    'epid': episode,
    'season_id': season,
    'content_type': 1,
    'desire_qn': quality,
    'access_key': key,
  };
}
