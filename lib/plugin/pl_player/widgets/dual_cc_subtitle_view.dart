import 'package:bilifox/pages/video/models/cc_subtitle_timeline.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class DualCcSubtitleView extends StatefulWidget {
  const DualCcSubtitleView({
    super.key,
    required this.player,
    required this.timeline,
    this.minimumBottom = 0,
    required this.configuration,
    required this.enableDragSubtitle,
    required this.onUpdatePadding,
  });

  final Player player;
  final CcSubtitleTimeline timeline;
  final double minimumBottom;
  final SubtitleViewConfiguration configuration;
  final bool enableDragSubtitle;
  final ValueChanged<EdgeInsets> onUpdatePadding;

  @override
  State<DualCcSubtitleView> createState() => _DualCcSubtitleViewState();
}

class _DualCcSubtitleViewState extends State<DualCcSubtitleView> {
  double? _dragBottom;
  late Stream<String> _secondaryStream = _observeSecondary();

  Stream<String> _observeSecondary() =>
      widget.player.stream.position.map(widget.timeline.textAt).distinct();

  @override
  void didUpdateWidget(DualCcSubtitleView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timeline != widget.timeline ||
        oldWidget.player != widget.player) {
      _secondaryStream = _observeSecondary();
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.configuration;
    final padding = config.padding;
    return StreamBuilder<String>(
      key: ObjectKey(widget.timeline),
      stream: _secondaryStream,
      initialData: widget.timeline.textAt(widget.player.state.position),
      builder: (context, secondary) => StreamBuilder<Subtitle>(
        stream: widget.player.stream.subtitle,
        initialData: widget.player.state.subtitle,
        builder: (context, primary) {
          final first = primary.data?.toString() ?? '';
          final second = secondary.data ?? '';
          final bottom = _dragBottom ?? padding.bottom;
          return CustomMultiChildLayout(
            delegate: _SubtitleLayout(
              padding.copyWith(bottom: bottom),
              widget.minimumBottom,
              first.isNotEmpty && second.isNotEmpty ? 2 : 0,
            ),
            children: [
              LayoutId(
                id: _SubtitleLine.primary,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: widget.enableDragSubtitle
                      ? (details) => setState(() {
                          _dragBottom = (bottom - details.delta.dy).clamp(
                            0.0,
                            200.0,
                          );
                        })
                      : null,
                  onVerticalDragEnd: widget.enableDragSubtitle
                      ? (_) {
                          widget.onUpdatePadding(
                            padding.copyWith(bottom: _dragBottom ?? bottom),
                          );
                          setState(() => _dragBottom = null);
                        }
                      : null,
                  onVerticalDragCancel: widget.enableDragSubtitle
                      ? () => setState(() => _dragBottom = null)
                      : null,
                  child: _subtitleText(first, config, config.textAlign, 1),
                ),
              ),
              if (second.isNotEmpty)
                LayoutId(
                  id: _SubtitleLine.secondary,
                  child: _subtitleText(second, config, TextAlign.center, 0.75),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _subtitleText(
    String text,
    SubtitleViewConfiguration config,
    TextAlign align,
    double scale,
  ) {
    if (text.isEmpty) return const SizedBox.shrink();

    Widget styled(TextStyle style) => Text(
      text,
      style: scale == 1
          ? style
          : style.copyWith(fontSize: (style.fontSize ?? 16) * scale),
      textAlign: align,
      textScaler: TextScaler.noScaling,
    );

    final stroke = config.strokeStyle;
    return stroke == null
        ? styled(config.style)
        : Stack(
            clipBehavior: Clip.none,
            children: [styled(stroke), styled(config.style)],
          );
  }
}

enum _SubtitleLine { primary, secondary }

class _SubtitleLayout extends MultiChildLayoutDelegate {
  _SubtitleLayout(this.padding, this.minimumBottom, this.gap);

  final EdgeInsets padding;
  final double minimumBottom;
  final double gap;

  @override
  void performLayout(Size size) {
    final width = (size.width - padding.horizontal).clamp(0.0, size.width);
    final height = (size.height - minimumBottom).clamp(0.0, size.height);
    final first = layoutChild(
      _SubtitleLine.primary,
      BoxConstraints.loose(Size(width, height)),
    );
    final hasSecond = hasChild(_SubtitleLine.secondary);
    final available = (height - first.height - gap).clamp(0.0, height);
    final second = hasSecond
        ? layoutChild(
            _SubtitleLine.secondary,
            BoxConstraints.loose(Size(width, available)),
          )
        : Size.zero;

    // Preserve the primary anchor whenever there is room below it.
    final bottom = (size.height - padding.bottom).clamp(
      first.height,
      (height - second.height - gap).clamp(first.height, height),
    );
    positionChild(
      _SubtitleLine.primary,
      Offset(padding.left + (width - first.width) / 2, bottom - first.height),
    );
    if (hasSecond) {
      positionChild(
        _SubtitleLine.secondary,
        Offset(padding.left + (width - second.width) / 2, bottom + gap),
      );
    }
  }

  @override
  bool shouldRelayout(_SubtitleLayout oldDelegate) =>
      oldDelegate.padding != padding ||
      oldDelegate.minimumBottom != minimumBottom ||
      oldDelegate.gap != gap;
}
