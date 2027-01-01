// NVA/1.0 wire layout reference: autulin/kodi-bilibili-cast (MIT).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _maxPayload = 256 * 1024;
const _commandTag = [1, 7, 67, 111, 109, 109, 97, 110, 100];

enum NvaFrameType { command, reply, keepAlive }

class NvaFrame {
  const NvaFrame(this.type, this.id, {this.method, this.data});

  final NvaFrameType type;
  final int id;
  final String? method;
  final Map<String, dynamic>? data;

  Uint8List encode() {
    final params = data == null ? null : utf8.encode(jsonEncode(data));
    if (params != null && params.length > _maxPayload) {
      throw const FormatException('NVA payload too large');
    }
    final name = method == null ? null : ascii.encode(method!);
    if (type == NvaFrameType.command &&
        (name == null || name.isEmpty || name.length > 255)) {
      throw const FormatException('Invalid NVA command');
    }
    var flags = params == null ? 0 : 1;
    if (type == NvaFrameType.command) flags |= 2;
    final header = ByteData(6)
      ..setUint8(0, switch (type) {
        NvaFrameType.command => 0xe0,
        NvaFrameType.reply => 0xc0,
        NvaFrameType.keepAlive => 0xe4,
      })
      ..setUint8(1, flags)
      ..setUint32(2, id);
    final out = BytesBuilder(copy: false)..add(header.buffer.asUint8List());
    if (type == NvaFrameType.command) {
      out
        ..add(_commandTag)
        ..addByte(name!.length)
        ..add(name);
    }
    if (params != null) {
      out
        ..add((ByteData(4)..setUint32(0, params.length)).buffer.asUint8List())
        ..add(params);
    }
    return out.takeBytes();
  }
}

/// TCP may split or coalesce frames. Never trust receiver-supplied lengths.
class NvaFrameReader {
  Uint8List _pending = Uint8List(0);

  List<NvaFrame> add(Uint8List chunk) {
    final bytes = _pending.isEmpty
        ? chunk
        : (BytesBuilder(copy: false)
                ..add(_pending)
                ..add(chunk))
              .takeBytes();
    final view = ByteData.sublistView(bytes);
    final frames = <NvaFrame>[];
    var start = 0;
    while (bytes.length - start >= 6) {
      final wireType = bytes[start];
      final flags = bytes[start + 1];
      final id = view.getUint32(start + 2);
      var offset = start + 6;
      String? method;
      final type = switch (wireType) {
        0xe0 when flags == 2 || flags == 3 => NvaFrameType.command,
        0xc0 when flags == 0 || flags == 1 => NvaFrameType.reply,
        0xe4 when flags == 0 => NvaFrameType.keepAlive,
        _ => throw const FormatException('Invalid NVA frame header'),
      };
      if (type == NvaFrameType.command) {
        if (bytes.length - offset < 10) break;
        for (var i = 0; i < _commandTag.length; i++) {
          if (bytes[offset + i] != _commandTag[i]) {
            throw const FormatException('Invalid NVA command tag');
          }
        }
        final length = bytes[offset + 9];
        offset += 10;
        if (length == 0) throw const FormatException('Empty NVA command');
        if (bytes.length - offset < length) break;
        method = ascii.decode(
          Uint8List.sublistView(bytes, offset, offset + length),
        );
        offset += length;
      }
      Map<String, dynamic>? data;
      if ((flags & 1) != 0) {
        if (bytes.length - offset < 4) break;
        final length = view.getUint32(offset);
        if (length > _maxPayload) {
          throw const FormatException('NVA payload too large');
        }
        offset += 4;
        if (bytes.length - offset < length) break;
        final value = jsonDecode(
          utf8.decode(Uint8List.sublistView(bytes, offset, offset + length)),
        );
        if (value is! Map<String, dynamic>) {
          throw const FormatException('Invalid NVA payload');
        }
        data = value;
        offset += length;
      }
      frames.add(NvaFrame(type, id, method: method, data: data));
      start = offset;
    }
    _pending = Uint8List.sublistView(bytes, start);
    return frames;
  }
}

abstract interface class NvaSession {
  Stream<NvaFrame> get events;
  Future<void> command(String method, [Map<String, dynamic>? data]);
  Future<void> retire({required bool stopPlayback});
  void close();
}

class NvaConnection implements NvaSession {
  NvaConnection._(this._socket);

  static const _ackTimeout = Duration(seconds: 5);
  final Socket _socket;
  final _reader = NvaFrameReader();
  final _setup = Completer<bool>();
  final _events = StreamController<NvaFrame>.broadcast();
  final _waiting = <int, Completer<void>>{};
  final _handshake = BytesBuilder();
  Timer? _keepAlive;
  StreamSubscription<Uint8List>? _subscription;
  int _id = 0;
  bool _closed = false;
  bool _connected = false;

  Stream<NvaFrame> get events => _events.stream;

  static Future<NvaConnection> connect(
    InternetAddress address,
    int port,
  ) async {
    final socket = await Socket.connect(address, port, timeout: _ackTimeout);
    final conn = NvaConnection._(socket);
    try {
      conn._subscription = socket.listen(
        conn._read,
        onError: (Object _) => conn.close(),
        onDone: conn.close,
        cancelOnError: true,
      );
      final random = Random.secure();
      String hex(int n) =>
          List.generate(n, (_) => random.nextInt(16).toRadixString(16)).join();
      final session = '${hex(8)}-${hex(4)}-${hex(4)}-${hex(4)}-${hex(12)}';
      socket.add(
        ascii.encode(
          'SETUP /projection NVA/1.0\r\n'
          'Host: ${address.address}:$port\r\n'
          'Session: $session\r\nUUID: Y${hex(35).toUpperCase()}\r\n'
          'NvaVersion: 1\r\nConnection: Keep-Alive\r\n'
          'User-Agent: BiliFox UPnP/1.0\r\nContent-Length: 0\r\n\r\n',
        ),
      );
      if (!await conn._setup.future.timeout(_ackTimeout)) {
        throw StateError('NVA setup failed');
      }
      conn._keepAlive = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!conn._closed) {
          try {
            conn._send(NvaFrame(NvaFrameType.keepAlive, ++conn._id));
          } catch (_) {
            conn.close();
          }
        }
      });
      return conn;
    } catch (_) {
      conn.close();
      rethrow;
    }
  }

  Future<void> command(String method, [Map<String, dynamic>? data]) async {
    if (!_connected || _closed) throw StateError('NVA connection closed');
    final id = ++_id;
    final ack = Completer<void>();
    _waiting[id] = ack;
    try {
      _send(NvaFrame(NvaFrameType.command, id, method: method, data: data));
      await ack.future.timeout(_ackTimeout);
    } finally {
      _waiting.remove(id);
    }
  }

  void _send(NvaFrame frame) {
    _socket.add(frame.encode());
  }

  void _read(Uint8List chunk) {
    try {
      if (!_connected) {
        if (_handshake.length + chunk.length > _maxPayload) {
          throw const FormatException('NVA setup too large');
        }
        _handshake.add(chunk);
        final all = _handshake.toBytes();
        var end = -1;
        for (var i = 0; i + 3 < all.length; i++) {
          if (all[i] == 13 &&
              all[i + 1] == 10 &&
              all[i + 2] == 13 &&
              all[i + 3] == 10) {
            end = i;
            break;
          }
        }
        if (end < 0) {
          if (all.length > 8192) {
            throw const FormatException('Invalid NVA setup');
          }
          return;
        }
        if (end > 8192) throw const FormatException('Invalid NVA setup');
        final head = latin1.decode(Uint8List.sublistView(all, 0, end));
        if (!RegExp(r'^NVA/1\.0 200(?: |\r\n|$)').hasMatch(head)) {
          throw const FormatException('NVA setup rejected');
        }
        final bodyLen = RegExp(
          r'^Content-Length:\s*(\d+)',
          multiLine: true,
          caseSensitive: false,
        ).firstMatch(head)?[1];
        if (bodyLen != null && int.parse(bodyLen) != 0) {
          throw const FormatException('Unsupported NVA setup body');
        }
        _handshake.clear();
        _connected = true;
        _setup.complete(true);
        chunk = Uint8List.sublistView(all, end + 4);
      }
      for (final frame in _reader.add(chunk)) {
        switch (frame.type) {
          case NvaFrameType.reply:
            final ack = _waiting.remove(frame.id);
            if (ack != null) {
              final rawCode = frame.data?['code'];
              final code = switch (rawCode) {
                num value => value,
                String value => num.tryParse(value.trim()),
                _ => null,
              };
              if (code != null && code != 0 && code != 200) {
                ack.completeError(StateError('NVA receiver rejected command'));
              } else {
                ack.complete();
              }
            }
          case NvaFrameType.command:
            _send(NvaFrame(NvaFrameType.reply, frame.id));
            _events.add(frame);
          case NvaFrameType.keepAlive:
            break;
        }
      }
    } catch (_) {
      close();
    }
  }

  /// Release a session without stopping playback when another connection
  /// controls the same receiver.
  Future<void> retire({required bool stopPlayback}) async {
    try {
      if (stopPlayback) await command('Stop');
    } catch (_) {
      // The receiver may already be disconnected.
    } finally {
      close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _keepAlive?.cancel();
    _socket.destroy();
    unawaited(_subscription?.cancel());
    if (!_setup.isCompleted) _setup.complete(false);
    for (final ack in _waiting.values) {
      ack.completeError(StateError('NVA connection closed'));
    }
    _waiting.clear();
    unawaited(_events.close());
  }
}
