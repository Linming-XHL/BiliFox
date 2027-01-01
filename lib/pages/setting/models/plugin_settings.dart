import 'package:bilifox/common/widgets/icon/custom_icons.dart';
import 'package:bilifox/pages/setting/models/model.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get pluginSettings => [
  SplitModel(
    normalModel: const NormalModel.split(
      title: '空降助手',
      subtitle: '点击配置',
      leading: Icon(CustomIcons.shield_play_arrow),
    ),
    switchModel: SwitchModel.split(
      defaultVal: true,
      setKey: SettingBoxKey.enableSponsorBlock,
      onTap: (context) => Get.toNamed('/sponsorBlock'),
    ),
  ),
  SplitModel(
    normalModel: const NormalModel.split(
      title: '线程撕裂者',
      subtitle: '多连接并行下载，点击配置',
      leading: Icon(Icons.speed),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.threadRipperEnabled,
      canConfigureWhenOff: true,
      onTap: (_) => Get.toNamed('/threadRipper'),
    ),
  ),
  SplitModel(
    normalModel: const NormalModel.split(
      title: '大肥鱼消除计划',
      subtitle: '点击配置评论识别与本地名单',
      leading: Icon(Icons.filter_alt_outlined),
    ),
    switchModel: SwitchModel.split(
      // 默认关闭：不做任何检测、不联网、不影响现有评论。
      defaultVal: false,
      setKey: SettingBoxKey.enableDafeiyu,
      // 开关与详情入口分开：关闭时也能进入详情页完成配置。
      canConfigureWhenOff: true,
      onChanged: (_) => DafeiyuPrefs.notifyToggle(),
      onTap: (context) => Get.toNamed('/dafeiyu'),
    ),
  ),
];
