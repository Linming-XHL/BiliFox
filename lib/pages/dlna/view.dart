import 'dart:async';
import 'dart:io' show Platform;

import 'package:bilifox/common/widgets/loading_widget/http_error.dart';
import 'package:bilifox/common/widgets/loading_widget/loading_widget.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/models/common/video/base_quality.dart';
import 'package:bilifox/utils/device_utils.dart';
import 'package:bilifox/utils/dlna_utils.dart';
import 'package:bilifox/utils/permission_handler.dart';
import 'package:collection/collection.dart';
import 'package:dlna_dart/dlna.dart';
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
            Future<DlnaStream?> Function(int) resolveStream,
          });
  late int _quality = _cast.initialQuality;
  int? _actualQuality;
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
    try {
      final stream = await _cast.resolveStream(quality);
      if (!mounted) return;
      if (stream == null) {
        SmartDialog.showToast('当前清晰度没有可用的投屏地址');
        return;
      }
      if (_lastDeviceKey == key &&
          quality != _quality &&
          stream.quality != quality) {
        final returned = stream.quality;
        SmartDialog.showToast(
          returned == null
              ? '无法确认所选清晰度，继续当前投屏'
              : '服务端只返回 ${_qualityLabel(returned)}，继续当前投屏',
        );
        return;
      }
      normalizeLegacyDlnaControlUrls(device);
      await device.setUrl(stream.url, title: _cast.title);
      if (!mounted) return;
      await device.play();
      if (!mounted) return;
      final previous = _lastDevice;
      final previousKey = _lastDeviceKey;
      setState(() {
        _lastDevice = device;
        _lastDeviceKey = key;
        _quality = quality;
        _actualQuality = stream.quality;
      });
      if (previous != null && previousKey != key) {
        try {
          await previous.pause();
        } catch (_) {
          SmartDialog.showToast('无法暂停上一台投屏设备');
        }
      }
    } catch (_) {
      if (mounted) SmartDialog.showToast('投屏失败，请重试');
    } finally {
      if (mounted) setState(() => _isCasting = false);
    }
  }

  String _qualityLabel(int code) =>
      _cast.qualities.firstWhereOrNull((item) => item.code == code)?.desc ??
      VideoQuality.fromCode(code).desc;

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _searcher.stop();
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
              subtitle: _lastDevice == null
                  ? null
                  : Text(
                      '实际清晰度：${_actualQuality == null ? '未知' : _qualityLabel(_actualQuality!)}',
                    ),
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
            onTap: _isCasting ? null : () => _castTo(device, key, _quality),
          );
        },
      );
    }
    return const SliverToBoxAdapter();
  }
}
