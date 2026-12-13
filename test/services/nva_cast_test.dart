import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bilifox/services/cast/nva_connection.dart';
import 'package:bilifox/services/cast/nva_discovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('NVA command uses the expected wire bytes', () {
    const frame = NvaFrame(NvaFrameType.command, 0x01020304, method: 'Seek');
    expect(frame.encode(), [
      0xe0,
      2,
      1,
      2,
      3,
      4,
      1,
      7,
      67,
      111,
      109,
      109,
      97,
      110,
      100,
      4,
      83,
      101,
      101,
      107,
    ]);
  });

  test('fragmented and coalesced frames keep order and decode Chinese', () {
    final reader = NvaFrameReader();
    final quality = const NvaFrame(
      NvaFrameType.command,
      20,
      method: 'OnQnSwitch',
      data: {'curQn': 120, 'description': '超高清'},
    ).encode();
    final ping = const NvaFrame(NvaFrameType.keepAlive, 21).encode();
    expect(reader.add(Uint8List.sublistView(quality, 0, 5)), isEmpty);
    final out = reader.add(Uint8List.fromList([...quality.skip(5), ...ping]));
    expect(out.map((frame) => frame.id), [20, 21]);
    expect(out.first.data?['description'], '超高清');
    expect(out.last.type, NvaFrameType.keepAlive);
  });

  test('rejects a purported payload exceeding the hard limit', () {
    expect(
      () => NvaFrameReader().add(
        Uint8List.fromList([0xc0, 1, 0, 0, 0, 1, 0x7f, 0, 0, 0]),
      ),
      throwsFormatException,
    );
  });

  test('discovery rejects redirects and a location from another host', () {
    final sender = InternetAddress('192.168.1.8');
    Uri? parse(String status, String url) => nvaDescriptionLocation(
      'HTTP/1.1 $status\r\nLOCATION: $url\r\n',
      sender,
    );
    expect(
      parse('200 OK', 'http://192.168.1.8:9958/description.xml')?.port,
      9958,
    );
    expect(
      parse('302 Found', 'http://192.168.1.8:9958/description.xml'),
      isNull,
    );
    expect(parse('200 OK', 'http://192.168.1.9:9958/description.xml'), isNull);
    expect(
      parse('200 OK', 'http://user@192.168.1.8:9958/description.xml'),
      isNull,
    );
  });

  test('only NirvanaControl service yields a compatible device', () {
    final sender = InternetAddress('192.168.1.8');
    final uri = Uri.parse('http://192.168.1.8:9958/bilibili/description.xml');
    String xml(String name, String target) =>
        '''
<root><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
<friendlyName>客厅电视</friendlyName><serviceList><service>
<serviceType>$name</serviceType><controlURL>$target</controlURL>
</service></serviceList></device></root>''';
    expect(
      nvaDeviceFromDescription(xml(nvaService, '/control'), uri, sender)?.name,
      '客厅电视',
    );
    expect(
      nvaDeviceFromDescription(
        xml(nvaService, 'http://192.168.1.9/control'),
        uri,
        sender,
      ),
      isNull,
    );
    expect(
      nvaDeviceFromDescription(
        xml('urn:schemas-upnp-org:service:AVTransport:1', '/control'),
        uri,
        sender,
      ),
      isNull,
    );
  });

  test(
    'TCP simulator acknowledges playback commands and emits receiver state',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final frames = <NvaFrame>[];
      final receiverSawAck = Completer<void>();
      server.listen((peer) {
        addTearDown(peer.destroy);
        final reader = NvaFrameReader();
        var head = '';
        var started = false;
        peer.listen((input) {
          if (!started) {
            head += ascii.decode(input);
            if (!head.contains('\r\n\r\n')) return;
            expect(head, startsWith('SETUP /projection NVA/1.0\r\n'));
            started = true;
            peer
              ..add(ascii.encode('NVA/1.0'))
              ..add(ascii.encode(' 200 OK\r\nContent-Length: 0\r\n\r\n'));
            return;
          }
          for (final frame in reader.add(input)) {
            switch (frame.type) {
              case NvaFrameType.command:
                frames.add(frame);
                final reply = NvaFrame(NvaFrameType.reply, frame.id);
                final change = NvaFrame(
                  NvaFrameType.command,
                  900 + frame.id,
                  method: 'OnQnSwitch',
                  data: {'curQn': 120},
                );
                peer.add(
                  Uint8List.fromList([
                    ...reply.encode(),
                    if (frame.method == 'SwitchQn') ...change.encode(),
                  ]),
                );
              case NvaFrameType.reply:
                if (frame.id == 902) receiverSawAck.complete();
              case NvaFrameType.keepAlive:
                break;
            }
          }
        });
      });
      final conn = await NvaConnection.connect(
        InternetAddress.loopbackIPv4,
        server.port,
      );
      addTearDown(conn.close);
      final changed = conn.events.firstWhere(
        (event) => event.method == 'OnQnSwitch',
      );
      await conn.command('Play', {'aid': '1', 'cid': '2', 'accessKey': ''});
      await conn.command('SwitchQn', {'qn': 120});
      expect((await changed).data?['curQn'], 120);
      await receiverSawAck.future.timeout(const Duration(seconds: 2));
      await conn.command('SwitchDanmaku', {'open': false});
      await conn.command('Pause');
      await conn.command('Seek', {'seekTs': 60});
      await conn.command('Resume');
      await conn.command('Stop');
      expect(frames.map((frame) => frame.method), [
        'Play',
        'SwitchQn',
        'SwitchDanmaku',
        'Pause',
        'Seek',
        'Resume',
        'Stop',
      ]);
      expect(frames.first.data?['accessKey'], isEmpty);
      expect(frames[2].data?['open'], isFalse);
    },
  );
}
