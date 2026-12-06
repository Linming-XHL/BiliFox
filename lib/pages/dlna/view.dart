import 'dart:async';
import 'dart:io' show Platform;

import 'package:bilifox/common/widgets/loading_widget/http_error.dart';
import 'package:bilifox/common/widgets/loading_widget/loading_widget.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/services/dlna_danmaku.dart';
import 'package:bilifox/services/dlna_media.dart';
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
            int durationMs,
            Duration position,
            DlnaTracks Function(int) resolveTracks,
            Future<void> Function() pauseLocalPlayer,
          });
  late int _quality = _cast.initialQuality;
  DlnaMedia? _media;
  Uri? _mediaUrl;
  DlnaMedia? _preparingMedia;
  Timer? _positionTimer;
  bool _polling = false;
  bool _playing = false;
  bool _danmaku = false;
  String? _danmakuScript;
  bool _loadedDanmaku = false;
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

  Future<void> _castTo(
    DLNADevice device,
    String key,
    int quality, {
    bool? danmaku,
  }) async {
    if (_isCasting) return;
    final showDanmaku = danmaku ?? _danmaku;
    setState(() => _isCasting = true);
    DlnaMedia? pending;
    var changedReceiver = false;
    var started = false;
    var failureMessage = '投屏设备缺少有效的播放控制地址';
    try {
      normalizeLegacyDlnaControlUrls(device);
      pending = await DlnaMedia.open(
        Uri.parse(device.controlURL('AVTransport')),
      );
      if (!mounted) return;
      setState(() => _preparingMedia = pending);
      failureMessage = '获取电视弹幕失败';
      if (showDanmaku && !_loadedDanmaku) {
        _danmakuScript = await buildDlnaDanmaku(_cast.cid, _cast.durationMs);
        _loadedDanmaku = true;
      }
      if (!mounted) return;
      failureMessage = '本地音视频封装失败，尚未向设备发送视频';
      final url = await pending.prepare(
        _cast.resolveTracks(quality),
        showDanmaku ? _danmakuScript : null,
      );
      if (!mounted) return;

      final previous = _lastDevice;
      final oldMedia = _media;
      final sameDevice = _lastDeviceKey == key;
      final keepPaused = previous != null && !_playing;
      final position = await _readPosition(previous);
      if (!mounted) return;
      failureMessage = '接收设备未接受投屏地址';
      await device.setUrl(
        url.toString(),
        title: _cast.title,
        type: VideoMime.mp4,
      );
      changedReceiver = true;
      failureMessage = '接收设备已收到地址，但未开始播放';
      try {
        await device.play();
      } catch (_) {
        // Some receivers auto-play on SetAVTransportURI and reject Play.
        final transport = TransportInfoParser(await device.getTransportInfo());
        if (transport.CurrentTransportState != 'PLAYING') rethrow;
      }
      if (position > 0) {
        await _restorePosition(device, position);
      }
      if (keepPaused) await device.pause();
      if (!mounted) {
        await _stopDevice(device);
        return;
      }

      setState(() {
        _media = pending;
        _mediaUrl = url;
        _lastDevice = device;
        _lastDeviceKey = key;
        _quality = quality;
        _danmaku = showDanmaku;
        _playing = !keepPaused;
        _position = position;
      });
      pending = null;
      changedReceiver = false;
      started = true;
      _positionTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(_pollPosition()),
      );
      if (!sameDevice) await _stopDevice(previous);
      await oldMedia?.close();
      if (previous == null) await _cast.pauseLocalPlayer();
    } catch (error) {
      final previousUrl = _mediaUrl;
      if (changedReceiver &&
          mounted &&
          _lastDeviceKey == key &&
          previousUrl != null) {
        try {
          await device.setUrl(
            previousUrl.toString(),
            title: _cast.title,
            type: VideoMime.mp4,
          );
          await device.play();
          await _restorePosition(device, _position);
          if (!_playing) await device.pause();
        } catch (_) {
          await _stopDevice(device);
        }
      } else if (changedReceiver) {
        await _stopDevice(device);
      }
      if (mounted && !started) {
        SmartDialog.showToast(
          error is DlnaStartupException ? error.message : failureMessage,
        );
      }
    } finally {
      _preparingMedia = null;
      try {
        await pending?.close();
      } finally {
        if (mounted) setState(() => _isCasting = false);
      }
    }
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
                        await _media?.close();
                        _media = null;
                        _mediaUrl = null;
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
    unawaited(_media?.close());
    unawaited(_preparingMedia?.close());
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
                  for (final quality in _cast.qualities)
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
          if (_isCasting && _preparingMedia != null)
            const SliverToBoxAdapter(
              child: ListTile(title: Text('正在准备本地投屏文件…')),
            ),
          SliverToBoxAdapter(
            child: SwitchListTile(
              title: const Text('电视弹幕'),
              subtitle: const Text('开启后需要重新生成带弹幕的视频'),
              value: _danmaku,
              onChanged: _isCasting
                  ? null
                  : (value) {
                      final device = _lastDevice;
                      if (device == null) {
                        setState(() => _danmaku = value);
                      } else {
                        _castTo(
                          device,
                          _lastDeviceKey!,
                          _quality,
                          danmaku: value,
                        );
                      }
                    },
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
