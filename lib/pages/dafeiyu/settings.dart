/// 大肥鱼消除计划 · 设置详情页。
///
/// 用 BiliFox 现有的 `SimpleScaffold` + `ListTile` + `AlertDialog` 重做
/// 上游 dafeiyu-cleaner（MIT，提交 32866038316f81d77557f20a213b8c3723bf9ce0）
/// 的 `popup/popup.js` 设置面板。
///
/// 关闭时也能进入本页并完成配置：所有设置项在插件关闭时依然可读写，
/// 只是不产生任何检测行为。
library;

import 'dart:convert' show jsonEncode;

import 'package:bilifox/common/widgets/dialog/dialog.dart';
import 'package:bilifox/common/widgets/dialog/export_import.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/services/dafeiyu/detector.dart';
import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:bilifox/services/dafeiyu/rules.dart';
import 'package:bilifox/utils/page_utils.dart';
import 'package:bilifox/utils/storage.dart';
import 'package:bilifox/utils/storage_key.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class DafeiyuSettingsPage extends StatefulWidget {
  const DafeiyuSettingsPage({super.key});

  @override
  State<DafeiyuSettingsPage> createState() => _DafeiyuSettingsPageState();
}

class _DafeiyuSettingsPageState extends State<DafeiyuSettingsPage> {
  static const _upstreamUrl = 'https://github.com/liyupi/dafeiyu-cleaner';
  static const _upstreamCommit = '32866038316f81d77557f20a213b8c3723bf9ce0';

  final _keyController = TextEditingController();

  @override
  void initState() {
    super.initState();
    DafeiyuPrefs.revision.addListener(_onChanged);
  }

  @override
  void dispose() {
    DafeiyuPrefs.revision.removeListener(_onChanged);
    _keyController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const titleStyle = TextStyle(fontSize: 15);
    final subTitleStyle = TextStyle(
      fontSize: 13,
      color: theme.colorScheme.outline,
    );
    final divider = Divider(
      height: 1,
      color: theme.colorScheme.outline.withValues(alpha: 0.1),
    );
    final dividerL = SliverToBoxAdapter(
      child: Divider(
        thickness: 16,
        color: theme.colorScheme.outline.withValues(alpha: 0.1),
      ),
    );

    return SimpleScaffold(
      appBar: AppBar(title: const Text('大肥鱼消除计划')),
      body: CustomScrollView(
        slivers: [
          dividerL,
          SliverToBoxAdapter(
            child: _statusItem(theme, titleStyle, subTitleStyle),
          ),
          dividerL,
          SliverToBoxAdapter(child: _modeItem(titleStyle, subTitleStyle)),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _thresholdItem(theme, titleStyle, subTitleStyle),
          ),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _hideMentionsItem(titleStyle, subTitleStyle),
          ),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _avatarCheckItem(titleStyle, subTitleStyle),
          ),
          dividerL,
          SliverToBoxAdapter(child: _hiddenListItem(titleStyle, subTitleStyle)),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _allowedListItem(titleStyle, subTitleStyle),
          ),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _listsImportExportItem(titleStyle, subTitleStyle),
          ),
          sliverDivider(divider),
          SliverToBoxAdapter(child: _historyItem(titleStyle, subTitleStyle)),
          dividerL,
          SliverToBoxAdapter(child: _aiSwitchItem(titleStyle, subTitleStyle)),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _aiAutoItem(titleStyle, subTitleStyle),
          ),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _aiVisionItem(titleStyle, subTitleStyle),
          ),
          sliverDivider(divider),
          SliverToBoxAdapter(
            child: _aiKeyItem(theme, titleStyle, subTitleStyle),
          ),
          dividerL,
          SliverToBoxAdapter(child: _aboutItem(titleStyle, subTitleStyle)),
          dividerL,
        ],
      ),
    );
  }

  SliverToBoxAdapter sliverDivider(Widget divider) =>
      SliverToBoxAdapter(child: divider);

  Widget _statusItem(
    ThemeData theme,
    TextStyle titleStyle,
    TextStyle subTitleStyle,
  ) {
    final enabled = DafeiyuPrefs.enabled;
    return ListTile(
      dense: true,
      title: Text('插件状态', style: titleStyle),
      subtitle: Text(
        enabled ? '已开启：评论区会按本地规则识别大肥鱼' : '已关闭：不检测、不联网、不影响任何评论显示',
        style: subTitleStyle,
      ),
      trailing: Transform.scale(
        alignment: .centerRight,
        scale: 0.8,
        child: Switch(
          value: enabled,
          onChanged: (value) async {
            await GStorage.setting.put(SettingBoxKey.enableDafeiyu, value);
            DafeiyuPrefs.notifyToggle();
          },
        ),
      ),
    );
  }

  Widget _modeItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final mode = DafeiyuPrefs.mode;
    return ListTile(
      dense: true,
      title: Text('处理方式', style: titleStyle),
      subtitle: Text(
        switch (mode) {
          FishMode.mark => '只在评论旁挂标签，是否隐藏由你决定',
          FishMode.fold => '把大肥鱼评论折叠成一行，可点「显示」查看',
          FishMode.sweep => '在评论区顶部提供「批量清场」，确认后执行',
        },
        style: subTitleStyle,
      ),
      trailing: Text(mode.label, style: const TextStyle(fontSize: 13)),
      onTap: () async {
        final result = await showDialog<FishMode>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('处理方式'),
            children: [
              for (final item in FishMode.values)
                ListTile(
                  title: Text(item.label),
                  subtitle: Text(
                    switch (item) {
                      FishMode.mark => '只挂标签，不改显示',
                      FishMode.fold => '折叠成一行小字',
                      FishMode.sweep => '确认后批量清场',
                    },
                    style: subTitleStyle,
                  ),
                  trailing: item == mode ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(context).pop(item),
                ),
            ],
          ),
        );
        if (result != null) await DafeiyuPrefs.setMode(result);
      },
    );
  }

  Widget _thresholdItem(
    ThemeData theme,
    TextStyle titleStyle,
    TextStyle subTitleStyle,
  ) {
    final threshold = DafeiyuPrefs.threshold;
    final suspectFrom = (threshold - 25).clamp(25, threshold);
    return ListTile(
      dense: true,
      title: Text('判定阈值', style: titleStyle),
      subtitle: Text(
        '肥鱼浓度 ≥ $threshold% 判为大肥鱼，$suspectFrom% 起算可疑',
        style: subTitleStyle,
      ),
      trailing: Text('$threshold%', style: const TextStyle(fontSize: 13)),
      onTap: () async {
        var value = threshold.toDouble();
        final result = await showDialog<int>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: const Text('判定阈值'),
              content: Column(
                mainAxisSize: .min,
                children: [
                  Slider(
                    value: value,
                    min: 35,
                    max: 95,
                    divisions: 60,
                    label: '${value.round()}%',
                    onChanged: (v) => setState(() => value = v),
                  ),
                  Text(
                    '≥ ${value.round()}% 判为大肥鱼，'
                    '${(value.round() - 25).clamp(25, value.round())}% 起算可疑',
                    style: subTitleStyle,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    '取消',
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(value.round()),
                  child: const Text('确定'),
                ),
              ],
            ),
          ),
        );
        if (result != null) await DafeiyuPrefs.setThreshold(result);
      },
    );
  }

  Widget _hideMentionsItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final value = DafeiyuPrefs.hideMentions;
    return ListTile(
      dense: true,
      title: Text('隐藏 @ 大肥鱼的评论', style: titleStyle),
      subtitle: Text('把召唤大肥鱼来看视频、跟它聊天的评论也一起折叠', style: subTitleStyle),
      trailing: Transform.scale(
        alignment: .centerRight,
        scale: 0.8,
        child: Switch(
          value: value,
          onChanged: DafeiyuPrefs.setHideMentions,
        ),
      ),
    );
  }

  Widget _avatarCheckItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final value = DafeiyuPrefs.avatarCheck;
    return ListTile(
      dense: true,
      title: Text('检测头像蓝色占比', style: titleStyle),
      subtitle: Text(
        '开启后为每个评论账号额外拉取一次头像，统计鲸鱼蓝占比；'
        '关闭时不联网（插件总开关也需开启才生效）',
        style: subTitleStyle,
      ),
      trailing: Transform.scale(
        alignment: .centerRight,
        scale: 0.8,
        child: Switch(
          value: value,
          onChanged: (v) async {
            if (v) {
              final ok = await showConfirmDialog(
                context: context,
                title: const Text('开启头像检测？'),
                content: const Text(
                  '开启后，BiliFox 会为每个评论账号额外联网拉取一次头像缩略图，'
                  '在本地统计蓝色占比。头像不会发送给任何第三方。\n\n'
                  '插件总开关关闭时不会拉头像。',
                ),
              );
              if (!ok) return;
            }
            await DafeiyuPrefs.setAvatarCheck(v);
          },
        ),
      ),
    );
  }

  Widget _hiddenListItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final list = DafeiyuPrefs.hidden;
    final remaining = DafeiyuPrefs.hiddenRemaining;
    return ListTile(
      dense: true,
      title: Text('本地隐藏名单', style: titleStyle),
      subtitle: Text(
        '已 ${list.length} 条，剩余容量 $remaining 条'
        '${DafeiyuPrefs.hiddenFull ? '（已满）' : ''}',
        style: subTitleStyle,
      ),
      onTap: () => _showList(context, allow: false),
    );
  }

  Widget _allowedListItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final list = DafeiyuPrefs.allowed;
    return ListTile(
      dense: true,
      title: Text('人类白名单', style: titleStyle),
      subtitle: Text('已 ${list.length} 条', style: subTitleStyle),
      onTap: () => _showList(context, allow: true),
    );
  }

  Widget _listsImportExportItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    return ListTile(
      dense: true,
      title: Text('名单导入 / 导出', style: titleStyle),
      subtitle: Text(
        '用 BiliFox 内置的剪贴板 / 本地文件通道迁移隐藏名单与白名单',
        style: subTitleStyle,
      ),
      onTap: () => showImportExportDialog<Map<String, dynamic>>(
        context,
        title: '大肥鱼名单',
        localFileName: () => 'dafeiyu_lists',
        onExport: () => jsonEncode(DafeiyuPrefs.exportLists()),
        onImport: (json) async {
          final result = await DafeiyuPrefs.importLists(json, merge: true);
          if (!result.accepted) {
            // 抛给内置导入弹窗，显示为「导入失败：<原因>」，且名单零改动。
            throw StateError(result.reason ?? '名单导入失败');
          }
        },
      ),
    );
  }

  Widget _historyItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final count = DafeiyuPrefs.history.length;
    return ListTile(
      dense: true,
      title: Text('跨页面记忆', style: titleStyle),
      subtitle: Text(
        '已记住 $count 个账号；同一账号在多个页面被认出时会加分',
        style: subTitleStyle,
      ),
      onTap: () async {
        final ok = await showConfirmDialog(
          context: context,
          title: const Text('清空跨页面记忆？'),
          content: const Text('清空后所有账号的前科记录都会消失，判定回到只看本页证据。'),
        );
        if (ok) {
          await DafeiyuPrefs.clearHistory();
          SmartDialog.showToast('已清空');
        }
      },
    );
  }

  Widget _aiSwitchItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final enabled = DafeiyuPrefs.aiEnabled;
    return ListTile(
      dense: true,
      title: Text('DeepSeek 逐项评估', style: titleStyle),
      subtitle: Text(
        enabled ? '已开启：仅在你主动选择并确认发送内容后才会调用' : '默认关闭：只用本地离线规则，不联网',
        style: subTitleStyle,
      ),
      trailing: Transform.scale(
        alignment: .centerRight,
        scale: 0.8,
        child: Switch(
          value: enabled,
          onChanged: (v) async {
            if (v) {
              final ok = await showConfirmDialog(
                context: context,
                title: const Text('开启 DeepSeek 逐项评估？'),
                content: const Text(
                  '开启后，只有你在评论区主动点「DeepSeek 精判」并确认'
                  '实际发送的文本时，才会把该账号的昵称、等级、签名和最多 3 条'
                  '评论正文发往 api.deepseek.com。\n\n'
                  '不会自动发送，不会发送你的登录信息、Cookie 或其他账号资料。',
                ),
              );
              if (!ok) return;
            }
            await DafeiyuPrefs.setAiEnabled(v);
          },
        ),
      ),
    );
  }

  Widget _aiAutoItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final enabled = DafeiyuPrefs.aiEnabled;
    final value = DafeiyuPrefs.aiAuto;
    return ListTile(
      dense: true,
      enabled: enabled,
      title: Text('自动精判可疑账号', style: titleStyle),
      subtitle: Text(
        enabled
            ? '判定分数在 ${DafeiyuPrefs.aiAutoMin}~${DafeiyuPrefs.aiAutoMax} 之间时自动请求 DeepSeek（上游 llmAuto）'
            : '需先开启上面的 DeepSeek 总开关',
        style: subTitleStyle,
      ),
      trailing: Transform.scale(
        alignment: .centerRight,
        scale: 0.8,
        child: Switch(
          value: value,
          onChanged: (v) async {
            if (!enabled) return;
            if (v) {
              final ok = await showConfirmDialog(
                context: context,
                title: const Text('开启自动精判？'),
                content: const Text(
                  '开启后，对离线判定分数落在 20~85 之间的账号，'
                  '会自动把其昵称、等级、签名和最多 3 条评论正文发往 '
                  'api.deepseek.com，无需逐条确认。\n\n'
                  '不会发送你的登录信息、Cookie 或其他账号资料。'
                  '关闭总开关后绝不自动外发。',
                ),
              );
              if (!ok) return;
            }
            await DafeiyuPrefs.setAiAuto(v);
          },
        ),
      ),
    );
  }

  Widget _aiVisionItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    final enabled = DafeiyuPrefs.aiEnabled;
    final value = DafeiyuPrefs.aiVision;
    return ListTile(
      dense: true,
      enabled: enabled,
      title: Text('让 DeepSeek 看头像', style: titleStyle),
      subtitle: Text(
        '把头像地址一并交给 DeepSeek 识别（仅 flash 模型，上游 llmVision）'
        '${enabled ? '' : ' · 需先开启总开关'}',
        style: subTitleStyle,
      ),
      trailing: Transform.scale(
        alignment: .centerRight,
        scale: 0.8,
        child: Switch(
          value: value,
          onChanged: (v) async {
            if (!enabled) return;
            if (v) {
              final ok = await showConfirmDialog(
                context: context,
                title: const Text('让 DeepSeek 看头像？'),
                content: const Text(
                  '开启后，空间鉴定时会把头像地址一起发给 DeepSeek（仅 deepseek-flash）。'
                  '这是额外外发的账号资料，请确认你接受后再开启。',
                ),
              );
              if (!ok) return;
            }
            await DafeiyuPrefs.setAiVision(v);
          },
        ),
      ),
    );
  }

  Widget _aiKeyItem(
    ThemeData theme,
    TextStyle titleStyle,
    TextStyle subTitleStyle,
  ) {
    final hasKey = DafeiyuPrefs.apiKey.isNotEmpty;
    return ListTile(
      dense: true,
      enabled: DafeiyuPrefs.aiEnabled,
      title: Text('DeepSeek 密钥', style: titleStyle),
      subtitle: Text(
        hasKey ? '已填写（只保存在内存里，不会写入设置备份）' : '未填写',
        style: subTitleStyle,
      ),
      onTap: () async {
        _keyController.text = DafeiyuPrefs.apiKey;
        final result = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('DeepSeek 密钥'),
            content: TextField(
              controller: _keyController,
              autofocus: true,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'sk-...',
                helperText: '只保存在内存，退出应用即失效',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  '取消',
                  style: TextStyle(color: theme.colorScheme.outline),
                ),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(_keyController.text.trim()),
                child: const Text('保存'),
              ),
            ],
          ),
        );
        if (result != null) {
          DafeiyuPrefs.apiKey = result;
          setState(() {});
        }
      },
    );
  }

  Widget _aboutItem(TextStyle titleStyle, TextStyle subTitleStyle) {
    return ListTile(
      dense: true,
      title: Text('关于与许可', style: titleStyle),
      subtitle: Text(
        '检测规则移植自上游 dafeiyu-cleaner（MIT License）\n'
        '引用提交 $_upstreamCommit\n'
        '头像蓝色占比、签名、空间鉴定与 DeepSeek 精判已移植，详见 docs/dafeiyu.md',
        style: subTitleStyle,
      ),
      onTap: () => PageUtils.launchURL(_upstreamUrl),
    );
  }

  void _showList(BuildContext context, {required bool allow}) {
    final theme = Theme.of(context);
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final list = allow ? DafeiyuPrefs.allowed : DafeiyuPrefs.hidden;
          final entries = list.values.toList()
            ..sort((a, b) {
              final at = a.addedAt?.millisecondsSinceEpoch ?? 0;
              final bt = b.addedAt?.millisecondsSinceEpoch ?? 0;
              return bt.compareTo(at);
            });
          return AlertDialog(
            title: Text(allow ? '人类白名单' : '本地隐藏名单'),
            content: SizedBox(
              width: 340,
              height: 400,
              child: entries.isEmpty
                  ? Center(
                      child: Text(
                        allow ? '还没有白名单条目' : '还没有隐藏任何账号',
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    )
                  : ListView.separated(
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return ListTile(
                          dense: true,
                          contentPadding: .zero,
                          title: Text(entry.name),
                          subtitle: Text(
                            'mid ${entry.id}'
                            '${entry.score != null ? ' · ${entry.score}%' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.outline,
                            ),
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              await DafeiyuPrefs.removeEntries(
                                [entry.id],
                                allow: allow,
                              );
                              setState(() {});
                            },
                            child: Text(allow ? '移除' : '放回'),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              if (entries.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    final ok = await showConfirmDialog(
                      context: context,
                      title: Text(allow ? '清空白名单？' : '清空隐藏名单？'),
                      content: const Text('清空后这些账号不再被自动处理。'),
                    );
                    if (!ok) return;
                    await DafeiyuPrefs.clearList(allow: allow);
                    setState(() {});
                  },
                  child: Text(
                    '清空',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 判定理由预览（供测试与调试用）。
List<String> fishReasonPreview(FishVerdict verdict) => verdict.reasons
    .map((r) => '${r.weight > 0 ? '+' : ''}${r.weight} ${r.why}')
    .toList();

/// 规则条数，便于在关于页展示。
int get fishRuleCount =>
    kNameRules.length +
    kSignRules.length +
    kTextRules.length +
    kHumanRules.length;
