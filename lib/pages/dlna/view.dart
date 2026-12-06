import 'dart:async';
import 'dart:io' show Platform;

import 'package:bilifox/common/widgets/loading_widget/http_error.dart';
import 'package:bilifox/common/widgets/loading_widget/loading_widget.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/services/dlna_tv_playurl.dart';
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
            Future<DlnaTvMediaUrl> Function(int) resolveDirectUrl,
            Future<void> Function() pauseLocalPlayer,
          });
  late int _quality = _cast.initialQuality;
  DlnaTvMediaUrl? _currentMedia;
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

  VideoMime _mimeFor(String? format) {
    final value = format?.toLowerCase() ?? '';
    if (value.contains('flv')) return VideoMime.flv;
    if (value.contains('mp4')) return VideoMime.mp4;
    return VideoMime.any;
  }

  Future<void> _castTo(
    DLNADevice device,
    String key,
    int quality,
  ) async {
    if (_isCasting) return;
    setState(() => _isCasting = true);
    var changedReceiver = false;
    var started = false;
    var failureMessage = '获取电视端播放地址失败';
    try {
      normalizeLegacyDlnaControlUrls(device);

      // The phone only resolves the TV-compatible stream URL and sends the
      // URL to the renderer. It never downloads or processes video bytes.
      final resolved = await _cast.resolveDirectUrl(quality);
      if (!mounted) return;

      final previous = _lastDevice;
      final sameDevice = _lastDeviceKey == key;
      final keepPaused = previous != null && !_playing;
      final position = await _readPosition(previous);
      if (!mounted) return;

      failureMessage = '接收设备未接受电视端播放地址';
      await device.setUrl(
        resolved.url.toString(),
        title: _cast.title,
        type: _mimeFor(resolved.format),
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
        _currentMedia = resolved;
        _lastDevice = device;
        _lastDeviceKey = key;
        _quality = resolved.quality;
        _playing = !keepPaused;
        _position = position;
      });
      changedReceiver = false;
      started = true;
      _positionTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(_pollPosition()),
      );
      if (!sameDevice) await _stopDevice(previous);
      if (previous == null) await _cast.pauseLocalPlayer();

      if (resolved.quality != quality) {
        SmartDialog.showToast(
          '电视端实际提供 ${VideoQuality.fromCode(resolved.quality).shortDesc}，已自动调整画质',
        );
      }
    } catch (error) {
      final previousMedia = _currentMedia;
      if (changedReceiver &&
          mounted &&
          _lastDeviceKey == key &&
          previousMedia != null) {
        try {
          await device.setUrl(
            previousMedia.url.toString(),
            title: _cast.title,
            type: _mimeFor(previousMedia.format),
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
          error is DlnaTvPlayUrlException ? error.message : failureMessage,
        );
      }
    } finally {
      if (mounted) setState(() => _isCasting = false);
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
                        _currentMedia = null;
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
          const SliverToBoxAdapter(
            child: ListTile(
              leading: Icon(Icons.cast_connected),
              title: Text('电视直连模式'),
              subtitle: Text(
                '直接使用 Bilibili TV 播放地址，手机不下载、不封装、不转码。此模式暂不支持烧录弹幕。',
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
