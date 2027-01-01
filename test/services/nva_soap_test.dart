import 'dart:convert';
import 'dart:io';

import 'package:bilifox/services/cast/nva_discovery.dart';
import 'package:bilifox/services/cast/nva_play.dart';
import 'package:bilifox/services/cast/nva_soap.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Map<String, Object> payload() => nvaPlayPayload(
  aid: 117410329855933,
  cid: 42594076299,
  episodeId: 0,
  seasonId: 0,
  quality: 80,
  seekSeconds: 40,
  title: '测试 & <视频>',
  sessionId: 'synthetic',
  businessSessionId: 'synthetic',
);

Map<String, dynamic> decode(String value) {
  final key = enc.Key.fromUtf8('1pzhA828t4i.6Oq@');
  final bytes = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc)).decryptBytes(
    enc.Encrypted(base64Url.decode(base64Url.normalize(value))),
    iv: enc.IV(key.bytes),
  );
  return jsonDecode(utf8.decode(ZLibDecoder(raw: true).convert(bytes)))
      as Map<String, dynamic>;
}

void main() {
  test(
    'DIDL contains encrypted synthetic identity, not a media URL or credential',
    () {
      final xml = XmlDocument.parse(projectionDidl(payload()));
      expect(
        xml.descendants
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'title')
            .innerText,
        '测试 & <视频>',
      );
      final metadata = xml.descendants
          .whereType<XmlElement>()
          .firstWhere((e) => e.name.local == 'longDescription')
          .innerText;
      final info = decode(metadata);
      expect(info['aid'], 117410329855933);
      expect(info['cid'], 42594076299);
      expect(info['sk'], '40');
      expect(info['qn'], 80);
      expect(info['key'], '');
      expect(
        projectionUri,
        'bilibili://projection?proj_source=bilibili&_nva_ext_=',
      );
    },
  );

  test('SOAP requires positive modern capability; playback confirms matching identity only', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const nirvana = 'urn:app-bilibili-com:service:NirvanaControl:3';
    const transport = 'urn:schemas-upnp-org:service:AVTransport:1';
    final base = 'http://127.0.0.1:${server.port}';
    final device = NvaDevice(
      InternetAddress.loopbackIPv4,
      server.port,
      'Fixture',
      nirvanaUrl: Uri.parse('$base/nirvana'),
      nirvanaType: nirvana,
      transportUrl: Uri.parse('$base/transport'),
      transportType: transport,
    );
    var accepted = false;
    var polls = 0;
    final actions = <String>[];
    server.listen((request) async {
      final action = request.headers
          .value('soapaction')!
          .split('#')
          .last
          .replaceAll('"', '');
      final body = XmlDocument.parse(await utf8.decoder.bind(request).join());
      actions.add(action);
      final service = request.uri.path == '/nirvana' ? nirvana : transport;
      var content = '';
      if (action == 'GetPlayInfo') {
        if (accepted) polls++;
        // A previous video playing must not confirm new playback.
        content =
            '<Content>${jsonEncode({'playState': 4, 'aid': accepted && polls >= 2 ? '117410329855933' : '1', 'cid': accepted && polls >= 2 ? '42594076299' : '2', 'position': 40, 'duration': 125000, 'danmakuStatus': 1})}</Content>';
      } else if (action == 'SetAVTransportURI') {
        final didl = XmlDocument.parse(
          body.descendants
              .whereType<XmlElement>()
              .firstWhere((e) => e.name.local == 'CurrentURIMetaData')
              .innerText,
        );
        expect(
          decode(
            didl.descendants
                .whereType<XmlElement>()
                .firstWhere((e) => e.name.local == 'longDescription')
                .innerText,
          )['cid'],
          42594076299,
        );
        accepted = true;
      }
      request.response.write(
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:${action}Response xmlns:u="$service">$content</u:${action}Response></s:Body></s:Envelope>',
      );
      await request.response.close();
    });
    final session = await NvaSoapSession.probe(device);
    expect(session, isNotNull);
    addTearDown(session!.close);
    final started = session.events.firstWhere((e) => e.method == 'OnPlayState');
    await session.command('Play', payload());
    expect(
      (await started.timeout(const Duration(seconds: 5))).data?['playState'],
      4,
    );
    expect(polls, greaterThanOrEqualTo(2));
    await session.command('Seek', {'seekTs': 50});
    await session.command('SwitchDanmaku', {'open': false});
    await session.retire(stopPlayback: true);
    expect(
      actions,
      containsAllInOrder([
        'GetPlayInfo',
        'SetAVTransportURI',
        'Play',
        'Seek',
        'SetDanmakuSwitch',
        'Stop',
      ]),
    );
  });
}
