/// Receiver compatibility epoch: TV builds interpret seekTs as seconds from
/// this protocol revision onward. This is not an account or device identity.
const nvaSecondsProtocolVersion = 6240000;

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
  final contentType = episodeId > 0 ? 1 : 0;
  return {
    'aid': aid,
    'cid': cid,
    'oid': aid,
    'epId': episodeId,
    'seasonId': seasonId,
    'contentType': contentType,
    'mobileVersion': nvaSecondsProtocolVersion,
    'type': 0,
    'isOpen': true,
    'autoNext': false,
    'desc': 1,
    'roomId': 0,
    'title': title,
    'userDesireQn': quality,
    'userDesireSpeed': 1.0,
    'seekTs': seekSeconds < 0 ? 0 : seekSeconds,
    'danmakuSwitchSave': true,
    'accessKey': key,
    'accessCode': '',
    'startKey': '',
    'proj_type': 1,
    'biz_id': 0,
    'sessionId': sessionId,
    'biz_session_id': businessSessionId,
    // Preserve the separate legacy layout for older binary receivers.
    // The current receiver uses the typed contentType above.
    'epid': episodeId.toString(),
    'season_id': seasonId.toString(),
    'content_type': 1,
    'desire_qn': quality,
    'access_key': key,
  };
}
