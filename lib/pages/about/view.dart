import 'dart:async';
import 'dart:io';

import 'package:bilifox/build_config.dart';
import 'package:bilifox/common/assets.dart';
import 'package:bilifox/common/project_info.dart';
import 'package:bilifox/common/style.dart';
import 'package:bilifox/common/widgets/dialog/dialog.dart';
import 'package:bilifox/common/widgets/dialog/export_import.dart';
import 'package:bilifox/common/widgets/dialog/simple_dialog_option.dart';
import 'package:bilifox/common/widgets/flutter/list_tile.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/services/logger.dart';
import 'package:bilifox/utils/accounts.dart';
import 'package:bilifox/utils/android/bindings.g.dart';
import 'package:bilifox/utils/app_scheme.dart';
import 'package:bilifox/utils/cache_manager.dart';
import 'package:bilifox/utils/date_utils.dart';
import 'package:bilifox/utils/device_utils.dart';
import 'package:bilifox/utils/extension/num_ext.dart';
import 'package:bilifox/utils/page_utils.dart';
import 'package:bilifox/utils/platform_utils.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/update.dart';
import 'package:bilifox/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  final currentVersion =
      '${BuildConfig.versionName}+${BuildConfig.versionCode}';
  RxString cacheSize = ''.obs;

  late int _pressCount = 0;

  @override
  void initState() {
    super.initState();
    getCacheSize();
  }

  @override
  void dispose() {
    cacheSize.close();
    super.dispose();
  }

  void getCacheSize() {
    CacheManager.loadApplicationCache().then((res) {
      if (mounted) {
        cacheSize.value = res.formatSize;
      }
    });
  }

  void _showDialog() => showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      content: TextField(
        autofocus: true,
        onSubmitted: (value) {
          Get.back();
          if (value.isNotEmpty) {
            BiliFoxScheme.routePushFromUrl(value);
          }
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const style = TextStyle(fontSize: 15);
    final outline = theme.colorScheme.outline;
    final subTitleStyle = TextStyle(fontSize: 13, color: outline);
    final showAppBar = widget.showAppBar;
    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: const Text('关于')) : null,
      body: CustomScrollView(
        slivers: [
          ViewSliverSafeArea.bottom(
            left: widget.showAppBar,
            right: widget.showAppBar,
            sliver: SliverList.list(
              children: [
                GestureDetector(
                  onTap: () {
                    if (++_pressCount == 5) {
                      _pressCount = 0;
                      _showDialog();
                    }
                  },
                  onSecondaryTap: PlatformUtils.isDesktop ? _showDialog : null,
                  child: Image.asset(
                    width: 150,
                    height: 150,
                    excludeFromSemantics: true,
                    cacheWidth: 150.cacheSize(context),
                    Assets.logo,
                  ),
                ),
                ListTile(
                  title: Text(
                    ProjectInfo.appName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium!.copyWith(height: 2),
                  ),
                  subtitle: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '使用Flutter开发的B站第三方客户端',
                        style: TextStyle(color: outline),
                        semanticsLabel: '与你一起，发现不一样的世界',
                      ),
                      const Icon(
                        Icons.accessibility_new,
                        semanticLabel: "无障碍适配",
                        size: 18,
                      ),
                    ],
                  ),
                ),
                ListTile(
                  onTap: () => Update.checkUpdate(false),
                  onLongPress: () => Utils.copyText(currentVersion),
                  onSecondaryTap: PlatformUtils.isMobile
                      ? null
                      : () => Utils.copyText(currentVersion),
                  title: const Text('当前版本'),
                  leading: const Icon(Icons.commit_outlined),
                  trailing: Text(
                    currentVersion,
                    style: subTitleStyle,
                  ),
                ),
                ListTile(
                  title: Text(
                    '''
Build Time: ${DateFormatUtils.format(BuildConfig.buildTime, format: DateFormatUtils.longFormatDs)}
Commit Hash: ${BuildConfig.commitHash}''',
                    style: const TextStyle(fontSize: 14),
                  ),
                  leading: const Icon(Icons.info_outline),
                  onTap: () => PageUtils.launchURL(
                    '${ProjectInfo.sourceCodeUrl}/commit/${BuildConfig.commitHash}',
                  ),
                  onLongPress: () => Utils.copyText(BuildConfig.commitHash),
                  onSecondaryTap: PlatformUtils.isMobile
                      ? null
                      : () => Utils.copyText(BuildConfig.commitHash),
                ),
                Divider(
                  thickness: 1,
                  height: 30,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  onTap: () => PageUtils.launchURL(ProjectInfo.sourceCodeUrl),
                  leading: const Icon(Icons.code),
                  title: const Text('Source Code'),
                  subtitle: Text(ProjectInfo.sourceCodeUrl, style: subTitleStyle),
                ),
                if (Platform.isAndroid)
                  ListTile(
                    onTap: AndroidHelper.openLinkVerifySettings,
                    leading: const Icon(MdiIcons.linkBoxOutline),
                    title: const Text('打开受支持的链接'),
                    trailing: Icon(
                      Icons.arrow_forward,
                      size: 16,
                      color: outline,
                    ),
                  ),
                ListTile(
                  onTap: () =>
                      PageUtils.launchURL('${ProjectInfo.sourceCodeUrl}/issues'),
                  leading: const Icon(Icons.feedback_outlined),
                  title: const Text('问题反馈'),
                  trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
                ),
                ListTile(
                  onTap: () => Get.toNamed('/logs'),
                  onLongPress: LoggerUtils.clearLogs,
                  onSecondaryTap: PlatformUtils.isMobile
                      ? null
                      : LoggerUtils.clearLogs,
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text('错误日志'),
                  subtitle: Text('长按清除日志', style: subTitleStyle),
                  trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
                ),
                ListTile(
                  onTap: () {
                    if (cacheSize.value.isNotEmpty) {
                      showConfirmDialog(
                        context: context,
                        title: const Text('提示'),
                        content: const Text('该操作将清除图片及网络请求缓存数据，确认清除？'),
                        onConfirm: () async {
                          SmartDialog.showLoading(msg: '正在清除...');
                          try {
                            await CacheManager.clearLibraryCache();
                            SmartDialog.showToast('清除成功');
                          } catch (err) {
                            SmartDialog.showToast(err.toString());
                          } finally {
                            SmartDialog.dismiss();
                          }
                          getCacheSize();
                        },
                      );
                    }
                  },
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('清除缓存'),
                  subtitle: Obx(
                    () => Text(
                      '图片及网络缓存 ${cacheSize.value}',
                      style: subTitleStyle,
                    ),
                  ),
                ),
                ListTile(
                  title: const Text('导入/导出登录信息'),
                  leading: const Icon(Icons.import_export_outlined),
                  onTap: () => showImportExportDialog<Map<String, dynamic>>(
                    context,
                    title: '登录信息',
                    localFileName: () => 'account',
                    onExport: () =>
                        Utils.jsonEncoder.convert(Accounts.account.toMap()),
                    onImport: Accounts.importJsonAccount,
                  ),
                ),
                ListTile(
                  title: const Text('导入/导出设置'),
                  dense: false,
                  leading: const Icon(Icons.import_export_outlined),
                  onTap: () => showImportExportDialog<Map<String, dynamic>>(
                    context,
                    title: '设置',
                    localFileName: () => 'setting_${DeviceUtils.platformName}',
                    onExport: GStorage.exportAllSettings,
                    onImport: GStorage.importAllJsonSettings,
                  ),
                ),
                ListTile(
                  title: const Text('导入/导出所有数据'),
                  dense: false,
                  leading: const Icon(Icons.archive_outlined),
                  onTap: () => showDataImportExportDialog(context),
                ),
                ListTile(
                  title: const Text('重置所有设置'),
                  leading: const Icon(Icons.settings_backup_restore_outlined),
                  onTap: () => showDialog(
                    context: context,
                    builder: (context) {
                      return SimpleDialog(
                        clipBehavior: Clip.hardEdge,
                        title: const Text('是否重置所有设置？'),
                        children: [
                          DialogOption(
                            onPressed: () async {
                              Get.back();
                              await Future.wait([
                                GStorage.setting.clear(),
                                GStorage.video.clear(),
                              ]);
                              SmartDialog.showToast('重置成功');
                            },
                            child: const Text('重置可导出的设置', style: style),
                          ),
                          DialogOption(
                            onPressed: () async {
                              Get.back();
                              await GStorage.clear();
                              SmartDialog.showToast('重置成功');
                            },
                            child: const Text('重置所有数据（含登录信息）', style: style),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
