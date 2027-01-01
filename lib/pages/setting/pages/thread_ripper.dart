import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/pages/setting/models/model.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:bilifox/utils/storage_pref.dart';
import 'package:material_ui/material_ui.dart';

/// Settings are snapshotted on the next playback source, never on an existing
/// stream. This keeps quality/audio switches and network transfers consistent.
class ThreadRipperSettingsPage extends StatefulWidget {
  const ThreadRipperSettingsPage({super.key});

  @override
  State<ThreadRipperSettingsPage> createState() =>
      _ThreadRipperSettingsPageState();
}

class _ThreadRipperSettingsPageState extends State<ThreadRipperSettingsPage> {
  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(title: const Text('线程撕裂者')),
      body: ListView(
        children: [
          const SwitchModel(
            title: '启用线程撕裂者',
            subtitle: '下次加载视频时生效，默认关闭',
            setKey: SettingBoxKey.threadRipperEnabled,
            defaultVal: false,
          ).widget,
          const SwitchModel(
            title: '自动并发数',
            subtitle: '按缓冲和网络动态调整连接数（推荐）',
            setKey: SettingBoxKey.threadRipperAutoConcurrency,
            defaultVal: true,
          ).widget,
          ListTile(
            title: const Text('手动并发数'),
            subtitle: const Text('自动并发关闭时生效；音视频共享连接预算'),
            trailing: DropdownButton<int>(
              value: Pref.threadRipperConcurrency,
              items: Pref.threadRipperConcurrencyValues
                  .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                  .toList(),
              onChanged: (value) async {
                if (value == null) return;
                await GStorage.setting.put(
                  SettingBoxKey.threadRipperConcurrency,
                  value,
                );
                if (mounted) setState(() {});
              },
            ),
          ),
          const SwitchModel(
            title: '剧集加速',
            subtitle: '仅针对有权限播放的非 DRM、非试看 DASH 剧集',
            setKey: SettingBoxKey.threadRipperEpisodeEnabled,
            defaultVal: true,
          ).widget,
          const ListTile(
            title: Text('关于线程撕裂者'),
            subtitle: Text(
              '基于 Bilibili-thread-ripper 与 PiliPlus 原生移植，仅并行请求媒体接口返回的 HTTPS CDN 地址。保留原播放器、音轨、字幕、弹幕及画质，不改变播放权限。不支持直播、本地文件和非 DASH 视频；加速失败时回退原始播放地址。多连接可能增加流量与功耗。',
            ),
          ),
        ],
      ),
    );
  }
}
