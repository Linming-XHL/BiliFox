import 'dart:async';
import 'dart:io' show Platform;

import 'package:bilifox/common/widgets/loading_widget/http_error.dart';
import 'package:bilifox/common/widgets/loading_widget/loading_widget.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/http/video.dart';
import 'package:bilifox/utils/device_utils.dart';
import 'package:bilifox/utils/dlna_utils.dart';
import 'package:bilifox/utils/permission_handler.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class DLNAPage extends StatefulWidget {
  const DLNAPage({super.key});

  @override
  State<DLNAPage> createState() => _DLNAPageState();
}

class _DLNAPageState extends State<DLNAPage> {
  final _searcher = DLNAManager();
  final Map<String, DLNADevice> _deviceList = {};
  late final _cast =
      Get.arguments
          as ({
            String title,
            int initialQuality,
            List<VideoQuality> qualities,
            int cid,
            int objectId,
            int playurlType,
            int durationMs,
            Duration position,
            Future<void> Function() pauseLocalPlayer,
          });
  late int _quality = _cast.initialQuality;
  ({String url, VideoMime mime})? _media;
  late final _qualities = {
    for (final quality in _cast.qualities) quality.code: quality,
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
      final deviceManager = await _searcher.start();
      if (!mounted) return;
      _timer = Timer(const Duration(seconds: 20), _searcher.stop);
      await for (final deviceList in deviceManager.devices.stream) {
        if (mounted) {
          _deviceList.addAll(deviceList);
          setState(() {});
        }
      }
    } catch (_) {
      _searchError = '搜索设备失败，请检查网络后重试';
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
        qn: quality,
      );
      if (!mounted) return;
      final response = result.dataOrNull;
      if (response == null) {
        await result.toast();
        return;
      }
      final urls = dlnaTvUrls(response);
      if (urls.isEmpty) {
        SmartDialog.showToast('TV 接口未返回可投屏的单地址视频流');
        return;
      }

      final previous = _lastDevice;
      final sameDevice = _lastDeviceKey == key;
      final keepPaused = previous != null && !_playing;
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

      final actualQuality = response.quality;
      setState(() {
        _media = media;
        _lastDevice = device;
        _lastDeviceKey = key;
        _quality = actualQuality != null && actualQuality > 0
            ? actualQuality
            : quality;
        for (final code in {_quality, ...?response.acceptQuality}) {
          if (code > 0) {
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
      if (actualQuality != null &&
          actualQuality > 0 &&
          actualQuality != quality) {
        final actual = _qualities[_quality]!.shortDesc;
        SmartDialog.showToast('TV 接口返回的投屏清晰度为 $actual');
      }
      if (!sameDevice) await _stopDevice(previous);
      if (previous == null) {
        try {
          await _cast.pauseLocalPlayer();
        } catch (_) {
          if (mounted) SmartDialog.showToast('已开始投屏，手机端暂停失败');
        }
      }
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
          _scrubPosition != null)
        return;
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
      if (mounted)
        setState(() {
          _isCasting = false;
          _scrubPosition = null;
        });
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
          onChangeEnd: (value) => _control((device) async {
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
              IconButton(
                tooltip: '结束投屏',
                icon: const Icon(Icons.stop),
                onPressed: _isCasting
                    ? null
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
    _positionTimer?.cancel();
    unawaited(_stopDevice(_lastDevice));
    _lastDevice = null;
    _lastDeviceKey = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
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

              trailing: DropdownButton<int>(
                value: _quality,
                items: [
                  for (final quality
                      in (_qualities.values.toList()
                        ..sort((a, b) => b.code.compareTo(a.code))))
                    DropdownMenuItem(
                      value: quality.code,
                      child: Text(quality.shortDesc),
                    ),
                ],
                onChanged: _isCasting
                    ? null
                    : (quality) {
                        if (quality == null || quality == _quality) return;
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
          if (_lastDevice != null) SliverToBoxAdapter(child: _controls()),
          ViewSliverSafeArea(sliver: _buildBody(colorScheme)),
        ],
      ),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (!_isSearching && _deviceList.isEmpty) {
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
    if (_deviceList.isNotEmpty) {
      final keys = _deviceList.keys.toList();
      return SliverList.builder(
        itemCount: keys.length,
        itemBuilder: (context, index) {
          final key = keys[index];
          final device = _deviceList[key]!;
          final isCurr = key == _lastDeviceKey;
          return ListTile(
            title: Text(
              device.info.friendlyName,
              style: isCurr ? TextStyle(color: colorScheme.primary) : null,
            ),
            subtitle: Text(key),
            onTap: _isCasting || isCurr
                ? null
                : () => _castTo(device, key, _quality),
          );
        },
      );
    }
    return const SliverToBoxAdapter();
  }
}
