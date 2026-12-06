import 'dart:convert';

import 'package:bilifox/services/dafeiyu/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class DafeiyuSettingsPage extends StatefulWidget {
  const DafeiyuSettingsPage({super.key});

  @override
  State<DafeiyuSettingsPage> createState() => _DafeiyuSettingsPageState();
}

class _DafeiyuSettingsPageState extends State<DafeiyuSettingsPage> {
  double? _threshold;
  final _key = TextEditingController(text: DafeiyuPrefs.apiKey);

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('大肥鱼消除计划')),
      body: ListenableBuilder(
        listenable: DafeiyuPrefs.revision,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            ListTile(
              leading: const Icon(Icons.filter_alt_outlined),
              title: Text(DafeiyuPrefs.enabled ? '识别已开启' : '识别已关闭'),
              subtitle: const Text('在「插件」列表用开关启停。识别只影响本机显示，不删除、不举报。'),
            ),
            const Divider(),
            ListTile(
              title: const Text('评论显示方式'),
              trailing: DropdownButton<FishMode>(
                value: DafeiyuPrefs.mode,
                onChanged: (mode) {
                  if (mode != null) DafeiyuPrefs.setMode(mode);
                },
                items: [
                  for (final mode in FishMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
              ),
            ),
            ListTile(
              title: Text(
                '高分阈值：${(_threshold ?? DafeiyuPrefs.threshold).round()}',
              ),
              subtitle: Slider(
                value: _threshold ?? DafeiyuPrefs.threshold.toDouble(),
                min: 35,
                max: 95,
                divisions: 12,
                onChanged: (value) => setState(() => _threshold = value),
                onChangeEnd: (value) async {
                  await DafeiyuPrefs.setThreshold(value.round());
                  if (mounted) setState(() => _threshold = null);
                },
              ),
            ),
            SwitchListTile(
              title: const Text('折叠 @ 疑似大肥鱼的评论'),
              value: DafeiyuPrefs.hideMentions,
              onChanged: DafeiyuPrefs.setHideMentions,
            ),
            const ListTile(
              leading: Icon(Icons.info_outline),
              subtitle: Text('分数只反映规则命中，不是身份鉴定。误判可在报告里加入白名单。'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.list_alt_outlined),
              title: const Text('本地隐藏名单与白名单'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const _FishListsPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('清除识别记录'),
              subtitle: const Text('仅清除跨页面命中记录，不影响本地名单。'),
              onTap: () async {
                await DafeiyuPrefs.clearHistory();
                if (mounted) _notice('已清除识别记录');
              },
            ),
            const Divider(),
            const ListTile(
              leading: Icon(Icons.auto_awesome_outlined),
              title: Text('DeepSeek 手动精判'),
              subtitle: Text('只有在报告里确认后才会发送选中的文本，可能产生 API 费用。密钥只保留在本次运行中，不同步。'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _key,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (value) => DafeiyuPrefs.apiKey = value.trim(),
                decoration: InputDecoration(
                  labelText: 'API Key（可选）',
                  suffixIcon: IconButton(
                    tooltip: '清除密钥',
                    onPressed: () {
                      _key.clear();
                      DafeiyuPrefs.apiKey = '';
                    },
                    icon: const Icon(Icons.clear),
                  ),
                ),
              ),
            ),
            const ListTile(
              title: Text('关于'),
              subtitle: Text('离线规则改编自 liyupi/dafeiyu-cleaner（MIT）。'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FishListsPage extends StatefulWidget {
  const _FishListsPage();

  @override
  State<_FishListsPage> createState() => _FishListsPageState();
}

class _FishListsPageState extends State<_FishListsPage> {
  String _query = '';

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _export() async {
    final lists = DafeiyuPrefs.lists;
    final data = {
      'app': 'dafeiyu-cleaner',
      'v': 1,
      'exported': DateTime.now().toUtc().toIso8601String(),
      'blocklist': lists['hidden']!.map(
        (id, name) => MapEntry(id, {'n': name}),
      ),
      'whitelist': lists['allowed']!.map(
        (id, name) => MapEntry(id, {'n': name}),
      ),
    };
    await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
    if (mounted) _notice('名单 JSON 已复制，含 UID 和昵称，不含密钥及识别记录');
  }

  Future<void> _import() async {
    final pasted = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted) return;
    try {
      if (pasted == null || pasted.length > 2000000) {
        throw const FormatException();
      }
      final input = jsonDecode(pasted);
      if (input is! Map ||
          (input['blocklist'] is! Map && input['whitelist'] is! Map)) {
        throw const FormatException();
      }
      Map<String, String> parse(Object? obj) => {
        if (obj is Map)
          for (final e in obj.entries.take(6000))
            if (e.key is String &&
                RegExp(r'^[1-9]\d{0,19}$').hasMatch(e.key as String))
              e.key as String: switch (e.value) {
                {'n': final String name} ||
                final String name => name.trim().characters.take(80).join(),
                _ => '',
              },
      };
      final allowed = parse(input['whitelist']);
      final existingAllowed = DafeiyuPrefs.lists['allowed']!;
      final hidden = parse(input['blocklist'])
        ..removeWhere(
          (id, _) => allowed.containsKey(id) || existingAllowed.containsKey(id),
        );
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('导入本地名单？'),
          content: Text(
            '从剪贴板合并 ${hidden.length} 个隐藏账号和 ${allowed.length} 个白名单账号。重复账号以白名单为准。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('导入'),
            ),
          ],
        ),
      );
      if (ok == true) {
        await DafeiyuPrefs.setList(hidden, allow: false);
        await DafeiyuPrefs.setList(allowed, allow: true);
        if (mounted) _notice('已导入本地名单');
      }
    } catch (_) {
      if (mounted) _notice('剪贴板里没有有效的名单 JSON');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('本地名单'),
        actions: [
          IconButton(
            tooltip: '从剪贴板导入 JSON',
            onPressed: _import,
            icon: const Icon(Icons.file_download_outlined),
          ),
          IconButton(
            tooltip: '复制名单 JSON',
            onPressed: _export,
            icon: const Icon(Icons.copy_outlined),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: DafeiyuPrefs.revision,
        builder: (context, _) {
          final lists = DafeiyuPrefs.lists;
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: '搜索昵称或 UID',
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
              for (final (key, label) in [
                ('hidden', '本地隐藏'),
                ('allowed', '白名单'),
              ]) ...[
                ListTile(title: Text('$label（${lists[key]!.length}）')),
                for (final entry in lists[key]!.entries)
                  if (entry.key.contains(_query) ||
                      entry.value.toLowerCase().contains(_query))
                    ListTile(
                      title: Text(
                        entry.value.isEmpty ? entry.key : entry.value,
                      ),
                      subtitle: Text('UID ${entry.key}'),
                      trailing: IconButton(
                        tooltip: '移除',
                        onPressed: () => DafeiyuPrefs.removeEntries([
                          entry.key,
                        ], allow: key == 'allowed'),
                        icon: const Icon(Icons.close),
                      ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}
