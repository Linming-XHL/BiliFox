import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dlna_dart/xmlParser.dart';

const nvaService = 'urn:app-bilibili-com:service:NirvanaControl:3';
const _searchTargets = [
  nvaService,
  'urn:schemas-upnp-org:service:NirvanaControl:3',
  'urn:app-bilibili-com:service:NirvanaControl:1',
];

class NvaDevice {
  const NvaDevice(
    this.address,
    this.port,
    this.name, {
    this.nirvanaUrl,
    this.nirvanaType,
    this.transportUrl,
    this.transportType,
  });
  final InternetAddress address;
  final int port;
  final String name;
  final Uri? nirvanaUrl, transportUrl;
  final String? nirvanaType, transportType;
  String get key => 'nva:${address.address}:$port';
}

bool _localAddress(InternetAddress sender) {
  final bytes = sender.rawAddress;
  if (bytes.length != 4) return false;
  return bytes[0] == 10 ||
      (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
      (bytes[0] == 192 && bytes[1] == 168) ||
      (bytes[0] == 169 && bytes[1] == 254);
}

/// Neither an advertisement nor the device XML can redirect to another host.
Uri? nvaDescriptionLocation(String packet, InternetAddress sender) {
  if (!_localAddress(sender) ||
      !RegExp(r'^HTTP/1\.[01] 200(?: |\r|\n|$)').hasMatch(packet)) {
    return null;
  }
  final location = RegExp(
    r'^Location:[ \t]*([^\r\n]+)',
    multiLine: true,
    caseSensitive: false,
  ).firstMatch(packet)?.group(1);
  final uri = Uri.tryParse(location?.trim() ?? '');
  if (uri == null ||
      uri.scheme != 'http' ||
      uri.host != sender.address ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.port <= 0 ||
      uri.port > 65535) {
    return null;
  }
  return uri;
}

NvaDevice? nvaDeviceFromDescription(
  String xml,
  Uri location,
  InternetAddress sender,
) {
  try {
    final info = DeviceInfoParser(xml).parse(location);
    final servicePattern = RegExp(
      r'^urn:(?:app-bilibili-com|schemas-upnp-org):service:NirvanaControl:[13]$',
    );
    Uri? controlFor(Map service) {
      final path = service['controlURL']?.toString() ?? '';
      if (path.isEmpty) return null;
      final control = location.resolve(
        path.startsWith('_urn:') ? './$path' : path,
      );
      if (control.scheme != 'http' ||
          control.host != sender.address ||
          control.userInfo.isNotEmpty ||
          control.hasFragment ||
          control.port <= 0 ||
          control.port > 65535)
        return null;
      return control;
    }

    Uri? transport;
    String? transportType;
    for (final service in info.serviceList) {
      final type = service['serviceType']?.toString() ?? '';
      if (RegExp(r'^urn:schemas-upnp-org:service:AVTransport:[12]$')
          .hasMatch(type)) {
        transport = controlFor(service);
        if (transport != null) {
          transportType = type;
          break;
        }
      }
    }
    for (final service in info.serviceList) {
      final type = service['serviceType']?.toString() ?? '';
      if (!servicePattern.hasMatch(type)) continue;
      final control = controlFor(service);
      if (control == null) continue;
      final name = info.friendlyName.trim();
      if (name.isEmpty) return null;
      return NvaDevice(
        sender,
        control.port,
        name,
        nirvanaUrl: control,
        nirvanaType: type,
        transportUrl: transport,
        transportType: transportType,
      );
    }
  } catch (_) {
    // Ignore malformed or non-renderer UPnP descriptions.
  }
  return null;
}

class NvaDiscovery {
  RawDatagramSocket? _socket;
  HttpClient? _http;
  Timer? _repeat;
  Timer? _deadline;
  StreamController<NvaDevice>? _scan;

  Stream<NvaDevice> start() {
    stop();
    final controller = StreamController<NvaDevice>();
    _scan = controller;
    unawaited(_run(controller));
    return controller.stream;
  }

  Future<void> _run(StreamController<NvaDevice> controller) async {
    bool isCurrent() => identical(_scan, controller);
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      if (!isCurrent()) {
        socket.close();
        return;
      }
      _socket = socket;
      final http = HttpClient()
        ..connectionTimeout = const Duration(seconds: 3)
        ..findProxy = (_) => 'DIRECT';
      _http = http;
      var pending = 0;
      final seen = <Uri>{};
      final published = <String>{};
      socket.listen(
        (event) {
          if (event != RawSocketEvent.read || !isCurrent()) return;
          for (
            var packet = socket.receive();
            packet != null;
            packet = socket.receive()
          ) {
            if (pending >= 8 || seen.length >= 64) continue;
            final sender = packet.address;
            final uri = nvaDescriptionLocation(
              latin1.decode(packet.data),
              sender,
            );
            if (uri == null || !seen.add(uri)) continue;
            pending++;
            unawaited(() async {
              try {
                final found = await _describe(
                  http,
                  uri,
                  sender,
                ).timeout(const Duration(seconds: 4));
                if (isCurrent() && found != null && published.add(found.key)) {
                  controller.add(found);
                }
              } catch (_) {
                seen.remove(uri);
              } finally {
                pending--;
              }
            }());
          }
        },
        onError: (Object _) {
          if (isCurrent()) stop();
        },
      );

      void search() {
        if (!isCurrent()) return;
        for (final target in _searchTargets) {
          try {
            socket.send(
              ascii.encode(
                'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
                'MAN: "ssdp:discover"\r\nMX: 2\r\nST: $target\r\n\r\n',
              ),
              InternetAddress('239.255.255.250'),
              1900,
            );
          } on SocketException {
            // The Wi-Fi interface can disappear during discovery.
          }
        }
      }

      search();
      _repeat = Timer.periodic(const Duration(seconds: 3), (_) => search());
      _deadline = Timer(const Duration(seconds: 18), stop);
    } catch (_) {
      if (isCurrent()) stop();
    }
  }

  Future<NvaDevice?> _describe(
    HttpClient client,
    Uri location,
    InternetAddress sender,
  ) async {
    final request = await client.getUrl(location);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok ||
        response.contentLength > 65536) {
      // Cancel rather than download an unbounded error or redirect body.
      await response.listen(null).cancel();
      return null;
    }
    final buffer = BytesBuilder(copy: false);
    await for (final data in response.timeout(const Duration(seconds: 3))) {
      if (buffer.length + data.length > 65536) return null;
      buffer.add(data);
    }
    return nvaDeviceFromDescription(
      utf8.decode(buffer.takeBytes()),
      location,
      sender,
    );
  }

  void stop() {
    final scan = _scan;
    _scan = null;
    _repeat?.cancel();
    _deadline?.cancel();
    _socket?.close();
    _socket = null;
    _http?.close(force: true);
    _http = null;
    if (scan != null) unawaited(scan.close());
  }
}
