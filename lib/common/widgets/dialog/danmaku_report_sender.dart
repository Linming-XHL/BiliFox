import 'package:material_ui/material_ui.dart';

class DanmakuReportSender extends StatelessWidget {
  const DanmakuReportSender({
    super.key,
    required this.enabled,
    this.mid,
    this.name,
    required this.onOpen,
  });

  final bool enabled;
  final int? mid;
  final String? name;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final uid = mid;
    final senderName = name?.trim();
    if (uid == null || uid <= 0 || senderName == null || senderName.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(22, 8, 22, 8),
        child: Text('发送者身份未公开或暂不可用'),
      );
    }
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 22),
      title: Text(
        '发送者：$senderName',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => onOpen(uid),
    );
  }
}
