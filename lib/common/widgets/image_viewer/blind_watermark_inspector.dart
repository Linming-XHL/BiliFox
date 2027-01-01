import 'dart:async';

import 'package:bilifox/services/comment_watermark/blind_watermark.dart';
import 'package:bilifox/services/comment_watermark/image_watermark.dart';
import 'package:bilifox/utils/blind_watermark_image_source.dart';
import 'package:bilifox/utils/native_web_destination.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

/// Inspect only the explicitly selected picture. Opening a claimed UID's
/// profile requires a separate confirmation; a watermark is not identity proof.
abstract final class BlindWatermarkInspector {
  static Future<void> show(BuildContext context, String url) async {
    final confirmed = await showDialog<NativeWebDestination>(
      context: context,
      builder: (_) => BlindWatermarkInspectionDialog(
        inspect: (cancelToken) async {
          final bytes = await BlindWatermarkImageSource.load(url, cancelToken);
          if (cancelToken.isCancelled) return null;
          return CommentWatermarkProcessor.inspect(bytes);
        },
      ),
    );
    if (confirmed != null && context.mounted) await confirmed.open();
  }
}

class BlindWatermarkInspectionDialog extends StatefulWidget {
  const BlindWatermarkInspectionDialog({
    super.key,
    required this.inspect,
    this.preview,
  });

  final Future<BlindWatermarkContent?> Function(CancelToken) inspect;
  final Future<NativeWebPreview> Function(NativeWebDestination)? preview;

  @override
  State<BlindWatermarkInspectionDialog> createState() =>
      _BlindWatermarkInspectionDialogState();
}

class _BlindWatermarkInspectionDialogState
    extends State<BlindWatermarkInspectionDialog> {
  final _cancel = CancelToken();
  bool _loading = true;
  bool _showRaw = false;
  BlindWatermarkContent? _result;
  NativeWebDestination? _destination;
  Future<NativeWebPreview>? _preview;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_inspect());
  }

  Future<void> _inspect() async {
    try {
      final result = await widget.inspect(_cancel);
      if (!mounted || _cancel.isCancelled) return;
      final uid = result?.uid;
      final destination = uid == null
          ? null
          : await NativeWebDestination.resolve(
              Uri.https('space.bilibili.com', '/$uid'),
            );
      if (!mounted || _cancel.isCancelled) return;
      final preview = destination == null
          ? null
          : widget.preview?.call(destination) ?? destination.preview();
      setState(() {
        _result = result;
        _destination = destination;
        _preview = preview;
        _loading = false;
      });
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _error = '检查失败：${e.message}';
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '检查失败，无法获取或解析原图，请重试';
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    if (!_cancel.isCancelled) _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final destination = _destination;
    return AlertDialog(
      title: const Text('检查盲水印'),
      scrollable: true,
      content: _loading
          ? const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('正在读取原图并检查盲水印…'),
                SizedBox(height: 16),
                LinearProgressIndicator(),
              ],
            )
          : _error != null
          ? Text(_error!)
          : result == null
          ? const Text('没有已知的盲水印')
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (result.uid != null) ...[
                  Text('水印中的 UID：${result.uid}'),
                  const SizedBox(height: 8),
                  const Text('盲水印可以被伪造或转载，不能作为图片作者或发送者身份的证明。'),
                  if (destination != null) ...[
                    const SizedBox(height: 8),
                    NativeWebPreviewCard(
                      destination: destination,
                      future: _preview!,
                      confirmationText: '是否打开该 UID 的个人主页？',
                    ),
                  ],
                  TextButton(
                    onPressed: () => setState(() => _showRaw = !_showRaw),
                    child: Text(_showRaw ? '隐藏原始内容' : '查看原始内容'),
                  ),
                ],
                if (result.uid == null || _showRaw) ...[
                  const Text('原始内容'),
                  const SizedBox(height: 8),
                  SelectionArea(child: Text(result.raw)),
                ],
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_loading || destination != null ? '取消' : '关闭'),
        ),
        if (destination != null)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(destination),
            child: const Text('打开主页'),
          ),
      ],
    );
  }
}
