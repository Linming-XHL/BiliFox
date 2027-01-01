import 'package:bilifox/models/common/enum_with_label.dart';

enum CommentImageWatermark implements EnumWithLabel {
  off('关闭'),
  center('中心添加水印'),
  bottomRight('右下角水印'),
  blind('全局盲水印（含 UID）');

  @override
  final String label;
  const CommentImageWatermark(this.label);

  static CommentImageWatermark fromStored(Object? value) =>
      value is int && value >= 0 && value < values.length ? values[value] : off;
}
