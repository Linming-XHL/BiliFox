import 'package:bilifox/common/widgets/custom_icon.dart';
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
      defaultVal: false,
      setKey: SettingBoxKey.enableSponsorBlock,
      onTap: (context) => Get.toNamed('/sponsorBlock'),
    ),
  ),
  SplitModel(
    normalModel: const NormalModel.split(
      title: '大肥鱼消除计划',
      subtitle: '点击配置评论识别和本地名单',
      leading: Icon(Icons.filter_alt_outlined),
    ),
    switchModel: SwitchModel.split(
      setKey: SettingBoxKey.enableDafeiyu,
      canConfigureWhenOff: true,
      onChanged: DafeiyuPrefs.toggle,
      onTap: (context) => Get.toNamed('/dafeiyu'),
    ),
  ),
];
