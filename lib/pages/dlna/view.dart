import 'dart:async';
import 'dart:io' show Platform;

import 'package:bilifox/common/widgets/loading_widget/http_error.dart';
import 'package:bilifox/common/widgets/loading_widget/loading_widget.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/http/video.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/services/cast/nva_connection.dart';
import 'package:bilifox/services/cast/nva_discovery.dart';
import 'package:bilifox/services/cast/nva_play.dart';
import 'package:bilifox/services/cast/nva_soap.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/device_utils.dart';
import 'package:bilifox/utils/dlna_utils.dart';
import 'package:bilifox/utils/permission_handler.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class DLNAPage extends StatefulWidget {
  const DLNAPage({super.key});

  @override
  State<DLNAPage> createState() => _DLNAPageState();
}

class _DLNAPageState extends State<DLNAPage> {
  final _searcher = DLNAManager();
  final _nvaSearcher = NvaDiscovery();
  final _nvaDevices = <String, NvaDevice>{};
  NvaSession? _nva;
  NvaSession? _pendingNva;
  NvaDevice? _activeNvaDevice;
  String? get _nvaKey => _activeNvaDevice?.key;
  bool? _nvaDanmaku;
  int? _nvaQuality;
  int? _nvaRequestedQuality;
  Map<int, VideoQuality>? _nvaQualities;
  final Map<String, DLNADevice> _deviceList = {};
  late final _cast =
      Get.arguments
          as ({
            String title,
            int initialQuality,
            List<VideoQuality> qualities,
            int cid,
            int aid,
            int seasonId,
            int objectId,
            int playurlType,
            int durationMs,
            Duration position,
            Future<void> Function() pauseLocalPlayer,
          });
  static const _dlnaMax = 64;
  late int _quality = _cast.initialQuality.clamp(1, _dlnaMax);
  bool get _hasReceiver => _lastDevice != null || _nva != null;
  late int _preferredNvaQuality = _cast.initialQuality;
  ({String url, VideoMime mime})? _media;
  late final _qualities = {
    _dlnaMax: VideoQuality.high720,
    for (final quality in _cast.qualities)
      if (quality.code > 0 && quality.code <= _dlnaMax) quality.code: quality,
  };
  Timer? _positionTimer;
  bool _polling = false;
  bool _playing = false;
  late int _position = _cast.position.inSeconds;
  late int _duration = _cast.durationMs ~/ 1000;
  double? _scrubPosition;
  bool _isCasting = false;

  Timer? _timer;
  bool _isSearching = false;
  PermissionStatus? _permissionStatus;
  String? _searchError;
  DLNADevice? _lastDevice;
  String? _lastDeviceKey;

  @override
  void initState() {
    super.initState();
    _onSearch(isInit: true);
  }

  Future<void> _onSearch({bool isInit = false}) async {
    if (_isSearching || _isCasting) return;
    _isSearching = true;
    _permissionStatus = null;
    _searchError = null;
    if (!isInit && mounted) {
      _deviceList.clear();
      _nvaDevices.clear();
      setState(() {});
    }
    try {
      // BiliFox targets API 37; older systems do not require this permission.
      if (Platform.isAndroid && DeviceUtils.sdkInt >= 37) {
        final status = await Permission.accessLocalNetwork.request();
        if (!mounted) return;
        _permissionStatus = status;
        if (!status.isGranted) return;
      }
      await Future.wait([_findDlnaDevices(), _findNvaDevices()]);
    } finally {
      _timer?.cancel();
      _timer = null;
      _searcher.stop();
      if (mounted) {
        setState(() {
          _isSearching = false;
        });
      }
    }
  }

  Future<void> _findDlnaDevices() async {
    try {
      final deviceManager = await _searcher.start();
      if (!mounted) return;
      _timer = Timer(const Duration(seconds: 20), _searcher.stop);
      await for (final deviceList in deviceManager.devices.stream) {
        if (mounted) {
          setState(() => _deviceList.addAll(deviceList));
        }
      }
    } catch (_) {
      _searchError = '搜索普通 DLNA 设备失败，请检查网络后重试';
    }
  }

  Future<void> _findNvaDevices() async {
    await for (final device in _nvaSearcher.start()) {
      if (mounted) setState(() => _nvaDevices[device.key] = device);
    }
  }

  Future<void> _castNva(NvaDevice device) async {
    if (_isCasting) return;
    setState(() => _isCasting = true);
    NvaSession? pending;
    var failureMessage = '无法与哔哩必连接收端建立连接';
    var receiverEnded = false;
    var sharesDlnaReceiver = false;
    var sharesNvaReceiver = false;
    try {
      final key = Accounts.video.accessKey;
      // LAN discovery is not authentication. Never send the account token
      // without an explicit choice for this receiver and this cast.
      final bool? share;
      if (key != null && key.isNotEmpty) {
        share = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('投屏到 ${device.name}'),
            content: Text(
              '访客投屏不发送账号凭证，部分画质可能不可用。'
              '授权账号会通过未加密的局域网向 ${device.address.address} '
              '发送播放账号的访问令牌，接收端可能保存它。请只对自己的设备和信任的网络授权。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('访客投屏'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('仅本次发送'),
              ),
            ],
          ),
        );
      } else {
        share = false;
      }
      if (!mounted || share == null) return;
      final oldNva = _nva;
      final oldDlna = _lastDevice;
      sharesDlnaReceiver = _sameReceiver(oldDlna, device);
      sharesNvaReceiver = oldNva != null && _nvaKey == device.key;
      final position = await _readPosition(oldDlna);
      if (!mounted) return;
      final paused = _hasReceiver && !_playing;
      final NvaSession conn =
          await NvaSoapSession.probe(device) ??
          await NvaConnection.connect(device.address, device.port);
      pending = conn;
      if (!mounted) return;
      _pendingNva = conn;
      final started = Completer<bool>();
      final pendingEvents = <NvaFrame>[];
      conn.events.listen(
        (frame) {
          if (frame.method == 'OnPlayState') {
            switch (_nvaInt(frame.data?['playState'])) {
              case 4:
              case 5:
                if (!started.isCompleted) started.complete(true);
              case 6:
              case 7:
                receiverEnded = true;
                if (!started.isCompleted) started.complete(false);
            }
          }
          if (!mounted) return;
          if (identical(_nva, conn)) {
            _handleNvaEvent(frame);
          } else if (identical(_pendingNva, conn) &&
              pendingEvents.length < 64) {
            pendingEvents.add(frame);
          }
        },
        onDone: () {
          if (!started.isCompleted) started.complete(false);
          if (!mounted || !identical(_nva, conn)) return;
          _forgetNva();
          SmartDialog.showToast('哔哩必连已断开');
        },
      );
      const uuid = Uuid();
      final protocol = conn is NvaSoapSession ? 'SOAP' : 'NVA/1.0';
      failureMessage = '未收到接收端的播放指令确认（$protocol）';
      await conn.command(
        'Play',
        nvaPlayPayload(
          aid: _cast.aid,
          cid: _cast.cid,
          episodeId: _cast.playurlType == 2 ? _cast.objectId : 0,
          seasonId: _cast.seasonId,
          quality: _preferredNvaQuality,
          seekSeconds: position,
          title: _cast.title,
          sessionId: uuid.v4(),
          businessSessionId: uuid.v4(),
          authorizedAccessKey: share ? key : null,
        ),
      );
      failureMessage = '接收端已收到指令，但未确认开始播放（$protocol）';
      final didStart = await started.future.timeout(
        const Duration(seconds: 15),
      );
      if (!didStart || receiverEnded) {
        failureMessage = receiverEnded ? '接收端在开始播放前已停止' : '接收端在开始播放前已断开';
        if (mounted) SmartDialog.showToast(failureMessage);
        return;
      }
      if (!mounted) return;
      failureMessage = '接收端已起播，但未能恢复暂停状态';
      if (paused) await conn.command('Pause');
      if (!mounted) return;

      setState(() {
        _nva = conn;
        _activeNvaDevice = device;
        _nvaDanmaku = null;
        _nvaQuality = null;
        _nvaRequestedQuality = _preferredNvaQuality;
        _nvaQualities = null;
        _lastDevice = null;
        _lastDeviceKey = null;
        _media = null;
        _playing = !paused;
        _position = position;
      });
      if (paused) {
        pendingEvents.removeWhere((event) => event.method == 'OnPlayState');
      }
      pending = null;
      _pendingNva = null;
      for (final frame in pendingEvents) {
        if (identical(_nva, conn)) _handleNvaEvent(frame);
      }
      // A Stop from the old session can stop the new video on the same TV.
      await oldNva?.retire(stopPlayback: !sharesNvaReceiver);
      if (!_sameReceiver(oldDlna, device)) await _stopDevice(oldDlna);
      if (oldNva == null && oldDlna == null) await _pauseLocal();
    } catch (_) {
      if (mounted) SmartDialog.showToast(failureMessage);
    } finally {
      _pendingNva = null;
      if (receiverEnded || sharesDlnaReceiver || sharesNvaReceiver) {
        pending?.close();
      } else {
        await _stopNva(pending);
      }
      if (mounted) setState(() => _isCasting = false);
    }
  }

  static int? _nvaInt(Object? value) {
    if (value is num && value.isFinite) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  void _handleNvaEvent(NvaFrame event) {
    final data = event.data;
    if (data == null) return;
    switch (event.method) {
      case 'OnPlayState':
        switch (_nvaInt(data['playState'])) {
          case 4:
            setState(() => _playing = true);
          case 5:
            setState(() => _playing = false);
          case 6:
          case 7:
            _forgetNva();
        }
      case 'OnProgress':
        final duration = _nvaInt(data['duration']);
        final position = _nvaInt(data['position']);
        setState(() {
          if (duration != null && duration > 0) _duration = duration;
          if (_scrubPosition == null && position != null && position >= 0) {
            _position = position;
          }
        });
      case 'OnEpisodeSwitch':
        if (data['qnDesc'] case final Map<String, dynamic> info) {
          _onNvaQuality(info);
        }
      case 'OnQnSwitch':
        _onNvaQuality(data);
      case 'OnDanmakuSwitch':
        final value = data['open'];
        if (value is bool || value == 'true' || value == 'false') {
          setState(() => _nvaDanmaku = value == true || value == 'true');
        }
    }
  }

  void _onNvaQuality(Map<String, dynamic> info) {
    final current = _nvaInt(info['curQn']);
    final reportedRequest = _nvaInt(info['userDesireQn']);
    final choices = <int, VideoQuality>{};
    if (info['supportQnList'] case final List<dynamic> list) {
      for (final item in list.take(32)) {
        if (item is! Map) continue;
        final code = _nvaInt(item['quality']);
        if (code == null || code <= 0 || code > 65535) continue;
        final label = item['displayDesc'];
        choices[code] = label is String && label.trim().isNotEmpty
            ? VideoQuality(code, label, label)
            : VideoQuality.fromCode(code);
      }
    }
    setState(() {
      if (choices.isNotEmpty) _nvaQualities = choices;
      if (current != null && current > 0 && current <= 65535) {
        _nvaQuality = current;
        _nvaQualities ??= {};
        _nvaQualities!.putIfAbsent(
          current,
          () => VideoQuality.fromCode(current),
        );
        final requested = _nvaRequestedQuality;
        if (requested != null &&
            (reportedRequest == null || reportedRequest == requested)) {
          _nvaRequestedQuality = null;
          if (current != requested) {
            SmartDialog.showToast(
              '接收端实际播放 ${_nvaQualities![current]!.shortDesc}',
            );
          }
        }
      } else if (_nvaQuality case final previous?) {
        _nvaQualities?.putIfAbsent(
          previous,
          () => VideoQuality.fromCode(previous),
        );
      }
    });
  }

  void _forgetNva() {
    final conn = _nva;
    if (!mounted || conn == null) return;
    setState(() {
      _nva = null;
      _activeNvaDevice = null;
      _nvaQuality = null;
      _nvaRequestedQuality = null;
      _nvaQualities = null;
      _nvaDanmaku = null;
      _playing = false;
      _scrubPosition = null;
    });
    conn.close();
  }

  Future<void> _stopNva(NvaSession? conn) async {
    await conn?.retire(stopPlayback: true);
  }

  bool _sameReceiver(DLNADevice? dlna, NvaDevice? nva) {
    if (dlna == null || nva == null) return false;
    final uri = Uri.tryParse(dlna.info.URLBase);
    return uri?.host == nva.address.address &&
        (uri?.port == nva.port || uri?.port == nva.transportUrl?.port);
  }

  Future<void> _pauseLocal() async {
    try {
      await _cast.pauseLocalPlayer();
    } catch (_) {
      if (mounted) SmartDialog.showToast('已开始投屏，手机端暂停失败');
    }
  }

  Future<void> _nvaControl(String action, [Map<String, dynamic>? data]) async {
    final conn = _nva;
    if (conn == null || _isCasting) return;
    setState(() => _isCasting = true);
    try {
      await conn.command(action, data);
      if (!mounted || !identical(_nva, conn)) return;
      if (action == 'Stop') _forgetNva();
    } catch (_) {
      if (identical(_nva, conn) && action == 'SwitchQn') {
        _nvaRequestedQuality = null;
      }
      if (mounted) SmartDialog.showToast('哔哩必连接收端未确认操作');
    } finally {
      if (mounted) {
        setState(() {
          _isCasting = false;
          _scrubPosition = null;
        });
      }
    }
  }

  Future<void> _castTo(DLNADevice device, String key, int quality) async {
    if (_isCasting) return;
    setState(() => _isCasting = true);
    var changedReceiver = false;
    var failureMessage = '获取 TV 投屏地址失败，请稍后重试';
    try {
      normalizeLegacyDlnaControlUrls(device);
      final result = await VideoHttp.tvPlayUrl(
        cid: _cast.cid,
        objectId: _cast.objectId,
        playurlType: _cast.playurlType,
        qn: quality.clamp(1, _dlnaMax),
      );
      if (!mounted) return;
      final response = result.dataOrNull;
      if (response == null) {
        await result.toast();
        return;
      }
      final actual = response.quality;
      if (actual == null || actual <= 0 || actual > _dlnaMax) {
        SmartDialog.showToast('普通 DLNA 未获得可确认的 720p 或以下视频流');
        return;
      }
      final urls = dlnaTvUrls(response);
      if (urls.isEmpty) {
        SmartDialog.showToast('TV 接口未返回可投屏的单地址视频流');
        return;
      }

      final oldNva = _nva;
      final nvaWasSameReceiver = _sameReceiver(device, _activeNvaDevice);
      final previous = _lastDevice;
      final sameDevice = _lastDeviceKey == key;
      final keepPaused = _hasReceiver && !_playing;
      final position = await _readPosition(previous);
      if (!mounted) return;
      ({String url, VideoMime mime})? media;
      for (final url in urls) {
        final mime = dlnaTvMime(url, response.format);
        try {
          failureMessage = '接收设备未接受投屏地址';
          await device.setUrl(url, title: _cast.title, type: mime);
          changedReceiver = true;
          if (!mounted) {
            await _stopDevice(device);
            return;
          }
          failureMessage = '接收设备未能播放 TV 视频流';
          await _startPlayback(device);
          media = (url: url, mime: mime);
          break;
        } catch (_) {
          if (!mounted) {
            if (changedReceiver) await _stopDevice(device);
            return;
          }
        }
      }
      if (media == null) throw StateError(failureMessage);
      if (position > 0) await _restorePosition(device, position);
      if (keepPaused) await device.pause();
      if (!mounted) {
        await _stopDevice(device);
        return;
      }

      setState(() {
        _nva = null;
        _activeNvaDevice = null;
        _nvaQualities = null;
        _nvaQuality = null;
        _nvaRequestedQuality = null;
        _nvaDanmaku = null;
        _media = media;
        _lastDevice = device;
        _lastDeviceKey = key;
        _quality = actual;
        for (final code in {_quality, ...?response.acceptQuality}) {
          if (code > 0 && code <= _dlnaMax) {
            _qualities.putIfAbsent(
              code,
              () => VideoQuality.fromFormat(code, response.supportFormats),
            );
          }
        }
        _playing = !keepPaused;
        _position = position;
        if (response.timeLength case final duration? when duration > 0) {
          _duration = duration ~/ 1000;
        }
      });
      changedReceiver = false;
      _positionTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(_pollPosition()),
      );
      if (actual != quality) {
        SmartDialog.showToast('TV 接口实际返回 ${_qualities[_quality]!.shortDesc}');
      }
      if (!sameDevice) await _stopDevice(previous);
      if (nvaWasSameReceiver) {
        oldNva?.close();
      } else {
        await _stopNva(oldNva);
      }
      if (previous == null && oldNva == null) await _pauseLocal();
    } catch (_) {
      if (changedReceiver) await _recoverReceiver(device, key);
      if (mounted) SmartDialog.showToast(failureMessage);
    } finally {
      if (mounted) setState(() => _isCasting = false);
    }
  }

  Future<void> _startPlayback(DLNADevice device) async {
    try {
      await device.play();
    } catch (_) {
      // Some receivers auto-play on SetAVTransportURI and reject Play.
      final state = TransportInfoParser(await device.getTransportInfo());
      if (state.CurrentTransportState != 'PLAYING') rethrow;
      return;
    }
    // A successful SOAP response only acknowledges the command. Some
    // receivers surface CDN or decoder errors through GetTransportInfo.
    for (var attempt = 0; attempt < 3 && mounted; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      TransportInfoParser transport;
      try {
        transport = TransportInfoParser(await device.getTransportInfo());
      } catch (_) {
        return; // Some receivers do not implement GetTransportInfo.
      }
      if (transport.CurrentTransportStatus == 'ERROR_OCCURRED') {
        throw StateError('DLNA receiver reported a playback error');
      }
      switch (transport.CurrentTransportState) {
        case 'PLAYING':
        case '':
          return;
        case 'STOPPED':
        case 'NO_MEDIA_PRESENT':
          if (attempt == 2) {
            throw StateError('DLNA receiver did not start playback');
          }
      }
    }
  }

  Future<void> _recoverReceiver(DLNADevice device, String key) async {
    final previous = _media;
    if (mounted && _lastDeviceKey == key && previous != null) {
      try {
        await device.setUrl(
          previous.url,
          title: _cast.title,
          type: previous.mime,
        );
        await _startPlayback(device);
        await _restorePosition(device, _position);
        if (!_playing) await device.pause();
        if (mounted) return;
      } catch (_) {
        if (mounted) {
          setState(() {
            _media = null;
            _lastDevice = null;
            _lastDeviceKey = null;
            _playing = false;
          });
        }
      }
    }
    await _stopDevice(device);
  }

  Future<int> _readPosition(DLNADevice? device) async {
    if (device != null) {
      try {
        return PositionParser(await device.position()).RelTimeInt;
      } catch (_) {
        // Keep the last position reported by the receiver.
      }
    }
    return _position;
  }

  Future<void> _restorePosition(DLNADevice device, int position) async {
    try {
      await device.seek(PositionParser.toStr(position));
    } catch (_) {
      if (mounted) SmartDialog.showToast('当前接收设备不支持恢复播放进度');
    }
  }

  Future<void> _pollPosition() async {
    final device = _lastDevice;
    if (device == null || _polling || _isCasting || _scrubPosition != null) {
      return;
    }
    _polling = true;
    try {
      final status = PositionParser(await device.position());
      if (!mounted ||
          device != _lastDevice ||
          _isCasting ||
          _scrubPosition != null) {
        return;
      }
      setState(() {
        _position = status.RelTimeInt;
        if (status.TrackDurationInt > 0) _duration = status.TrackDurationInt;
      });
    } catch (_) {
      // Some renderers omit position reporting.
    } finally {
      _polling = false;
    }
  }

  Future<void> _control(Future<void> Function(DLNADevice) action) async {
    final device = _lastDevice;
    if (device == null || _isCasting) return;
    setState(() => _isCasting = true);
    try {
      await action(device);
    } catch (_) {
      if (mounted) SmartDialog.showToast('接收设备未能执行控制操作');
    } finally {
      if (mounted) {
        setState(() {
          _isCasting = false;
          _scrubPosition = null;
        });
      }
    }
  }

  Future<void> _stopDevice(DLNADevice? device) async {
    try {
      await device?.stop();
    } catch (_) {
      // The receiver may already have gone offline.
    }
  }

  Widget _controls() {
    final position = (_scrubPosition ?? _position.toDouble()).clamp(
      0.0,
      _duration.toDouble(),
    );
    return Column(
      children: [
        Slider(
          value: position.toDouble(),
          max: _duration > 0 ? _duration.toDouble() : 1,
          label: PositionParser.toStr(position.round()),
          onChanged: _isCasting || _duration <= 0
              ? null
              : (value) => setState(() => _scrubPosition = value),
          onChangeEnd: (value) => _nva != null
              ? _nvaControl('Seek', {'seekTs': value.round()})
              : _control((device) async {
                  await device.seek(PositionParser.toStr(value.round()));
                  _position = value.round();
                }),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              IconButton(
                tooltip: _playing ? '暂停' : '播放',
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                onPressed: _isCasting
                    ? null
                    : _nva != null
                    ? () => _nvaControl(_playing ? 'Pause' : 'Resume')
                    : () => _control((device) async {
                        if (_playing) {
                          await device.pause();
                        } else {
                          await device.play();
                        }
                        _playing = !_playing;
                      }),
              ),
              Expanded(
                child: Text(
                  '${PositionParser.toStr(position.round())} / '
                  '${PositionParser.toStr(_duration)}',
                ),
              ),
              if (_nva != null)
                IconButton(
                  tooltip: _nvaDanmaku == true ? '关闭投屏弹幕' : '开启投屏弹幕',
                  icon: Icon(
                    _nvaDanmaku == true
                        ? Icons.subtitles
                        : Icons.subtitles_off_outlined,
                  ),
                  onPressed: _isCasting
                      ? null
                      : () => _nvaControl('SwitchDanmaku', {
                          'open': _nvaDanmaku != true,
                        }),
                ),
              IconButton(
                tooltip: '结束投屏',
                icon: const Icon(Icons.stop),
                onPressed: _isCasting
                    ? null
                    : _nva != null
                    ? () => _nvaControl('Stop')
                    : () => _control((device) async {
                        await device.stop();
                        _media = null;
                        _lastDevice = null;
                        _lastDeviceKey = null;
                        _playing = false;
                      }),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _searcher.stop();
    _nvaSearcher.stop();
    _positionTimer?.cancel();
    unawaited(_stopNva(_nva));
    _pendingNva?.close();
    unawaited(_stopDevice(_lastDevice));
    _lastDevice = null;
    _lastDeviceKey = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final official = _nva != null;
    final qualities = official
        ? (_nvaQualities ?? <int, VideoQuality>{})
        : _qualities;
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('投屏'),
        actions: [
          IconButton(
            tooltip: '搜索',
            onPressed: _isCasting ? null : _onSearch,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          if (_isSearching || _isCasting) linearLoading,
          SliverToBoxAdapter(
            child: ListTile(
              title: const Text('投屏清晰度'),
              subtitle: Text(
                official ? '哔哩必连 · 以接收端支持为准' : '普通 DLNA · 最高 720p',
              ),
              trailing: DropdownButton<int>(
                value: official ? _nvaQuality : _quality,
                hint: official ? const Text('待接收端确认') : null,
                items: [
                  for (final quality
                      in (qualities.values.toList()
                        ..sort((a, b) => b.code.compareTo(a.code))))
                    DropdownMenuItem(
                      value: quality.code,
                      child: Text(quality.shortDesc),
                    ),
                ],
                onChanged: _isCasting
                    ? null
                    : (quality) {
                        if (quality == null) return;
                        if (official) {
                          if (quality == _nvaQuality) return;
                          _preferredNvaQuality = quality;
                          _nvaRequestedQuality = quality;
                          _nvaControl('SwitchQn', {
                            'qn': quality,
                            'userDesireQn': quality,
                          });
                          return;
                        }
                        if (quality == _quality) return;
                        final device = _lastDevice;
                        if (device == null) {
                          setState(() => _quality = quality);
                        } else {
                          _castTo(device, _lastDeviceKey!, quality);
                        }
                      },
              ),
            ),
          ),
          if (_hasReceiver) SliverToBoxAdapter(child: _controls()),
          ViewSliverSafeArea.all(sliver: _buildBody(colorScheme)),
        ],
      ),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (!_isSearching && _deviceList.isEmpty && _nvaDevices.isEmpty) {
      if (_permissionStatus case final status? when !status.isGranted) {
        final permanentlyDenied = status.isPermanentlyDenied;
        return HttpError(
          errMsg: permanentlyDenied
              ? '局域网权限未授权，请在系统设置中允许附近的设备，返回后点击搜索'
              : '需要局域网权限才能搜索投屏设备',
          btnText: permanentlyDenied ? '前往设置' : '授予权限',
          onReload: permanentlyDenied ? openAppSettings : _onSearch,
        );
      }
      return HttpError(errMsg: _searchError ?? '没有设备', onReload: _onSearch);
    }
    if (_deviceList.isNotEmpty || _nvaDevices.isNotEmpty) {
      return SliverList.list(
        children: [
          for (final device in _nvaDevices.values)
            ListTile(
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      device.name,
                      overflow: TextOverflow.ellipsis,
                      style: device.key == _nvaKey
                          ? TextStyle(color: colorScheme.primary)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: '支持哔哩必连协议，不代表设备经过官方认证',
                    child: Text(
                      '官',
                      style: TextStyle(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              subtitle: Text('哔哩必连 · ${device.address.address}'),
              onTap: _isCasting || device.key == _nvaKey
                  ? null
                  : () => _castNva(device),
            ),
          for (final entry in _deviceList.entries)
            ListTile(
              title: Text(
                entry.value.info.friendlyName,
                style: entry.key == _lastDeviceKey
                    ? TextStyle(color: colorScheme.primary)
                    : null,
              ),
              subtitle: Text(
                '普通 DLNA · ${Uri.tryParse(entry.key)?.host ?? entry.key}',
              ),
              onTap: _isCasting || entry.key == _lastDeviceKey
                  ? null
                  : () => _castTo(entry.value, entry.key, _quality),
            ),
        ],
      );
    }
    return const SliverToBoxAdapter();
  }
}
