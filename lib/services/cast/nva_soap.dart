// Protocol facts independently implemented from DanmuTV d28b8ae's receiver
// and synthetic interoperability fixture. No vendor client code is included.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:xml/xml.dart';

import 'nva_connection.dart';
import 'nva_discovery.dart';
import 'nva_play.dart';

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
int? _int(Object? value) => int.tryParse(value?.toString() ?? '');
String _time(int seconds) => [
  seconds ~/ 3600,
  seconds ~/ 60 % 60,
  seconds % 60,
].map((v) => v.toString().padLeft(2, '0')).join(':');

/// Wire-format obfuscation, not authentication or secure transport. The user
/// must explicitly authorize any account key before this function receives it.
String projectionMetadata(Map<String, dynamic> play) {
  final fields = <String, dynamic>{
    'aid': _int(play['aid']) ?? 0,
    'cid': _int(play['cid']) ?? 0,
    'eid': _int(play['epId']) ?? 0,
    'sid': _int(play['seasonId']) ?? 0,
    // The TV dispatches its media resolver by ct, defaulting to URL mode
    // when omitted. A bilibili://projection URI has no direct media URL.
    'ct': _int(play['contentType']) ?? 0,
    'io': play['isOpen'] == true,
    'an': play['autoNext'] == true,
    'sed': play['sessionId'] ?? '',
    'mv': nvaSecondsProtocolVersion,
    'sk': (play['seekTs'] ?? 0).toString(),
    'qn': play['userDesireQn'],
    'userDesireQn': play['userDesireQn'],
    'userDesireSpeed': 1.0,
    'danmakuSwitchSave': true,
    'key': play['accessKey'] ?? '',
    'bid': 0,
    'tp': 0,
    'oid': _int(play['aid']) ?? 0,
    'desc': 1,
    'proj_type': 1,
    'biz_session_id': play['biz_session_id'] ?? '',
    'ignore_direct': false,
  };
  final data = ZLibEncoder(raw: true).convert(utf8.encode(jsonEncode(fields)));
  // Public interoperability constant specified in the receiver implementation.
  final key = enc.Key.fromUtf8('1pzhA828t4i.6Oq@');
  final encrypted = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc))
      .encryptBytes(data, iv: enc.IV(key.bytes));
  return base64UrlEncode(encrypted.bytes).replaceAll('=', '');
}

const projectionUri = 'bilibili://projection?proj_source=bilibili&_nva_ext_=';

/// TV also accepts the version-2 identity envelope in the URI if it cannot
/// parse DIDL metadata. Never put a playback token in the URI (it can be
/// echoed by UPnP GetMediaInfo); only offer this fallback for guest casts.
String projectionUriFor(Map<String, dynamic> play) {
  if ((play['accessKey']?.toString() ?? '').isNotEmpty) return projectionUri;
  final identity = <String, dynamic>{
    for (final field in [
      'aid',
      'cid',
      'epId',
      'seasonId',
      'contentType',
      'mobileVersion',
      'sessionId',
      'userDesireQn',
      'userDesireSpeed',
      'autoNext',
      'isOpen',
      'seekTs',
      'danmakuSwitchSave',
      'proj_type',
    ])
      if (play[field] != null) field: play[field],
  };
  return Uri(
    scheme: 'bilibili',
    host: 'projection',
    queryParameters: {
      'proj_source': 'bilibili',
      'nva_ext': jsonEncode({'ver': 2, 'content': identity}),
    },
  ).toString();
}

String projectionDidl(Map<String, dynamic> play) =>
    '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
    '<item id="0" parentID="-1" restricted="1"><dc:title>${_escape(play['title']?.toString() ?? '')}</dc:title>'
    '<upnp:longDescription>${projectionMetadata(play)}</upnp:longDescription>'
    '<res protocolInfo="http-get:*:video/x-flv:DLNA.ORG_OP=01;DLNA.ORG_CI=0">${_escape(projectionUriFor(play))}</res>'
    '<upnp:class>object.item.videoItem</upnp:class></item></DIDL-Lite>';

/// Prefer the modern SOAP path only when the receiver positively answers a
/// read-only NirvanaControl probe; otherwise leave the existing NVA path intact.
class NvaSoapSession implements NvaSession {
  NvaSoapSession._(this.device);
  final NvaDevice device;
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..findProxy = (_) => 'DIRECT';
  final _events = StreamController<NvaFrame>.broadcast();
  bool _closed = false, _polling = false, _started = false;
  int _failures = 0, _aid = 0, _cid = 0, _episode = 0;
  Timer? _timer;
  @override
  Stream<NvaFrame> get events => _events.stream;

  static Future<NvaSoapSession?> probe(NvaDevice device) async {
    if (device.transportUrl == null ||
        device.transportType == null ||
        device.nirvanaUrl == null ||
        device.nirvanaType == null) {
      return null;
    }
    final session = NvaSoapSession._(device);
    try {
      await session._getInfo();
      return session;
    } catch (_) {
      // The official TV exposes GetPlayInfo even while idle, but returns
      // an empty Content until its player controller is installed. A valid
      // GetAppInfo response establishes SOAP support without starting playback.
      try {
        final result = await session._call(true, 'GetAppInfo', {});
        if (result.childElements.any(
          (e) => e.name.local == 'PackageName' && e.innerText.trim().isNotEmpty,
        )) {
          return session;
        }
      } catch (_) {
        // Not a modern SOAP receiver; the caller can use binary NVA instead.
      }
      session.close();
      return null;
    }
  }

  Future<XmlElement> _call(
    bool nirvana,
    String action,
    Map<String, String> args,
  ) async {
    if (_closed) throw StateError('Cast closed');
    final url = (nirvana ? device.nirvanaUrl : device.transportUrl)!;
    final service = (nirvana ? device.nirvanaType : device.transportType)!;
    final allowedService = nirvana
        ? RegExp(
            r'^urn:(?:app-bilibili-com|schemas-upnp-org):service:NirvanaControl:[13]$',
          )
        : RegExp(r'^urn:schemas-upnp-org:service:AVTransport:[12]$');
    if (!allowedService.hasMatch(service)) throw StateError('Invalid service');
    if (url.scheme != 'http' ||
        url.host != device.address.address ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      throw StateError('Invalid cast endpoint');
    }
    final body =
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
        '<u:$action xmlns:u="$service">${args.entries.map((e) => '<${e.key}>${_escape(e.value)}</${e.key}>').join()}</u:$action></s:Body></s:Envelope>';
    final request = await _http
        .postUrl(url)
        .timeout(const Duration(seconds: 4));
    request.followRedirects = false;
    request.headers.contentType = ContentType('text', 'xml', charset: 'utf-8');
    request.headers.set('SOAPACTION', '"$service#$action"');
    request.add(utf8.encode(body));
    final response = await request.close().timeout(const Duration(seconds: 4));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 4))) {
      if (bytes.length + chunk.length > 256 * 1024) {
        throw const FormatException('SOAP response exceeds limit');
      }
      bytes.add(chunk);
    }
    if (response.statusCode != 200) throw StateError('SOAP action rejected');
    final xml = XmlDocument.parse(utf8.decode(bytes.takeBytes()));
    return xml.descendants.whereType<XmlElement>().firstWhere(
      (e) =>
          e.name.local == '${action}Response' && e.name.namespaceUri == service,
    );
  }

  Future<Map<String, dynamic>> _getInfo() async {
    final element = await _call(true, 'GetPlayInfo', {'Params': '{}'});
    final value = jsonDecode(
      element.childElements
          .firstWhere((e) => e.name.local == 'Content')
          .innerText,
    );
    if (value is! Map<String, dynamic> ||
        _int(value['playState'] ?? value['playerStatus']) == null) {
      throw const FormatException('Invalid receiver status');
    }
    return value;
  }

  void _event(String method, Map<String, dynamic> data) {
    if (!_closed) {
      _events.add(
        NvaFrame(NvaFrameType.command, 0, method: method, data: data),
      );
    }
  }

  Future<void> _poll() async {
    if (_closed || _polling) return;
    _polling = true;
    try {
      final info = await _getInfo();
      _failures = 0;
      final state = _int(info['playState'] ?? info['playerStatus']);
      final item = info['playItem'] is Map ? info['playItem'] as Map : info;
      final matches = _episode > 0
          ? _int(item['epId'] ?? info['epId']) == _episode
          : _int(item['aid'] ?? info['aid']) == _aid &&
                _int(item['cid'] ?? info['cid']) == _cid;
      if (!matches && !_started) return;
      if (!matches && _started && state != 6 && state != 7) {
        close();
        return;
      }
      if (state == 4 || state == 5) _started = true;
      if (_started && state != null) {
        _event('OnPlayState', {'playState': state});
      }
      if (!matches) return;
      _event('OnProgress', {
        // The official TV SOAP PlayInfo uses milliseconds for both
        // fields. Older third-party simulators with playState use seconds.
        'position': info['playState'] == null
            ? (_int(info['position']) ?? 0) ~/ 1000
            : _int(info['position']),
        'duration': (_int(info['duration']) ?? 0) ~/ 1000,
      });
      final quality = info['qn'] ?? info['qnDesc'];
      if (quality is Map<String, dynamic>) {
        _event('OnQnSwitch', quality);
      } else if (info['curQn'] != null || info['supportQnList'] != null) {
        _event('OnQnSwitch', info);
      }
      final danmaku = info['danmakuStatus'];
      if (danmaku == 0 || danmaku == 1) {
        _event('OnDanmakuSwitch', {'open': danmaku == 1});
      }
    } catch (_) {
      // The real TV may return empty GetPlayInfo while launching the
      // player. Do not cut the UI's full startup deadline down to three polls.
      if (_started && ++_failures >= 3) close();
    } finally {
      _polling = false;
    }
  }

  @override
  Future<void> command(String method, [Map<String, dynamic>? data]) async {
    switch (method) {
      case 'Play':
        if (data == null) throw ArgumentError('Missing projection identity');
        _aid = _int(data['aid']) ?? 0;
        _cid = _int(data['cid']) ?? 0;
        _episode = _int(data['epId']) ?? 0;
        await _call(false, 'SetAVTransportURI', {
          'InstanceID': '0',
          'CurrentURI': projectionUriFor(data),
          'CurrentURIMetaData': projectionDidl(data),
        });
        _timer = Timer.periodic(
          const Duration(seconds: 1),
          (_) => unawaited(_poll()),
        );
        // SetAVTransportURI may auto-start. Allow receivers that require an explicit Play.
        try {
          await _call(false, 'Play', {'InstanceID': '0', 'Speed': '1'});
        } catch (_) {
          /* Receiver status, not HTTP ACK, determines success. */
        }
        unawaited(_poll());
      case 'Pause':
      case 'Resume':
      case 'Stop':
        await _call(false, method == 'Resume' ? 'Play' : method, {
          'InstanceID': '0',
          if (method == 'Resume') 'Speed': '1',
        });
      case 'Seek':
        await _call(false, 'Seek', {
          'InstanceID': '0',
          'Unit': 'REL_TIME',
          'Target': _time(_int(data?['seekTs']) ?? 0),
        });
      case 'SwitchDanmaku':
        await _call(true, 'SetDanmakuSwitch', {
          'DesiredSwitch': data?['open'] == true ? '1' : '0',
        });
      case 'SwitchQn':
        await _call(true, 'SwitchQuality', {
          'Qn': data?['qn'].toString() ?? '',
        });
      default:
        throw UnsupportedError('Unsupported SOAP action');
    }
  }

  @override
  Future<void> retire({required bool stopPlayback}) async {
    try {
      if (stopPlayback) await command('Stop');
    } catch (_) {
    } finally {
      close();
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    _http.close(force: true);
    unawaited(_events.close());
  }
}
