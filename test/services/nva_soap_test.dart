import 'dart:convert';
import 'dart:io';

import 'package:bilifox/services/cast/nva_discovery.dart';
import 'package:bilifox/services/cast/nva_play.dart';
import 'package:bilifox/services/cast/nva_soap.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Map<String, Object> payload({int episodeId = 0, String? authorizedAccessKey}) =>
    nvaPlayPayload(
      aid: 117410329855933,
      cid: 42594076299,
      episodeId: episodeId,
      seasonId: episodeId > 0 ? 321 : 0,
      quality: 80,
      seekSeconds: 40,
      title: '测试 & <视频>',
      sessionId: 'synthetic',
      businessSessionId: 'synthetic',
      authorizedAccessKey: authorizedAccessKey,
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
      // Official TV 1.9.0.2 media dispatch: ct omitted defaults to -1
      // (URL mode), while ct=0 resolves UGC by aid/cid.
      expect(info['ct'], 0);
      expect(info['mv'], greaterThanOrEqualTo(6240000));
      expect(info['sed'], 'synthetic');
      expect(info['io'], true);
      expect(info['an'], false);
      expect(info['proj_type'], 1);
      expect(
        projectionUri,
        'bilibili://projection?proj_source=bilibili&_nva_ext_=',
      );
    },
  );

  test(
    'TV dispatches episodes as PGC and guest URI fallback has the same type',
    () {
      final episode = payload(episodeId: 987);
      final metadata = decode(projectionMetadata(episode));
      expect(metadata['ct'], 1);
      expect(metadata['eid'], 987);
      expect(metadata['sid'], 321);
      final fallback = jsonDecode(
        Uri.parse(projectionUriFor(episode)).queryParameters['nva_ext']!,
      ) as Map;
      expect(fallback['ver'], 2);
      expect(fallback['content']['contentType'], 1);
      expect(fallback['content']['epId'], 987);
      expect((fallback['content'] as Map).containsKey('accessKey'), false);
      final authorized = payload(authorizedAccessKey: 'synthetic-only');
      expect(projectionUriFor(authorized), projectionUri);
      expect(projectionDidl(authorized), isNot(contains('synthetic-only')));
      expect(decode(projectionMetadata(authorized))['key'], 'synthetic-only');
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
        content = !accepted || polls <= 3
            ? '<Content></Content>'
            : '<Content>${jsonEncode({
                'playerStatus': 4,
                'aid': accepted && polls >= 5 ? '117410329855933' : '1',
                'cid': accepted && polls >= 5 ? '42594076299' : '2',
                'position': 40000,
                'duration': 125000,
                'danmakuStatus': 1,
                'qn': {
                  'curQn': 80,
                  'userDesireQn': 80,
                  'supportQnList': [
                    {'quality': 80, 'displayDesc': '1080P'},
                  ],
                },
              })}</Content>';
      } else if (action == 'GetAppInfo') {
        content = '<PackageName>com.example.fixture</PackageName>';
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
        final metadata = decode(
          didl.descendants
              .whereType<XmlElement>()
              .firstWhere((e) => e.name.local == 'longDescription')
              .innerText,
        );
        expect(metadata['ct'], 0);
        final uri = body.descendants
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'CurrentURI')
            .innerText;
        final identity =
            (jsonDecode(Uri.parse(uri).queryParameters['nva_ext']!)
                    as Map)['content']
                as Map;
        expect(identity['contentType'], 0);
        expect(identity['cid'], 42594076299);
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
    final progress = session.events.firstWhere((e) => e.method == 'OnProgress');
    final quality = session.events.firstWhere((e) => e.method == 'OnQnSwitch');
    await session.command('Play', payload());
    expect(
      (await started.timeout(const Duration(seconds: 9))).data?['playState'],
      4,
    );
    expect(polls, greaterThanOrEqualTo(5));
    expect((await progress).data, {'position': 40, 'duration': 125});
    expect((await quality).data?['curQn'], 80);
    await session.command('Seek', {'seekTs': 50});
    await session.command('SwitchDanmaku', {'open': false});
    await session.retire(stopPlayback: true);
    expect(
      actions,
      containsAllInOrder([
        'GetPlayInfo',
        'GetAppInfo',
        'SetAVTransportURI',
        'Play',
        'Seek',
        'SetDanmakuSwitch',
        'Stop',
      ]),
    );
  });
}
